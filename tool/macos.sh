#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
. tool/release.sh
tool/engine.sh
tool/mac-libraries.sh "$(cat build/engine-path)"
version=$(release irisVersion)
tool/arcane.sh
cd desktop
flutter pub get --offline --enforce-lockfile
../tool/mcp.sh

# Flutter 3.47.9's AOT compiler drops private window FFI structs still
# referenced by the macOS snapshot. Override just the affected file for
# this build and link unchanged sources directly to the local SDK.
if flutter --version | grep -q 'Flutter 3.47.9 '; then
  overlay=$(mktemp -d "$PWD/../build/flutter.XXXXXX")
  cp .dart_tool/package_config.json "$overlay/normal.config"
  trap 'mv "$overlay/normal.config" .dart_tool/package_config.json && rm -rf "$overlay"' EXIT
  python3 - "$overlay" <<'PY'
from pathlib import Path
from urllib.parse import unquote, urlparse
import json, sys, re
config = Path('.dart_tool/package_config.json')
data = json.loads(config.read_text())
item = next(i for i in data['packages'] if i['name']=='flutter')
source = Path(unquote(urlparse(item['rootUri']).path))
target = Path(sys.argv[1]).resolve()
(target/'pubspec.yaml').symlink_to(source/'pubspec.yaml')
changed = Path('lib/src/widgets/_window_macos.dart')
for parent in reversed(list(changed.parents)[:-1]):
    (target/parent).mkdir()
    for f in (source/parent).iterdir():
        if f != source/changed and f not in (source/changed).parents:
            (target/parent/f.name).symlink_to(f)
text, count = re.subn(r'(?m)^final class _\w+ extends Struct',r"@pragma('vm:entry-point')\n\g<0>",(source/changed).read_text())
if not count:
    raise SystemExit('Expected macOS window structs in the Flutter SDK')
(target/changed).write_text(text)
item['rootUri'] = target.as_uri()
config.write_text(json.dumps(data))
PY
fi
flutter build macos --release --no-pub --build-name="$version" --build-number="${GITHUB_RUN_NUMBER:-1}"
python3 ../tool/package_macos.py
