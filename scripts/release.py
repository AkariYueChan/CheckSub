"""Build, verify and package the local-signing Apple Silicon release."""
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import sqlite3
import subprocess
import tempfile
import time
from contextlib import contextmanager

ROOT = Path(__file__).resolve().parents[1]
BUILD_INPUTS = ("App", "Mac", "Native", "Shared", "Widget", "Runtime", "Vendor",
                "Tests", "MacUITests", "CheckSub.xcodeproj", "LICENSE", "THIRD_PARTY_NOTICES.md")


def run(*args, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def check_catalog(file):
    with sqlite3.connect(file.resolve().as_uri() + "?mode=ro&immutable=1", uri=True) as db:
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("Damaged logo catalog")
        if db.execute("SELECT count(*) FROM custom_logos").fetchone() != (0,):
            raise ValueError("The release catalog contains custom logos")
        if db.execute("SELECT owner FROM library_info").fetchall() != [(None,)]:
            raise ValueError("The release catalog is associated with a ledger")
        tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if tables != {"brands", "builtin_images", "library_info", "custom_logos"}:
            raise ValueError("Unexpected tables in the bundled catalog")


def check_files(tree, private_prefixes):
    markers = [str(path).encode(enc) for path in private_prefixes
               for enc in ("utf-8", "utf-16le", "utf-16be")]
    catalog = tree / "App/resources/logos.sqlite3"
    if not catalog.exists():
        catalog = tree / "Contents/Resources/App/resources/logos.sqlite3"
    check_catalog(catalog)
    for file in tree.rglob("*"):
        if file.is_symlink():
            if not file.resolve().is_relative_to(tree.resolve()):
                raise ValueError(f"External symlink in {file.relative_to(tree)}")
        if not file.is_file():
            continue
        name = file.name.lower()
        if name.endswith((".sqlite", ".sqlite3", ".db", ".sql", "-wal", "-shm", ".p12", ".p8", ".mobileprovision")) and file != catalog:
            raise ValueError(f"Unexpected data or signing file: {file.relative_to(tree)}")
        data = file.read_bytes()
        if any(marker in data for marker in markers):
            raise ValueError(f"Local path in {file.relative_to(tree)}")


@contextmanager
def mount(image, writable=False):
    info = run("hdiutil", "attach", "-nobrowse", "-noautoopen", "-plist",
               "-readwrite" if writable else "-readonly", image, capture_output=True)
    volume = next(part for part in plistlib.loads(info.stdout)["system-entities"] if "mount-point" in part)
    try:
        yield Path(volume["mount-point"])
    finally:
        for attempt in range(4):
            result = subprocess.run(["hdiutil", "detach", volume["dev-entry"]])
            if result.returncode == 0:
                break
            if attempt == 3:
                result.check_returncode()
            time.sleep(1)


def check_copy(app, original):
    run("codesign", "--verify", "--deep", "--strict", app)
    run("diff", "-qr", original, app)


def make_release(temp):
    src = temp / "source"
    src.mkdir()
    excluded = shutil.ignore_patterns("xcuserdata", ".DS_Store", "._*", "__pycache__", "*.pyc", "*.xcuserstate")
    for name in BUILD_INPUTS:
        item = ROOT / name
        if item.is_dir():
            shutil.copytree(item, src / name, symlinks=True, ignore=excluded, copy_function=shutil.copy)
        else:
            shutil.copy(item, src / name)
    private = (Path.home(), ROOT)
    check_files(src, private)
    build = temp / "xcode"
    run("xcodebuild", "-project", src / "CheckSub.xcodeproj", "-scheme", "CheckSub Mac",
        "-configuration", "Release", "-destination", "platform=macOS,arch=arm64",
        "-derivedDataPath", build, "GCC_GENERATE_DEBUGGING_SYMBOLS=NO",
        "SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO", "COMPILER_INDEX_STORE_ENABLE=NO", "build")
    app = build / "Build/Products/Release/CheckSub.app"
    run("codesign", "--verify", "--deep", "--strict", app)
    check_files(app, (*private, temp, Path("/tmp") / temp.name))
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    if run("lipo", "-archs", app/"Contents/MacOS/CheckSub", capture_output=True, text=True).stdout.strip() != "arm64":
        raise ValueError("Expected an arm64 release")
    widget = app / "Contents/PlugIns/CheckSubMacWidget.appex/Contents/Info.plist"
    widget_info = plistlib.loads(widget.read_bytes())
    for bundle, names in ((app, ("InfoPlist.strings",)),
                          (widget.parents[1], ("InfoPlist.strings", "Localizable.strings"))):
        for language in ("en", "zh-Hans"):
            resources = bundle / "Contents/Resources" / (language + ".lproj")
            for name in names:
                if not (resources / name).is_file():
                    raise ValueError(f"Missing {language} {name} in {bundle.name}")
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        if widget_info[key] != info[key]:
            raise ValueError(f"Widget and app disagree on {key}")

    stem = f"CheckSub-{version}-macOS-arm64"
    archive = temp / (stem + ".zip")
    clean = ("--norsrc", "--noextattr", "--noacl")
    run("ditto", "-c", "-k", *clean, "--keepParent", app, archive)
    run("ditto", "-x", "-k", archive, temp / "unzipped")
    check_copy(temp / "unzipped/CheckSub.app", app)

    contents = temp / "image"
    contents.mkdir()
    run("ditto", *clean, app, contents / "CheckSub.app")
    (contents / "Applications").symlink_to("/Applications", target_is_directory=True)
    rw = temp / "editable.dmg"
    run("hdiutil", "create", "-fs", "HFS+", "-format", "UDRW", "-nospotlight",
        "-volname", f"CheckSub {version}", "-srcfolder", contents, rw)
    layout = ROOT / "scripts/dmg-layout.applescript"
    with mount(rw, writable=True) as volume:
        run("osascript", layout, volume, "write", timeout=60)
        for _ in range(20):
            if (volume/".DS_Store").is_file():
                break
            time.sleep(0.5)
        if not (volume/".DS_Store").is_file():
            raise RuntimeError("Finder did not persist the disk image layout")
    dmg = temp / (stem + ".dmg")
    run("hdiutil", "convert", rw, "-format", "UDZO", "-imagekey", "zlib-level=9", "-o", dmg)
    run("hdiutil", "verify", dmg)
    with mount(dmg) as volume:
        if {p.name for p in volume.iterdir() if not p.name.startswith(".")} != {"CheckSub.app", "Applications"}:
            raise ValueError("Unexpected disk image contents")
        if os.readlink(volume/"Applications") != "/Applications":
            raise ValueError("Invalid Applications shortcut")
        run("osascript", layout, volume, "read", timeout=60)
        copied = temp / "install-check/CheckSub.app"
        run("ditto", *clean, volume/"CheckSub.app", copied)
        check_copy(copied, app)

    sums = temp / "SHA256SUMS"
    sums.write_text("".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (dmg, archive)))
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    for item in (dmg, archive, sums):
        shutil.copyfile(item, dist / (item.name + ".tmp"))
        (dist / (item.name + ".tmp")).replace(dist / item.name)
    print(f"Verified CheckSub {version} (build {info['CFBundleVersion']}) in dist/")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="checksub-release-", dir="/private/tmp") as directory:
        make_release(Path(directory))
