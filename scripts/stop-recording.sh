#!/bin/bash
# Beendet eine laufende Aufnahme, wenn pi-listen sie gestartet hat (~/cua-trajectories/pi-<Zeit>).
# Aufnahmen in anderen Ordnern bleiben an. Optionales Argument: Pfad zum cua-driver.
set -u
APP="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
CUA="${1:-}"
if [ -z "$CUA" ]; then
  if [ -x "$APP" ]; then CUA="$APP"; else CUA="$(command -v cua-driver || true)"; fi
fi
[ -n "$CUA" ] || exit 0
OWN="$HOME/cua-trajectories/pi-"

# Ein "recording start" überlebt das Ende des Listeners: erst abwarten (max. 30 s), dann prüfen.
for _ in $(seq 1 150); do
  pgrep -f "cua-driver recording start $OWN" >/dev/null || break
  sleep 0.2
done
if "$CUA" recording status 2>/dev/null | grep -F "output_dir: $OWN" |
  grep -qE '/pi-[0-9]{8}-[0-9]{6}(-[0-9]+)?$'; then
  "$CUA" recording stop >/dev/null 2>&1 && echo "Aufnahme beendet"
fi
exit 0
