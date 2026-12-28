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

# status/stop bis zu dreimal versuchen; ohne Daemon gibt es nichts zu wiederholen.
retry() {
  local out="" i
  for i in 1 2 3; do
    if out="$("$CUA" recording "$1" 2>&1)"; then printf '%s\n' "$out"; return 0; fi
    case "$out" in *"daemon is not running"*) return 0 ;; esac
    [ "$i" -lt 3 ] && sleep 1
  done
  echo "WARNUNG: cua-driver recording $1 fehlgeschlagen: $out" >&2
  return 1
}

if retry status | grep -F "output_dir: $OWN" | grep -qE '/pi-[0-9]{8}-[0-9]{6}(-[0-9]+)?$'; then
  retry stop >/dev/null && echo "Aufnahme beendet"
fi
exit 0
