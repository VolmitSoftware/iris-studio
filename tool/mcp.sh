#!/usr/bin/env bash
# The stdio adapter runs outside Flutter and has no runtime dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f app/lib/iris_release.dart ]] || tool/data.sh
mkdir -p build
out=build/iris-studio-mcp
case $(uname -s) in MINGW*|MSYS*) out=$out.exe ;; esac
sources=$(git hash-object --no-filters tool/iris_studio_mcp.dart app/lib/iris_{data,options,release}.dart | git hash-object --stdin)
if [[ ! -x "$out" || $(cat "$out.sources" 2>/dev/null) != "$sources" ]]; then
  dart compile exe tool/iris_studio_mcp.dart -o "$out.$$"
  mv "$out.$$" "$out"
  echo "$sources" > "$out.sources"
fi
