#!/bin/bash
# Compiles the player (no pages) with tests/WatchTest.swift and plays real videos off the screen, without a sound.
# Usage: scripts/watchtest.sh <folder with bunny.json, dubbed.json, hdr.json> [step …]
# The folder is made by scripts/teststream.py, which has to run meanwhile; analyses from "yt-dlp -J" do as well.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
SRC=Sources/Lumigrab
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos14.0 $(ls $SRC/*.swift | grep -v -e /App.swift -e /DockIcon.swift -e /AppIcon.swift) tests/WatchTest.swift -o build/lumigrab-watchtest
exec build/lumigrab-watchtest "$@"
