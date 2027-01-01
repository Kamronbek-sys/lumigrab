#!/bin/bash
# Builds Lumigrab.app into ./build
#   ./scripts/build.sh                  the app as people get it
#   ./scripts/build.sh --first-launch   a copy for trying out the first launch: it begins with "Let's get Lumigrab ready"
#                                       every time and deletes its components when it quits. make_dmg.sh refuses it.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Lumigrab"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

echo "==> Checking translations…"
python3 scripts/check_l10n.py

echo "==> Compiling (release, universal: Apple Silicon + Intel)…"
ARCHS=(--arch arm64 --arch x86_64)
if [[ "${1:-}" == "--first-launch" ]]; then ARCHS=(-Xswiftc -DFIRST_LAUNCH_EVERY_TIME --scratch-path "$BUILD_DIR/swiftpm-first-launch"); fi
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
# What the app adds to its engine; without anything Python has left beside it.
rsync -a --exclude __pycache__ --exclude .DS_Store Resources/engine-plugins "$APP/Contents/Resources/"

# One .lproj per supported language so macOS localizes its own menus (Hide, Quit, Window…).
# The same files hold the sentence the Mac shows when it asks about the Downloads folder.
python3 - "$APP/Contents/Resources" <<'PY'
import json, os, plistlib, sys
out = sys.argv[1]
text = lambda code: json.load(open(f"Resources/Localization/{code}.json"))["perm.downloads"]
same = {"fr-CA": "fr", "zh-HK": "zh-Hant"}
for lang in plistlib.load(open("Resources/Info.plist", "rb"))["CFBundleLocalizations"]:
    os.makedirs(f"{out}/{lang}.lproj", exist_ok=True)
    with open(f"{out}/{lang}.lproj/InfoPlist.strings", "w", encoding="utf-8") as f:
        for key, value in {"CFBundleDisplayName": "Lumigrab", "NSDownloadsFolderUsageDescription": text(same.get(lang, lang))}.items():
            f.write('"%s" = "%s";\n' % (key, value.replace("\\", "\\\\").replace('"', '\\"')))
PY

codesign --force --deep --sign - "$APP" >/dev/null
echo "==> Done: $APP"
