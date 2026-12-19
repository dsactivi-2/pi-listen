#!/bin/bash
# Vom LaunchAgent de.activi.cuadaemon gestarteter Wrapper:
# - CUA-Daemon mit Grant für eingeloggtes Chrome-Profil + Computer History (--experimental-history)
# - startet danach automatisch die Trajektorien-Aufnahme mit Video nach ~/cua-trajectories
set -euo pipefail
CUA="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
[ -x "$CUA" ] || CUA="$(command -v cua-driver)"
REC_DIR="$HOME/cua-trajectories"
mkdir -p "$REC_DIR"

DAEMON_PID=""
cleanup() {
  if [ -n "$DAEMON_PID" ] && kill -0 "$DAEMON_PID" 2>/dev/null; then
    kill "$DAEMON_PID" 2>/dev/null || true
    wait "$DAEMON_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT
trap 'exit 0' TERM INT

"$CUA" serve --grant existing-profile --experimental-history &
DAEMON_PID=$!

# Warten, bis der Daemon antwortet (max. ~15 s)
READY=0
for _ in $(seq 1 60); do
  if "$CUA" status 2>/dev/null | grep -q "daemon is running"; then READY=1; break; fi
  if ! kill -0 "$DAEMON_PID" 2>/dev/null; then
    wait "$DAEMON_PID" || true
    exit 1
  fi
  sleep 0.25
done
if [ "$READY" -ne 1 ]; then
  echo "FEHLER: CUA-Daemon wurde nicht rechtzeitig bereit" >&2
  exit 1
fi

if ! "$CUA" recording status 2>/dev/null | grep -qi "enabled"; then
  "$CUA" recording start "$REC_DIR" --video >/dev/null 2>&1 || echo "WARNUNG: recording start fehlgeschlagen" >&2
fi

wait "$DAEMON_PID"
