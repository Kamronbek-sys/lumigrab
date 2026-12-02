#!/bin/bash
# Renders the app's screens offscreen to PNG files (no screen access needed).
# Usage: scripts/snapshot.sh <out-dir> <YouTube URL with HDR> [language code, e.g. uz]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build "${1:?out dir}"
ls Sources/Lumigrab/*.swift Sources/Lumigrab/Views/*.swift | grep -v '/App.swift$' > build/snapshot-sources.txt
echo tests/Snapshot.swift >> build/snapshot-sources.txt
tr '\n' '\0' < build/snapshot-sources.txt | xargs -0 swiftc -O -parse-as-library -swift-version 5 \
  -target arm64-apple-macos14.0 -o build/lumigrab-snapshot
exec build/lumigrab-snapshot "$@"
