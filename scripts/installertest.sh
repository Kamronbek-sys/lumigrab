#!/bin/bash
# Checks the installer without installing anything: scripts/installertest.sh
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/installer-test
mkdir -p "$OUT"
rm -rf build/installer-test/Localization
cp -R Installer/Localization "$OUT/Localization"
xcrun swiftc -Onone -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" -o "$OUT/test" \
  Installer/InstallerViews.swift Installer/InstallerEngine.swift \
  Sources/Lumigrab/{Localization,MenuCleaner,AboutApp}.swift Sources/Lumigrab/Views/{Theme,Suzani}.swift tests/InstallerTest.swift
exec "$OUT/test"
