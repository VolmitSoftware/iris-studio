#!/usr/bin/env bash
# Take the Studio data from Iris: IRIS_DATA names a finished iris.zip,
# IRIS_HOME another Iris checkout than the submodule.
set -euo pipefail
cd "$(dirname "$0")/.."
data=${IRIS_DATA:-}
if [[ -z $data ]]; then
  iris=${IRIS_HOME:-iris}
  if [[ ! -x $iris/gradlew ]]; then
    echo "Run git submodule update --init, or set IRIS_HOME to an Iris checkout." >&2
    exit 1
  fi
  "$iris/gradlew" -p "$iris" :probe:studioData
  data=$iris/probe/build/studio-data/iris.zip
fi
python3 -B tool/data.py "$data"
