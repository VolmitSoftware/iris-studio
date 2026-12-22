#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../web"
../tool/data.sh
../tool/arcane.sh
rm -rf build/work
mkdir -p build/work
dart compile js -O2 --no-source-maps web/worker.dart -o build/work/worker.js &
worker=$!
dart compile js -O2 --no-source-maps web/main.dart -o build/work/main.js
wait "$worker"
python3 -B ../tool/site.py
rm -r build/work
