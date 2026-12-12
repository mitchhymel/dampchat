#!/bin/sh
# Checks ios/NotificationService/Megolm.swift against vodozemac on Linux:
#   docker run --rm -v "$PWD":/src -w /src swift:6.0-noble tool/ios/megolm_test/run.sh
# make_vectors.py (pip install vodozemac cryptography) regenerates the vectors.
set -e
here=$(cd "$(dirname "$0")" && pwd)
cp "$here/../../../ios/NotificationService/Megolm.swift" "$here/Sources/MegolmTest/Megolm.swift"
cd "$here"
swift run -c release MegolmTest "$here/../megolm_vectors.json"
