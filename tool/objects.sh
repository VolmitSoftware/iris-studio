#!/usr/bin/env bash
# Compile the Java bridge into an engine folder, unless it holds these sources.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
engine=$1
stamp=$engine/lib/studio-objects.sources
sources=$(git hash-object --no-filters tool/objects.sh tool/studio-libraries.py tool/Studio*.java | git hash-object --stdin)
if [[ -f $engine/lib/studio-objects.jar && $(cat "$stamp" 2>/dev/null) == "$sources" ]]; then
  exit
fi
python3 tool/studio-libraries.py "$engine/lib"
classes=$(mktemp -d "$PWD/build/studio.XXXXXX")
trap 'rm -rf "$classes"' EXIT
javac -proc:none -cp "$engine/lib/*" -d "$classes" tool/Studio*.java
jar cf "$engine/lib/studio-objects.jar" -C "$classes" .
echo "$sources" > "$stamp"
