"""Cut the Lucide font down to the icons that Studio and Arcane UI can draw."""
from io import BytesIO
import json
import logging
from pathlib import Path
import re
from urllib.parse import unquote, urljoin, urlparse

from fontTools import subset
from fontTools.ttLib import TTFont

logging.getLogger("fontTools").setLevel(logging.ERROR)


def package(config, name):
    config = Path(config).resolve()
    entry = next(p for p in json.loads(config.read_text())["packages"] if p["name"] == name)
    return Path(unquote(urlparse(urljoin(config.as_uri(), entry["rootUri"])).path))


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
    options = subset.Options()
    options.flavor = "woff2"
    options.layout_features = ["*"]
    options.notdef_outline = True
    source = subset.load_font(str(font), options)
    missing = sorted(name for name in names if icons[name] not in source.getBestCmap())
    if missing:
        raise SystemExit(f"Icons without a glyph: {', '.join(missing)}")
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=codes)
    subsetter.subset(source)
    out = BytesIO()
    source.flavor = "woff2"
    source.save(out)
    if set(TTFont(BytesIO(out.getvalue())).getBestCmap()) != codes:
        raise SystemExit("The icon font lost a glyph")
    return out.getvalue()


def studio_font(root):
    config = root / "web/.dart_tool/package_config.json"
    arcane, adapter = package(config, "arcane_ui"), package(config, "arcane_ui_jaspr")
    names = referenced([root / "app/lib", root / "web/web", arcane / "lib", adapter / "lib"])
    return cut(adapter / "lib/fonts/lucide.woff2", catalogue(arcane), names), adapter / "lib/fonts/LICENSE.txt"
