#!/bin/bash
# Renders the installer's screens offscreen to PNG files (no screen access needed).
# Usage: scripts/installer_snapshot.sh <out-dir> [language codes…, e.g. uz ru ar]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?out dir}"; shift
mkdir -p "$OUT" build/installer-snapshot
[[ -f build/background/installer-dark.png ]] || swift scripts/make_background.swift build/background
# Texts are read from Localization/ next to the executable, as in the installer bundle.
rm -rf build/installer-snapshot/Localization
cp -R Installer/Localization build/installer-snapshot/Localization
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 \
  -o build/installer-snapshot/snapshot \
  Installer/InstallerViews.swift Installer/InstallerEngine.swift \
  Sources/Lumigrab/Localization.swift Sources/Lumigrab/MenuCleaner.swift tests/InstallerSnapshot.swift
exec build/installer-snapshot/snapshot "$OUT" "$@"
