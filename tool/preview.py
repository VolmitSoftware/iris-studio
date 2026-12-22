"""Prepare a file-only, auto-refreshing workbench separate from public Hosting."""
import base64
from hashlib import sha256
import json
import os
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory

from bundles import unpack

# Repeat the Hosting manifest and credential checks before exposing a build.
build = runpy.run_path(str(Path(__file__).with_name("hosting.py")))
root = build["root"]
target = build["stage"].parent / "preview"
if target.is_symlink():
    raise SystemExit("Cannot write a linked development folder")
target.mkdir(exist_ok=True)
version = sha256()


def local_media():
    """Only the private file preview may use the media that tests cached."""
    index = json.loads(unpack((root / "app/lib/assets/media.gz").read_bytes())["index.json"])
    directory = root / ".cache/mojang" / index["version"]
    spans = {}
    for span in index["spans"]:
        file = directory / "spans" / span["sha256"]
        if not file.is_file():
            return ""
        data = file.read_bytes()
        if sha256(data).hexdigest() != span["sha256"]:
            raise SystemExit(f"Damaged Minecraft cache: {file}")
        spans[span["sha256"]] = base64.b64encode(data).decode("ascii")
    cache = directory / "preview.js"
    if cache.resolve() != cache:
        raise SystemExit("Cannot use a linked preview cache")
    script = b"window.irisPreviewSpans=" + json.dumps(spans).encode() + b";\n"
    version.update(script)
    with TemporaryDirectory(dir=cache.parent) as scratch:
        pending = Path(scratch) / "preview.js"
        pending.write_bytes(script)
        pending.replace(cache)
    print(f"Local preview uses the cached Minecraft {index['version']} media")
    return f'<script defer src="../../{cache.relative_to(root)}?v={sha256(script).hexdigest()}"></script>\n'


def insert(html, before, text):
    if html.count(before) != 1:
        raise SystemExit(f"Expected one {before} in index.html")
    return html.replace(before, text + before)


names = {"index.html", "current.js"}
with TemporaryDirectory(dir=target.parent) as scratch:
    for name, data in build["checked_assets"]():
        version.update(name.encode() + data)
        if name == "index.html":
            html = data.decode()
            continue
        names.add(name)
        dest = target / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.parent.resolve() != dest.parent:
            raise SystemExit(f"Linked development directory: {name}")
        link = os.path.relpath(build["source"] / name, dest.parent)
        if dest.is_symlink() and os.readlink(dest) == link:
            continue
        pending = Path(scratch) / "asset"
        pending.symlink_to(link)
        pending.replace(dest)
    script = Path(__file__).with_name("refresh.js").read_text()
    version.update(script.encode())
    media = local_media()
    digest = version.hexdigest()
    html = insert(html, ' lang="en">', " data-studio-preview")
    html = insert(html, '<script defer src="static/app/', media)
    html = insert(html, "</head>", "<script>\n" + script.replace("BUILD_ID", digest) + "\n</script>\n")
    for name, text in [("index.html", html), ("current.js", f"window.irisBuild='{digest}';\n")]:
        pending = Path(scratch) / name
        pending.write_text(text)
        pending.replace(target / name)
# Every build replaces web/build, so links to its older names are dead.
for path in sorted(target.rglob("*"), reverse=True):
    if path.is_symlink() or path.is_file():
        if path.relative_to(target).as_posix() not in names:
            path.unlink()
    elif not any(path.iterdir()):
        path.rmdir()
print((target / "index.html").as_uri())
