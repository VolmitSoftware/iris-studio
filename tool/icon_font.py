"""Cut the fonts of Arcane UI down to what Studio can draw."""
from io import BytesIO
import json
import logging
from pathlib import Path
import re
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname

from fontTools import subset
from fontTools.ttLib import TTFont

logging.getLogger("fontTools").setLevel(logging.ERROR)


def package(config, name):
    config = Path(config).resolve()
    entry = next(p for p in json.loads(config.read_text())["packages"] if p["name"] == name)
    return Path(url2pathname(urlparse(urljoin(config.as_uri(), entry["rootUri"])).path))


def catalogue(arcane):
    text = (arcane / "lib/src/icons.dart").read_text()
    return {name: int(code, 16) for name, code in
            re.findall(r"static ArcaneGlyph (\w+)\([^)]*\) =>\s*ArcaneGlyph\((0x[0-9a-f]+)", text)}


def referenced(folders):
    names = set()
    for folder in folders:
        for file in Path(folder).rglob("*.dart"):
            if file.name != "icons.dart":
                names.update(re.findall(r"\bArcaneIcon\.(\w+)", file.read_text()))
    return names


def cut(font, icons, names):
    """The woff2 bytes with the glyphs of [names]. Fails when one is missing."""
    unknown = sorted(names - icons.keys())
    if unknown or not names:
        raise SystemExit(f"Unknown icons: {', '.join(unknown) or 'none found'}")
    codes = {icons[name] for name in names}
    held = TTFont(font).getBestCmap()
    missing = sorted(name for name in names if icons[name] not in held)
    if missing:
        raise SystemExit(f"Icons without a glyph: {', '.join(missing)}")
    data = keep(font, codes)
    if set(TTFont(BytesIO(data)).getBestCmap()) != codes:
        raise SystemExit("The icon font lost a glyph")
    return data


def keep(font, codes):
    options = subset.Options()
    options.flavor = "woff2"
    options.layout_features = ["calt", "ccmp", "kern", "lnum", "locl", "mark", "mkmk", "pnum", "tnum"]
    options.hinting = False
    options.notdef_outline = True
    source = subset.load_font(str(font), options)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=codes)
    subsetter.subset(source)
    out = BytesIO()
    source.flavor = "woff2"
    source.save(out)
    return out.getvalue()


# Latin with its punctuation, arrows and signs. The rest falls back to the system font.
LATIN = {*range(0x20, 0x7f), *range(0xa0, 0x100), *range(0x2010, 0x2027), *range(0x2190, 0x2194), 0x2212, 0x2248}


def studio_fonts(root):
    """The fonts of the page and their notices, by file name."""
    config = root / "web/.dart_tool/package_config.json"
    arcane, adapter = package(config, "arcane_ui"), package(config, "arcane_ui_jaspr")
    folder = adapter / "lib/fonts"
    names = referenced([root / "app/lib", root / "web/web", arcane / "lib", adapter / "lib"])
    return {
        "lucide.woff2": cut(folder / "lucide.woff2", catalogue(arcane), names),
        "Inter-400-700.woff2": keep(folder / "Inter-400-700.woff2", LATIN),
        "Hack-Regular.woff2": keep(folder / "Hack-Regular.woff2", LATIN),
        "Hack-Bold.woff2": keep(folder / "Hack-Bold.woff2", LATIN),
        "LICENSE.txt": (folder / "LICENSE.txt").read_bytes(),
        "NOTICES.txt": (folder / "NOTICES.txt").read_bytes(),
    }
