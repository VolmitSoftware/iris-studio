"""Assemble web/build from the compiled client in web/build/work and the app
data. Files under static/ carry a hash of their contents and never change.
files.json lists everything for tool/hosting.py and tool/preview.py."""
import base64
import gzip
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil

from icon_font import studio_fonts

root = Path(__file__).resolve().parents[1]
assets = root / "app/lib/assets"
module = root / "build/iris/browser"
build = root / "web/build"
work = build / "work"
output = {}
# What the page asks for by name: one file, or a folder for names with a slash.
files = {}


def put(path, data):
    if path in output or not data:
        raise SystemExit(f"Repeated or empty file: {path}")
    output[path] = data


def digest(*parts):
    total = sha256()
    for part in parts:
        total.update(sha256(part).digest())
    return total.hexdigest()[:12]


def receive(data):
    return b'document.currentScript.receive("' + base64.b64encode(data) + b'");'


def single(name, script):
    files[name] = f"static/data/{name}.{digest(script)}"
    put(files[name] + ".js", script)


def folder(name, entries):
    entries = dict(sorted(entries.items()))
    mark = digest(*(value for key, data in entries.items() for value in (key.encode(), data)))
    files[name + "/"] = f"static/{name}/{mark}/"
    for key, data in entries.items():
        put(files[name + "/"] + key, data)


for name in ("assemblies", "land", "landscapes", "media"):
    single(name, receive((assets / f"{name}.gz").read_bytes()))
if not (assets / "iris").is_dir():
    raise SystemExit("Run tool/data.sh for app/lib/assets/iris.")
loader = (module / "noise.js").read_bytes()
# Workers start from a Blob, because a page on disk cannot load one.
for name, variable, before in (("worker", b"irisWorker", loader), ("mesh", b"irisMesh", b""), ("mods", b"irisMods", b"")):
    single(name, b"window." + variable + b"=function(){self.scheduleImmediate=queueMicrotask.bind(self);\n"
           + before + (work / f"{name}.js").read_bytes() + b"\n};\n")
folder("iris", {f"{name}.js": receive((assets / f"iris/{name}.gz").read_bytes()) for name in ("editor", "shapes")})
for name in ("regions", "samples"):
    folder(name, {f"{file.stem}.js": receive(file.read_bytes()) for file in (assets / name).glob("*.gz")})
# One of the two builds is loaded, and only once something needs noise.
folder("noise", {"loader.js": loader, **{
    f"{name}.js": receive(gzip.compress((module / file).read_bytes(), 9, mtime=0))
    for name, file in (("wasm", "noise.wasm"), ("script", "noise-script.js"))}})
folder("stills", {file.name: file.read_bytes() for file in (assets / "stills").glob("*.webp")})
# One character outside Latin-1 makes a browser keep all of a script in two bytes each.
program = (root / "web/web/support.js").read_text() + (work / "main.js").read_text()
program = re.sub("[^\0-\x7f]", lambda found: json.dumps(found[0])[1:-1], program)
# main.js loads its parts from its own folder.
folder("app", {"main.js": program.encode("ascii"),
               **{part.name: part.read_bytes() for part in work.glob("main.js_*.part.js")}})

for name, data in studio_fonts(root).items():
    put(f"packages/arcane_ui_jaspr/fonts/{name}", data)
for file in sorted((assets / "icons").iterdir()):
    put(f"packages/iris_studio/icons/{file.name}", file.read_bytes())
for file in sorted((root / "web/web/brand").iterdir()):
    put(f"brand/{file.name}", file.read_bytes())


def fill(match):
    name = match[1]
    if name == "files":
        return json.dumps(files, separators=(",", ":"))
    group, _, rest = name.partition("/")
    path = files[group + "/"] + rest
    if path not in output:
        raise SystemExit(f"Unknown file in index.html: {name}")
    return path


put("index.html", re.sub(r"\{\{([^{}]+)\}\}", fill, (root / "web/web/index.html").read_text()).encode())
# An open file preview reads the old build until the new one is complete.
for old in build.iterdir():
    if old.is_dir() and old != work:
        shutil.rmtree(old)
    elif old.is_file():
        old.unlink()
for path, data in output.items():
    target = build / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
manifest = {path: sha256(data).hexdigest() for path, data in output.items()}
(build / "files.json").write_text(json.dumps(manifest, indent=0))
print(f"{len(manifest)} files in web/build")
