#!/usr/bin/env bash
# Places the published Arcane UI adapters plus tool/arcane_ui_*.patch in
# build/arcane for both clients. Run "tool/arcane.sh patch" to renew the
# patches from the sibling TimeZone-LLC checkouts.
set -euo pipefail
cd "$(dirname "$0")/.."
version=0.1.0-beta.1
mkdir -p build/arcane

published() {
  rm -rf "build/arcane/$1-$version"
  dart pub unpack "$1:$version" --no-resolve --output build/arcane >/dev/null
}

for name in arcane_ui_jaspr arcane_ui_flutter; do
  target=build/arcane/$name
  if [[ ${1:-} == patch ]]; then
    checkout=../../TimeZone-LLC/$name
    [[ -d $checkout/lib ]] || { echo "No checkout at $checkout" >&2; exit 1; }
    published "$name"
    (cd "build/arcane/$name-$version" && git diff --no-index --no-prefix --no-color lib "$OLDPWD/$checkout/lib" || true) \
      | sed -E "s#^(diff --git lib/[^ ]+) .*/$name/(lib/.*)#\1 \2#; s#^\+\+\+ .*/$name/(lib/.*)#+++ \1#" > "tool/$name.patch"
    rm -rf "build/arcane/$name-$version"
  else
    # Pub reads the package on every build, so only replace it after a change.
    stamp="$version $(git hash-object "tool/$name.patch")"
    if [[ $(cat "$target/.studio" 2>/dev/null) != "$stamp" ]]; then
      published "$name"
      patch -s -p0 -d "build/arcane/$name-$version" < "tool/$name.patch"
      echo "$stamp" > "build/arcane/$name-$version/.studio"
      rm -rf "$target"
      mv "build/arcane/$name-$version" "$target"
    fi
  fi
done
