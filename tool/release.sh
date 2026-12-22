# shellcheck shell=bash
# Source from the repository root. The functions read what tool/data.sh wrote.

# release irisVersion | minecraftVersion | irisCommit
release() {
  sed -n "s/^const String $1 = '\(.*\)';$/\1/p" app/lib/iris_release.dart
}

# The libraries of an engine have to come from the Iris that the data came from.
same_iris() {
  local version
  version=$(release irisVersion)
  if [[ ! -f $1/core-$version.jar ]]; then
    echo "No engine of Iris $version in $1." >&2
    return 1
  fi
}
