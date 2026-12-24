#!/usr/bin/env bash
# Link a Java runtime and the libraries of Iris into build/engine.<digest>.
# The digest covers both, so a changed Iris is linked again. The previews know
# the blocks by the registries of the Studio data.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
. tool/release.sh
tool/data.sh
# The libraries are the same on every platform. IRIS_ENGINE_LIB reuses a set
# built elsewhere, so only the Java runtime is linked here.
libraries=${IRIS_ENGINE_LIB:-}
if [[ -z $libraries ]]; then
  iris=${IRIS_HOME:-iris}
  "$iris/gradlew" -p "$iris" :probe:installDist
  libraries=$iris/probe/build/install/probe/lib
fi
same_iris "$libraries"
linker=${IRIS_JLINK:-$(command -v jlink)}
if [[ $(uname -s) == Darwin && -z ${IRIS_JLINK:-} ]]; then
  # Homebrew's font manager links to external libraries that are unavailable
  # inside the application sandbox. Prefer a self-contained Java 25 JDK.
  for candidate in "${GRADLE_USER_HOME:-$HOME/.gradle}"/jdks/eclipse_adoptium-25-*-os_x.*/*/Contents/Home/bin/jlink; do
    if [[ -x "$candidate" ]] && file "$candidate" | grep -q "$(uname -m)"; then
      linker=$candidate
      break
    fi
  done
fi
mkdir -p build
registries=build/iris/registries.json
# Git Bash paths such as /d/a mean nothing to Dart, Python or Java.
root=$(pwd -W 2>/dev/null || pwd)
digest=$({
  echo "$linker"
  "$linker" --version
  ls "$libraries"
  git hash-object --no-filters tool/engine.sh "$registries" "$libraries"/*
} | git hash-object --stdin)
engine=$root/build/engine.${digest:0:12}
if [[ ! -d $engine ]]; then
  stage=$(mktemp -d "$root/build/stage.XXXXXX")
  trap 'rm -rf "$stage"' EXIT
  "$linker" --add-modules java.se,jdk.incubator.vector,jdk.management,jdk.unsupported,jdk.attach,jdk.jfr,jdk.crypto.ec,jdk.zipfs --strip-debug --no-header-files --no-man-pages --output "$stage/runtime"
  cp -R "$libraries" "$stage/lib"
  cp "$registries" "$stage/lib/"
  if [[ $(uname -s) == Darwin ]]; then
    if otool -L "$stage"/runtime/lib/*.dylib | grep -E '/opt/homebrew/|/usr/local/' >/dev/null; then
      echo "Use IRIS_JLINK with a self-contained Temurin 25 JDK." >&2
      exit 1
    fi
    # The Iris GPU backend uses EGL/GLX. On macOS use its Java2D renderer.
    rm -f "$stage"/lib/lwjgl*.jar
  fi
  mv "$stage" "$engine"
fi
last=$(cat build/engine-path 2>/dev/null || true)
echo "$engine" > build/engine-path
if [[ $last != "$engine" && $last == "$root/build/engine."* ]]; then
  rm -rf "$last"
fi
