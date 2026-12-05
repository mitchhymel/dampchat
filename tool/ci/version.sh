#!/usr/bin/env bash
# Works out the version name, build number and tag for a CI build and
# writes them to $GITHUB_OUTPUT (name=, number=, tag=).
#
# BUILD_NAME / BUILD_NUMBER, when set, win (the all-platforms Release
# workflow passes its own so every platform shares one version). Otherwise:
# - name: `version:` in pubspec.yaml, without the +build part.
# - number: minutes since 2026-01-01 UTC. It goes up across every workflow
#   (a per-workflow run number would restart at 1 in each one), so Android
#   version codes and TestFlight build numbers never go backwards.
set -euo pipefail

name="${BUILD_NAME:-}"
number="${BUILD_NUMBER:-}"
if [ -z "$name" ]; then
  name=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
fi
if [ -z "$number" ]; then
  number=$(( ($(date -u +%s) - 1767225600) / 60 ))
fi

echo "Version $name, build $number"
{
  echo "name=$name"
  echo "number=$number"
  echo "tag=v$name-build.$number"
} >> "${GITHUB_OUTPUT:-/dev/stdout}"
