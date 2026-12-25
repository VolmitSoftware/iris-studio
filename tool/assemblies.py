"""Pack the structures of saved objects that one can start from.

    python3 tool/assemblies.py <folder with structures, objects and doors>
"""
import json
from pathlib import Path
import sys

from bundles import pack

# The templates by the name Studio shows, and the structure each is made from.
TEMPLATES = {"Sunken vaults": "vaults", "Cloister": "cloister", "Keep over crypts": "keep"}


def template(source, key):
    """The files of one structure. Objects lose their folder, Studio gives them the one of the new structure."""
    structure = json.loads((source / f"structures/{key}.json").read_text())
    assembly = structure["layout"]["assembly"]
    files, names = {}, {}
    for entries in ("start", "pieces", "caps"):
        for entry in assembly.get(entries, []):
            for place in entry["place"]:
                name = place.rsplit("/", 1)[-1]
                if names.setdefault(name, place) != place:
                    raise SystemExit(f"{key}: {names[name]} and {place} have the same name")
                files[f"objects/{name}.iob"] = (source / f"objects/{place}.iob").read_bytes()
                files[f"doors/{name}.json"] = compact(json.loads((source / f"doors/{place}.json").read_text()))
            entry["place"] = [place.rsplit("/", 1)[-1] for place in entry["place"]]
    return {"structure.json": compact(structure), **dict(sorted(files.items()))}


def compact(document):
    return json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    folder = Path(sys.argv[1])
    bundle = {f"{name}/{file}": data for name, key in TEMPLATES.items() for file, data in template(folder, key).items()}
    target = Path(__file__).resolve().parents[1] / "app/lib/assets/assemblies.gz"
    target.write_bytes(pack(bundle))
    print(f"{target.name}   {len(bundle)} files   {target.stat().st_size} bytes")
