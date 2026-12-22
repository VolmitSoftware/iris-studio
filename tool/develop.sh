#!/usr/bin/env bash
# Run the native editor with Flutter's debugger. Do not start an HTTP site.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
tool/engine.sh
tool/mac-libraries.sh "$(cat build/engine-path)"
# Xcode embeds the engine before signing the debug bundle.
unset IRIS_STUDIO_ENGINE
tool/arcane.sh
cd desktop
flutter pub get --offline --enforce-lockfile
../tool/mcp.sh
exec flutter run -d macos --debug --hot --no-pub --no-devtools --no-dds --pid-file="../build/live.pid"
