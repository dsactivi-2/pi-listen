#!/bin/bash
# Vom LaunchAgent de.activi.cuadaemon gestarteter Wrapper:
# - CUA-Daemon mit Grant für eingeloggtes Chrome-Profil + Computer History (--experimental-history)
# - startet danach automatisch die Trajektorien-Aufnahme mit Video nach ~/cua-trajectories
set -euo pipefail
CUA="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
[ -x "$CUA" ] || CUA="$(command -v cua-driver)"
REC_DIR="$HOME/cua-trajectories"
mkdir -p "$REC_DIR"

"$CUA" serve --grant existing-profile --experimental-history &
DAEMON_PID=$!

# Warten, bis der Daemon antwortet (max. ~15 s)
for _ in $(seq 1 60); do
  if "$CUA" status 2>/dev/null | grep -q "daemon is running"; then break; fi
  if ! kill -0 "$DAEMON_PID" 2>/dev/null; then
    wait "$DAEMON_PID"; exit $?
  fi
  sleep 0.25
done

if ! "$CUA" recording status 2>/dev/null | grep -qi "enabled"; then
  "$CUA" recording start "$REC_DIR" --video >/dev/null 2>&1 || echo "WARNUNG: recording start fehlgeschlagen" >&2
fi

trap 'kill "$DAEMON_PID" 2>/dev/null || true; wait "$DAEMON_PID" 2>/dev/null || true' TERM INT
wait "$DAEMON_PID"
