"""Read static SVG art and validate a browser-normalized thumbnail without extra dependencies."""
from i18n import T
import math
import re
import struct
import zlib
from xml.etree import ElementTree as ET

SVG = "http://www.w3.org/2000/svg"
XLINK = "http://www.w3.org/1999/xlink"
MAX_IMAGE = 1024 * 1024
ET.register_namespace("", SVG)
ET.register_namespace("xlink", XLINK)
DRAW = set("svg g defs title desc path circle ellipse rect line polyline polygon linearGradient radialGradient stop "
           "clipPath mask pattern symbol use style filter feGaussianBlur feOffset feBlend feMerge feMergeNode "
           "feFlood feComposite feColorMatrix text tspan".split())
PAINT = set("fill fill-rule fill-opacity stroke stroke-opacity stroke-width stroke-linecap stroke-linejoin "
            "stroke-miterlimit stroke-dasharray stroke-dashoffset opacity clip-path clip-rule mask color "
            "stop-color stop-opacity display visibility vector-effect paint-order filter flood-color flood-opacity "
            "font-family font-size font-weight font-style text-anchor dominant-baseline letter-spacing".split())
ATTRS = PAINT | set("id d x y x1 x2 y1 y2 cx cy r rx ry fx fy fr width height viewBox points transform "
                    "preserveAspectRatio gradientUnits gradientTransform offset spreadMethod maskUnits "
                    "maskContentUnits clipPathUnits patternUnits patternContentUnits patternTransform href class "
                    "filterUnits primitiveUnits stdDeviation in in2 result dx dy mode operator k1 k2 k3 k4 type values".split())
FRAGMENT = re.compile(r"#[a-zA-Z0-9_.:-]+")
LOCAL_PAINT = re.compile(r"url\(\s*['\"]?(#[a-zA-Z0-9_.:-]+)['\"]?\s*\)", re.I)


def static_paint(value):
    if re.search(r"[\\@{};]|/\*|://|data:|javascript:|var\(|image\(", value, re.I):
        raise ValueError(T("This SVG uses an unsupported style."))
    if "url" in value.lower() and not LOCAL_PAINT.fullmatch(value.strip()):
        raise ValueError(T("SVG colors and masks must be defined within the image."))
    return value


def static_stylesheet(css):
    """Keep common exported class styles without loading fonts or external resources."""
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S).strip()
    rules = []
    while css:
        rule = re.match(r"([^{}]+)\{([^{}]*)\}", css)
        if not rule:
            raise ValueError(T("Convert the icon's styles to static styles."))
        selectors = [s.strip() for s in rule[1].split(",")]
        if not all(re.fullmatch(r"(?:[.#]?[a-zA-Z_][\w-]*)(?:[.#][\w-]+)*", s) for s in selectors):
            raise ValueError(T("This SVG contains an unsupported selector."))
        styles = []
        for decl in rule[2].split(";"):
            prop, _, value = decl.partition(":")
            if prop.strip() in PAINT:
                styles.append(prop.strip() + ":" + static_paint(value.strip()))
        if styles:
            rules.append(",".join(selectors) + "{" + ";".join(styles) + "}")
        css = css[rule.end():].lstrip()
    return "".join(rules)


def clean_svg(raw):
    source = raw.decode("utf-8-sig").strip()
    if re.search(r"<!\s*(DOCTYPE|ENTITY)|<\?xml-stylesheet", source, re.I):
        raise ValueError(T("Remove external resources from this SVG."))
    try:
        root = ET.fromstring(source)
    except ET.ParseError as exc:
        raise ValueError(T("This SVG file is invalid.")) from exc
    if root.tag not in ("svg", f"{{{SVG}}}svg"):
        raise ValueError(T("Choose an SVG image."))
    ids = {}
    links = []
    count = 0
    def visit(node, depth):
        nonlocal count
        count += 1
        if depth > 48 or count > 6000:
            raise ValueError(T("This SVG has too many layers. Choose a simpler image."))
        tag = node.tag.removeprefix(f"{{{SVG}}}")
        if tag not in DRAW:
            raise ValueError(T("This SVG contains unsupported elements. Export a static SVG or choose a PNG."))
        node.tag = f"{{{SVG}}}{tag}"
        attrs = dict(node.attrib)
        node.attrib.clear()
        for decl in attrs.pop("style", "").split(";"):
            prop, _, value = decl.partition(":")
            if prop.strip() in PAINT:
                attrs[prop.strip()] = value.strip()
        for name, value in attrs.items():
            if name == f"{{{XLINK}}}href":
                name = "href"
            if name.lower().startswith("on"):
                raise ValueError(T("Choose a static SVG without animation or scripts."))
            if name not in ATTRS:
                continue
            if name == "href":
                if tag not in {"use", "linearGradient", "radialGradient", "pattern"} or not FRAGMENT.fullmatch(value):
                    raise ValueError(T("SVG references must point to shapes within the image."))
                links.append((tag, value[1:]))
            if name in PAINT:
                static_paint(value)
            node.set(name, value)
            if name == "id":
                ids[value] = node
        if tag == "style":
            node.text = static_stylesheet(node.text or "")
        elif tag not in {"title", "desc", "text", "tspan"}:
            node.text = None
        if tag != "tspan":
            node.tail = None
        for child in list(node):
            if child.tag in ("metadata", f"{{{SVG}}}metadata") or child.tag.endswith("}namedview"):
                node.remove(child)
            else:
                visit(child, depth + 1)
    visit(root, 0)
    shapes = {"path", "rect", "circle", "ellipse", "polygon", "polyline", "line", "use"}
    if not any(node.tag.removeprefix(f"{{{SVG}}}") in shapes or
               (node.tag == f"{{{SVG}}}text" and "".join(node.itertext()).strip()) for node in root.iter()):
        raise ValueError(T("This SVG contains no shapes."))
    for tag, target in links:
        if target not in ids:
            raise ValueError(T("This SVG references a missing shape."))
        if tag == "use" and any(n.tag == f"{{{SVG}}}use" for n in ids[target].iter()):
            raise ValueError(T("Convert nested SVG references to paths."))
    if "viewBox" in root.attrib:
        box = [float(x) for x in root.get("viewBox").replace(",", " ").split()]
        if len(box) != 4 or not all(math.isfinite(x) for x in box) or min(box[2:]) <= 0:
            raise ValueError(T("The SVG canvas dimensions are invalid."))
    return ET.tostring(root, encoding="utf-8")


def clean_png(raw):
    signature = b"\x89PNG\r\n\x1a\n"
    if not raw.startswith(signature):
        raise ValueError(T("Choose a PNG image."))
    kept = bytearray(signature)
    offset = len(signature)
    compressed = bytearray()
    dimensions = None
    while offset + 12 <= len(raw):
        size, kind = struct.unpack_from(">I4s", raw, offset)
        end = offset + size + 12
        if end > len(raw):
            break
        payload = raw[offset + 8:end - 4]
        crc = struct.unpack_from(">I", raw, end - 4)[0]
        if zlib.crc32(kind + payload) != crc:
            break
        if dimensions is None:
            if kind != b"IHDR" or size != 13:
                break
            w, h, depth, color, compression, filtering, interlace = struct.unpack(">IIBBBBB", payload)
            if not (1 <= w <= 512 and 1 <= h <= 512 and depth == 8 and color in (2, 6)
                    and (compression, filtering, interlace) == (0, 0, 0)):
                raise ValueError(T("Use the icon picker to resize the image to a PNG of 512 pixels or less."))
            dimensions = (w * (4 if color == 6 else 3) + 1, h)
        elif kind == b"IHDR":
            break
        if kind == b"IDAT":
            compressed.extend(payload)
        if kind in (b"IHDR", b"IDAT", b"IEND", b"tRNS"):
            kept.extend(raw[offset:end])
        if kind == b"IEND":
            stride, height = dimensions
            reader = zlib.decompressobj()
            try:
                pixels = reader.decompress(compressed, stride * height + 1)
            except zlib.error:
                break
            if (not size and end == len(raw) and reader.eof and not reader.unused_data
                    and len(pixels) == stride * height and all(f <= 4 for f in pixels[::stride])):
                return bytes(kept)
            break
        offset = end
    raise ValueError(T("This PNG is incomplete. Choose the image again."))
