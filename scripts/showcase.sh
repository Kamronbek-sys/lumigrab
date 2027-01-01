#!/bin/bash
# Renders feature screenshots for release pages (real videos, Russian by default) offscreen.
# Usage: scripts/showcase.sh <out-dir> [language code]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build "${1:?out dir}"
ls Sources/Lumigrab/*.swift Sources/Lumigrab/Views/*.swift | grep -v '/App.swift$' > build/showcase-sources.txt
echo tests/Showcase.swift >> build/showcase-sources.txt
tr '\n' '\0' < build/showcase-sources.txt | xargs -0 swiftc -O -parse-as-library -swift-version 5 \
  -target arm64-apple-macos14.0 -o build/lumigrab-showcase
exec build/lumigrab-showcase "$@"
