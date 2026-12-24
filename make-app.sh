#!/bin/sh
# Build KComm and package it as kcomm.app for macOS.
set -e
cd "$(dirname "$0")"
LAZARUS=${LAZARUS:-/Applications/lazarus}
"$LAZARUS/lazbuild" --lazarusdir="$LAZARUS" --ws=cocoa "$@" kcomm.lpi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/kcomm.app/Contents"
mkdir -p "$APP/MacOS" "$APP/Resources" "$TMP/kcomm.iconset"
cp kcomm "$APP/MacOS/kcomm"
cp *.dat "$APP/Resources/"
for size in 16 32 128 256; do
  sips -s format png -z $size $size res/kc.ico --out "$TMP/kcomm.iconset/icon_${size}x${size}.png" >/dev/null
done
iconutil -c icns -o "$APP/Resources/kcomm.icns" "$TMP/kcomm.iconset"
cat > "$APP/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>KComm</string>
  <key>CFBundleDisplayName</key><string>KComm</string>
  <key>CFBundleExecutable</key><string>kcomm</string>
  <key>CFBundleIdentifier</key><string>com.g4ilo.kcomm</string>
  <key>CFBundleIconFile</key><string>kcomm</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.1</string>
  <key>CFBundleVersion</key><string>2.1</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
P
codesign --force --sign - "$TMP/kcomm.app"
rm -rf kcomm.app
mv "$TMP/kcomm.app" kcomm.app
echo "Built $(pwd)/kcomm.app"
