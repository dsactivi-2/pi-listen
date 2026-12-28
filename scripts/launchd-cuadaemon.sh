#!/bin/bash
# Vom LaunchAgent de.activi.cuadaemon gestarteter Wrapper:
# CUA-Daemon mit Grant für das eingeloggte Chrome-Profil.
# Startet bewusst KEINE Aufnahme: die schaltet pi_listen.py nur bei Desktop-Aufträgen ein.
set -euo pipefail
CUA="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
[ -x "$CUA" ] || CUA="$(command -v cua-driver)"
exec "$CUA" serve --grant existing-profile
