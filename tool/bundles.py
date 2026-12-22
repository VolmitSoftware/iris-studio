"""Pack app data. One gzip stream holds a u32 little-endian header length, a
JSON list of [name, size] and the file bytes in that order.

    python3 tool/bundles.py <folder or ZIP> app/lib/assets/<name>.gz
"""
import gzip
import json
from pathlib import Path, PurePosixPath
import struct
import sys
from zipfile import ZipFile


def read_source(source):
    """Every file in a folder or a ZIP, sorted by name."""
    source = Path(source)
    if source.is_dir():
        files = {file.relative_to(source).as_posix(): file.read_bytes()
                 for file in source.rglob("*") if file.is_file() and not file.name.startswith(".")}
    else:
        with ZipFile(source) as archive:
            if archive.testzip() is not None:
                raise SystemExit(f"Damaged archive: {source}")
            names = [entry.filename for entry in archive.infolist() if not entry.is_dir()]
            if len(names) != len(set(names)):
                raise SystemExit(f"Repeated file in {source}")
            files = {name: archive.read(name) for name in names}
    if not files:
        raise SystemExit(f"No files in {source}")
    for name in files:
        path = PurePosixPath(name)
        if path.is_absolute() or ".." in path.parts or "\\" in name:
            raise SystemExit(f"Unsafe name in {source}: {name}")
    return dict(sorted(files.items()))


def pack(files):
    header = json.dumps([[name, len(data)] for name, data in files.items()],
                        ensure_ascii=False, separators=(",", ":")).encode()
    raw = struct.pack("<I", len(header)) + header + b"".join(files.values())
    return gzip.compress(raw, 9, mtime=0)


def unpack(data):
    raw = gzip.decompress(data)
    at = 4 + struct.unpack_from("<I", raw)[0]
    files = {}
    for name, size in json.loads(raw[4:at]):
        files[name] = raw[at:at + size]
        at += size
    if at != len(raw):
        raise SystemExit("Damaged bundle")
    return files


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    files = read_source(sys.argv[1])
    data = pack(files)
    Path(sys.argv[2]).write_bytes(data)
    print(f"{sys.argv[2]}   {len(files)} files   {len(data)} bytes")
