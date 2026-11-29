"""Per-ledger SQLite image library, seeded with the offline artwork supplied with the app."""
from i18n import T
import json
import os
import shutil
import sqlite3
from contextlib import closing, contextmanager
from pathlib import Path
from tempfile import NamedTemporaryFile

BUNDLED = Path(__file__).resolve().parent / "resources" / "logos.sqlite3"
APPLICATION_ID = 1499089991


def library_path(ledger):
    ledger = Path(ledger).resolve()
    return ledger.with_name("logos.sqlite3" if ledger.name == "ledger.sqlite3" else ledger.name + ".logos.sqlite3")


def attach_library(db):
    """Only writes that create, reference or remove a logo need both databases."""
    files = {row[1]: row[2] for row in db.execute("PRAGMA database_list")}
    if "icons" not in files:
        db.execute("ATTACH DATABASE ? AS icons", (library_path(files["main"]).as_uri() + "?mode=rw",))


@contextmanager
def read_library(ledger):
    uri = library_path(ledger).as_uri() + "?mode=ro"
    with closing(sqlite3.connect(uri, uri=True, timeout=8)) as db:
        db.row_factory = sqlite3.Row
        yield db


def prepare_library(ledger, main, owner, version):
    """Called under the ledger write lock. Commit copied images before retiring the old table."""
    destination = library_path(ledger)
    if not destination.exists():
        if version >= 6:
            raise sqlite3.DatabaseError(T("The icon library is missing. Restore it from the same backup: {name}", name=destination.name))
        with NamedTemporaryFile(dir=destination.parent, delete=False) as tmp:
            staged = Path(tmp.name)
        try:
            shutil.copyfile(BUNDLED, staged)
            os.replace(staged, destination)
        finally:
            staged.unlink(missing_ok=True)

    with closing(sqlite3.connect(destination.as_uri() + "?mode=rw", uri=True, timeout=8)) as icons, icons:
        if icons.execute("PRAGMA application_id").fetchone()[0] != APPLICATION_ID:
            raise sqlite3.DatabaseError(T("The icon library format is invalid. Check {name}", name=destination.name))
        icons.execute("ATTACH DATABASE ? AS bundled", (BUNDLED.as_uri() + "?mode=ro",))
        icons.execute("BEGIN IMMEDIATE")
        revision, existing_owner = icons.execute("SELECT revision,owner FROM main.library_info WHERE singleton=1").fetchone()
        if (version >= 6 or existing_owner is not None) and existing_owner != owner:
            raise sqlite3.DatabaseError(T("This icon library belongs to another ledger. Restore both files from the same backup."))
        bundled_revision = icons.execute("SELECT revision FROM bundled.library_info WHERE singleton=1").fetchone()[0]
        if revision != bundled_revision:
            for table in ("brands", "builtin_images"):
                icons.execute(f"DELETE FROM main.{table}")
                icons.execute(f"INSERT INTO main.{table} SELECT * FROM bundled.{table}")
        if revision != bundled_revision or existing_owner != owner:
            icons.execute("UPDATE main.library_info SET revision=?,owner=? WHERE singleton=1", (bundled_revision, owner))

        if version == 5:
            for row in main.execute("SELECT id,en,zh,mime,digest,image FROM main.custom_logos"):
                values = tuple(row)
                icons.execute("INSERT INTO main.custom_logos VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING", values)
                copied = icons.execute("SELECT id,en,zh,mime,digest,image FROM main.custom_logos WHERE id=?", (row[0],)).fetchone()
                if copied != values:
                    raise sqlite3.DatabaseError(T("Custom icon migration failed verification. The originals are still in the ledger."))


def list_brands(db):
    return [dict(id=r["id"], en=r["en"], zh=r["zh"], aliases=json.loads(r["aliases"]),
                 dark_plate=json.loads(r["provenance"]).get("dark_plate"), url="/brands/" + r["id"] + ".svg")
            for r in db.execute("SELECT id,en,zh,aliases,provenance FROM brands ORDER BY en COLLATE NOCASE,id")]


def subscription_plates(db, records):
    ids = sorted({r["logo_id"] for r in records if r.get("logo_id") and not r["logo_id"].startswith("custom-")})
    if not ids:
        return {}
    attach_library(db)
    plates = {}
    for start in range(0, len(ids), 500):
        batch = ids[start:start + 500]
        placeholders = ",".join("?" for _ in batch)
        for key, metadata in db.execute(f"SELECT id,provenance FROM icons.brands WHERE id IN ({placeholders})", batch):
            plates[key] = json.loads(metadata).get("dark_plate")
    return plates
