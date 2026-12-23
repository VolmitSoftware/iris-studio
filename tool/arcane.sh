#!/usr/bin/env bash
# Places the Arcane UI commits named in tool/arcane.txt in build/arcane.
# "tool/arcane.sh pin" moves them to main. ARCANE_HOME names a folder with
# checkouts to read instead of GitHub, for commits that are not pushed yet.
set -euo pipefail
cd "$(dirname "$0")/.."
from=${ARCANE_HOME:-https://github.com/TimeZone-LLC}
mkdir -p build/arcane

if [[ ${1:-} == pin ]]; then
  while read -r name _; do
    commit=$(git ls-remote "$from/$name" refs/heads/main | cut -f1)
    [[ -n $commit ]] || { echo "No main branch in $from/$name" >&2; exit 1; }
    echo "$name $commit"
  done < tool/arcane.txt > build/arcane.txt
  mv build/arcane.txt tool/arcane.txt
fi

while read -r name commit; do
  target=build/arcane/$name
  # Pub reads the package on every build, so only replace it after a change.
  [[ $(cat "$target/.commit" 2>/dev/null) != "$commit" ]] || continue
  work=build/arcane/.$name
  rm -rf "$work" "$target"
  git init -q "$work"
  git -C "$work" fetch -q --depth=1 "$from/$name" "$commit"
  mkdir "$target"
  git -C "$work" archive FETCH_HEAD lib pubspec.yaml LICENSE | tar -x -C "$target"
  rm -rf "$work"
  echo "$commit" > "$target/.commit"
done < tool/arcane.txt
