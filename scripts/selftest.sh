#!/bin/bash
# Compiles the engine (no UI) with tests/SelfTest.swift and runs it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
SRC=Sources/Lumigrab
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos14.0 \
  $SRC/Process.swift $SRC/Tools.swift $SRC/Models.swift $SRC/YTDLP.swift $SRC/HDR.swift \
  $SRC/Encoder.swift $SRC/Media.swift $SRC/Downloads.swift $SRC/AppModel.swift $SRC/Localization.swift tests/SelfTest.swift -o build/lumigrab-selftest
exec build/lumigrab-selftest "$@"
