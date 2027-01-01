#!/bin/bash
# Draws the picture behind the disk image's window: scripts/make_background.sh <output-dir>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?out dir}"
mkdir -p "$OUT"
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" -o "$OUT/make" \
  scripts/make_background.swift Sources/Lumigrab/Views/Suzani.swift Sources/Lumigrab/Views/Theme.swift
"$OUT/make" "$OUT"
