#!/bin/bash
# Baut den Menüleisten-Schalter und legt ein App-Bundle in ~/Applications ab.
#
#   ./menubar/build.sh      → ~/Applications/pi-listen Switch.app
#
# Das Bundle ist ein LSUIElement (Agent) — kein Dock-Symbol, nur Menüleiste.
set -euo pipefail
cd "$(dirname "$0")"

BIN="pi-listen-switch"
APP_NAME="pi-listen Switch"
DEST="$HOME/Applications/$APP_NAME.app"
CONTENTS="$DEST/Contents"

rm -rf "$DEST"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

swiftc -O main.swift -o "$CONTENTS/MacOS/$BIN"

# Symbol (JobStep-Pet) als Bundle-Ressource
if [ -f icon.png ]; then
  cp icon.png "$CONTENTS/Resources/icon.png"
else
  echo "WARNUNG: icon.png fehlt – die App nutzt das Ersatz-Symbol (mic.fill)" >&2
fi

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>pi-listen Switch</string>
  <key>CFBundleDisplayName</key><string>pi-listen</string>
  <key>CFBundleExecutable</key><string>pi-listen-switch</string>
  <key>CFBundleIdentifier</key><string>de.activi.pilisten-switch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc-Signatur: lokal gebaut, nichts wird notarisiert.
codesign --force --sign - "$DEST" >/dev/null 2>&1 || true

echo "gebaut: $DEST"
set +e
"$CONTENTS/MacOS/$BIN" --status >/dev/null 2>&1
case $? in
  0) echo "Status: an" ;;
  1) echo "Status: aus" ;;
  *) echo "WARNUNG: Status nicht ermittelbar (Exit $?) — Binary/Start prüfen" ;;
esac
