#!/bin/bash
# Vom LaunchAgent de.activi.pilistenswitch gestarteter Wrapper: Menüleisten-Schalter.
# Baut das Bundle, falls es fehlt (z. B. nach einem frischen Klon), und läuft dann im Vordergrund.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$PWD/menubar/pi-listen-switch.app"
[ -x "$APP/Contents/MacOS/pi-listen-switch" ] || ./menubar/build.sh

exec "$APP/Contents/MacOS/pi-listen-switch"
