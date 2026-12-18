#!/bin/bash
# Vom LaunchAgent de.activi.cuadaemon gestarteter Wrapper: CUA-Daemon mit Grant für eingeloggtes Chrome-Profil.
set -euo pipefail
CUA="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
[ -x "$CUA" ] || CUA="$(command -v cua-driver)"
exec "$CUA" serve --grant existing-profile --experimental-history
