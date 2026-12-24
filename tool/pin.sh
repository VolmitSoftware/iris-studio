#!/usr/bin/env bash
# Move the Iris submodule to master, or to the branch, tag or full commit
# given, and renew what Studio takes from it. A person commits the result.
set -euo pipefail
cd "$(dirname "$0")/.."
. tool/release.sh
unset IRIS_DATA IRIS_HOME
[[ -e iris/.git ]] || git submodule update --init --depth=1 iris
if [[ -n $(git -C iris status --porcelain) ]]; then
  echo "Commit or remove the changes in iris/ first." >&2
  exit 1
fi
git -C iris fetch --depth=1 origin "${1:-master}"
git -C iris checkout --detach FETCH_HEAD
tool/data.sh
cd app
dart pub get --enforce-lockfile
indexed=$(python3 -c 'import gzip, re; print(re.search(rb"\"version\":\"([^\"]+)", gzip.open("lib/assets/media.gz").read())[1].decode())')
if [[ $indexed != $(cd .. && release minecraftVersion) ]]; then
  dart run tool/mojang_index.dart
fi
dart --packages=.dart_tool/package_config.json ../tool/docs/reference.dart || [[ $? == 2 ]]
dart analyze
dart test
cd ..
git status --short
