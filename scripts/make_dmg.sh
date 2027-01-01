#!/bin/bash
# Builds the installer and the disk image: dist/Lumigrab-<version>.dmg
#
# The disk image holds one item, "Install Lumigrab". It opens in the Mac's language, lets the person
# pick another one, copies Lumigrab into Applications, makes Lumigrab open in the chosen language
# and starts it.
#
#   ./scripts/make_dmg.sh              builds Lumigrab.app first (scripts/build.sh)
#   ./scripts/make_dmg.sh --skip-app   uses the existing build/Lumigrab.app
#
# The styled Finder window (background, icon position) is written by Finder itself, so macOS may ask
# once whether this terminal may control Finder. Without it the disk image still works, in a plain window.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
BUILD=build
INS_NAME="Install Lumigrab"
INS="$BUILD/$INS_NAME.app"
EXE="LumigrabInstaller"
DIST=dist
DMG="$DIST/Lumigrab-$VERSION.dmg"
VOL="Lumigrab $VERSION"   # with the version, so an older disk image may stay open beside it
MNT="/Volumes/$VOL"

# What goes to people speaks every language: a missing translation stops the build here.
python3 scripts/check_l10n.py --release
[[ "${1:-}" == "--skip-app" ]] || ./scripts/build.sh
[[ -d "$BUILD/Lumigrab.app" && -f "$BUILD/icon/Assets.car" ]] || { echo "Run scripts/build.sh first"; exit 1; }
if grep -qa "bin-first-launch" "$BUILD/Lumigrab.app/Contents/MacOS/Lumigrab"; then
  echo "build/Lumigrab.app is the copy for trying out the first launch. Run scripts/build.sh without --first-launch."; exit 1
fi

echo "==> Background…"
BG="$BUILD/background"
rm -rf "$BG"
./scripts/make_background.sh "$BG"

echo "==> Compiling the installer (universal: Apple Silicon + Intel)…"
SDK=$(xcrun --sdk macosx --show-sdk-path)
SRC=(Installer/*.swift Sources/Lumigrab/{Localization,MenuCleaner,AboutApp}.swift Sources/Lumigrab/Views/{Theme,Suzani}.swift)
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$arch-apple-macos14.0" \
    -o "$BUILD/installer-$arch" "${SRC[@]}"
done
lipo -create "$BUILD/installer-arm64" "$BUILD/installer-x86_64" -output "$BUILD/installer"

echo "==> Installer bundle…"
rm -rf "$INS"
R="$INS/Contents/Resources"
mkdir -p "$INS/Contents/MacOS" "$R/Localization"
cp "$BUILD/installer" "$INS/Contents/MacOS/$EXE"
cp "$BUILD/icon/AppIcon.icns" "$BUILD/icon/Assets.car" "$R/"
cp Installer/Localization/*.json "$R/Localization/"
ditto "$BUILD/Lumigrab.app" "$R/Lumigrab.app"

# Info.plist and one .lproj per language: Finder shows the installer's name in the Mac's language.
python3 - "$INS" "$VERSION" "$EXE" <<'PY'
import json, os, plistlib, sys
ins, version, exe = sys.argv[1:4]
codes = sorted(f[:-5] for f in os.listdir("Installer/Localization") if f.endswith(".json"))
plistlib.dump({
    "CFBundleDevelopmentRegion": "en",
    "CFBundleExecutable": exe,
    "CFBundleIdentifier": "com.lumigrab.installer",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "Install Lumigrab",
    "CFBundleDisplayName": "Install Lumigrab",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": version,
    "CFBundleVersion": version,
    "CFBundleIconFile": "AppIcon",
    "CFBundleIconName": "AppIcon",
    "CFBundleLocalizations": codes,
    "LSHasLocalizedDisplayName": True,
    "LSMinimumSystemVersion": "14.0",
    "LSApplicationCategoryType": "public.app-category.utilities",
    "NSHighResolutionCapable": True,
    "NSHumanReadableCopyright": plistlib.load(open("Resources/Info.plist", "rb"))["NSHumanReadableCopyright"],
}, open(f"{ins}/Contents/Info.plist", "wb"))
for code in codes:
    name = json.load(open(f"Installer/Localization/{code}.json"))["ins.bundleName"].replace('"', '\\"')
    os.makedirs(f"{ins}/Contents/Resources/{code}.lproj", exist_ok=True)
    with open(f"{ins}/Contents/Resources/{code}.lproj/InfoPlist.strings", "w", encoding="utf-8") as f:
        f.write(f'"CFBundleDisplayName" = "{name}";\n"CFBundleName" = "{name}";\n')
PY

# Lumigrab.app inside keeps its own signature; the installer's seals it.
codesign --force --sign - "$INS" >/dev/null
codesign --verify --deep --strict "$INS"

echo "==> Disk image…"
STAGE="$BUILD/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE/.background"
ditto "$INS" "$STAGE/$INS_NAME.app"
tiffutil -cathidpicheck "$BG/dmg-background.png" "$BG/dmg-background@2x.png" \
  -out "$STAGE/.background/background.tiff" 2>/dev/null

[[ ! -e "$MNT" ]] || { echo "$MNT is already mounted — eject it and run again"; exit 1; }
RW="$BUILD/lumigrab-rw.dmg"
rm -f "$RW"
SIZE_MB=$(( $(du -sm "$STAGE" | cut -f1) + 20 ))
hdiutil create -quiet -srcfolder "$STAGE" -volname "$VOL" -fs HFS+ -format UDRW -size "${SIZE_MB}m" -ov "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk '/Apple_HFS/ {print $1}')
detach() {
  [[ -n "${DEV:-}" ]] || return 0
  for _ in 1 2 3 4 5; do hdiutil detach -quiet "$DEV" && { DEV=; return 0; }; sleep 1; done
  hdiutil detach -quiet -force "$DEV"; DEV=
}
trap detach EXIT

# The window: 660×400 content, no toolbar, the drawn background, the installer on its shelf.
if osascript >/dev/null <<EOF
tell application "Finder"
  tell disk "$VOL"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    try
      set pathbar visible of w to false
    end try
    set the bounds of w to {200, 120, 860, 548}
    set o to the icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 128
    set text size of o to 13
    set label position of o to bottom
    set shows item info of o to false
    set shows icon preview of o to false
    set background picture of o to file ".background:background.tiff"
    set position of item "$INS_NAME.app" of w to {330, 234}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
then
  for _ in $(seq 20); do [[ -f "$MNT/.DS_Store" ]] && break; sleep 0.5; done
  [[ -f "$MNT/.DS_Store" ]] && echo "   window layout saved" || echo "   warning: Finder didn't save the window layout"
else
  echo "   warning: Finder layout skipped (allow this terminal to control Finder for the styled window)"
fi

# The disk's own icon. Set after Finder is done: Finder removes a .VolumeIcon.icns it finds while
# laying out the window.
cp "$BUILD/icon/AppIcon.icns" "$MNT/.VolumeIcon.icns"
"$(xcrun -f SetFile)" -a C "$MNT"

rm -rf "$MNT/.fseventsd" "$MNT/.Trashes" 2>/dev/null || true
sync
detach

mkdir -p "$DIST"
rm -f "$DMG"
hdiutil convert -quiet "$RW" -format ULMO -o "$DMG"   # LZMA; macOS 10.15+
rm -f "$RW"
echo "==> Done: $DMG ($(du -h "$DMG" | cut -f1))"
