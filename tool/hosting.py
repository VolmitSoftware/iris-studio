"""Stage only the offline browser runtime. This tool never authenticates or deploys."""
from fnmatch import fnmatchcase
from hashlib import sha256
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
source = root / "web/build"
stage = root / "build/hosting"
config = json.loads((root / "firebase.json").read_text())["hosting"]
if config["public"] != "build/hosting":
    raise SystemExit("Unexpected Hosting public directory")
if stage.is_symlink() or stage.parent.is_symlink():
    raise SystemExit("Cannot stage into a linked build folder")
stage.parent.mkdir(exist_ok=True)


def cache_rules(path):
    """The Cache-Control values that firebase.json gives one URL path."""
    return [header["value"] for rule in config["headers"]
            if rule["source"] == "**" or fnmatchcase(path, rule["source"].replace("**", "*"))
            for header in rule["headers"] if header["key"] == "Cache-Control"]


def checked_assets():
    manifest = source / "files.json"
    if not manifest.is_file():
        raise SystemExit("Run tool/web.sh first")
    files = json.loads(manifest.read_text())
    found = {file.relative_to(source).as_posix() for file in source.rglob("*") if file.is_symlink() or file.is_file()}
    if found != files.keys() | {"files.json"}:
        raise SystemExit(f"Not from tool/web.sh: {', '.join(sorted(found ^ (files.keys() | {'files.json'})))}")
    for name, digest in files.items():
        file = source / name
        if file.resolve() != file or not file.is_file() or file.stat().st_size == 0:
            raise SystemExit(f"Missing, empty or linked web asset: {name}")
        data = file.read_bytes()
        if sha256(data).hexdigest() != digest:
            raise SystemExit(f"Changed after the build: {name}")
        if any(marker in data for marker in (b"-----BEGIN PRIVATE KEY", b'"private_key_id"', b'"client_email"')):
            raise SystemExit(f"Unexpected credential material in {name}")
        fixed = not name.startswith("static/")
        for path in ("/" + name, *(["/"] if name == "index.html" else [])):
            if cache_rules(path) != ["no-cache" if fixed else "public, max-age=31536000, immutable"]:
                raise SystemExit(f"Wrong cache rules in firebase.json for {path}: {cache_rules(path)}")
        yield name, data


if __name__ == "__main__":
    count = 0
    with TemporaryDirectory(dir=stage.parent) as temp:
        output = Path(temp) / "hosting"
        for name, data in checked_assets():
            (output / name).parent.mkdir(parents=True, exist_ok=True)
            (output / name).write_bytes(data)
            count += 1
        if stage.exists():
            shutil.rmtree(stage)
        output.rename(stage)
    print(f"Staged {count} public assets in build/hosting")
