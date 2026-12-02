#!/bin/bash
# Builds Lumigrab.app into ./build
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Lumigrab"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

echo "==> Checking translations…"
python3 scripts/check_l10n.py

echo "==> Compiling (release, universal: Apple Silicon + Intel)…"
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/$APP_NAME"

echo "==> Icon…"
# Resources/AppIcon.icon is an Icon Composer document: one design with Default, Dark,
# Clear and Tinted looks. actool turns it into Assets.car (macOS 26+) and AppIcon.icns (older macOS).
ICON_OUT="$BUILD_DIR/icon"
rm -rf "$ICON_OUT" && mkdir -p "$ICON_OUT"
xcrun actool Resources/AppIcon.icon --compile "$ICON_OUT" --platform macosx --minimum-deployment-target 14.0 \
  --app-icon AppIcon --output-partial-info-plist "$ICON_OUT/partial.plist" >/dev/null

echo "==> App bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Localization"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ICON_OUT/AppIcon.icns" "$ICON_OUT/Assets.car" "$APP/Contents/Resources/"
cp Resources/Localization/*.json "$APP/Contents/Resources/Localization/"

# One .lproj per supported language so macOS localizes its own menus (Hide, Quit, Window…).
for lang in $(/usr/libexec/PlistBuddy -c "Print :CFBundleLocalizations" Resources/Info.plist | sed '1d;$d'); do
  mkdir -p "$APP/Contents/Resources/$lang.lproj"
  printf '"CFBundleDisplayName" = "Lumigrab";\n' > "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"
done

codesign --force --deep --sign - "$APP" >/dev/null
echo "==> Done: $APP"
