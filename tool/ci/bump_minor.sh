#!/usr/bin/env bash
# Release version bump: raises the MINOR part of `version:` in pubspec.yaml
# and resets PATCH to 0, keeping the +build part as it is.
# 1.0.3+0 -> 1.1.0+0. Prints the new version name (without +build).
#
# Pull requests bump PATCH by hand (1.0.0+0 -> 1.0.1+0); the Release builds
# workflow runs this and commits the result to main.
set -euo pipefail

file="${1:-pubspec.yaml}"
line=$(grep -E '^version: *[0-9]+\.[0-9]+\.[0-9]+' "$file" || true)
if [ -z "$line" ]; then
  echo "No 'version: X.Y.Z' line in $file" >&2
  exit 1
fi
current=$(echo "$line" | sed -E 's/^version: *([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
build=$(echo "$line" | sed -nE 's/^version: *[0-9.]+(\+[0-9]+).*/\1/p')
IFS=. read -r major minor _patch <<< "$current"
next="$major.$((minor + 1)).0"
sed -i -E "s/^version: *.*/version: $next$build/" "$file"
echo "$next"
