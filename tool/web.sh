#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../web"
../tool/data.sh
rm -rf build/work
mkdir -p build/work
dart compile js -O2 --no-source-maps web/worker.dart -o build/work/worker.js &
worker=$!
dart compile js -O2 --no-source-maps web/mesh_worker.dart -o build/work/mesh.js &
mesh=$!
dart compile js -O2 --no-source-maps web/mod_worker.dart -o build/work/mods.js &
mods=$!
dart compile js -O2 --no-source-maps web/main.dart -o build/work/main.js
wait "$worker"
wait "$mesh"
wait "$mods"
python3 -B ../tool/site.py
rm -r build/work
