#!/bin/bash
cd "$(dirname "$0")"
WAIT=""
if [ -f listen.pid ]; then
  PID=$(cat listen.pid)
  # Nur beenden, wenn die PID wirklich noch dem Listener gehört (listen.pid kann veraltet sein).
  if ps -o command= -p "$PID" 2>/dev/null | grep -qE 'pi_listen\.py|launchd-pilisten'; then
    WAIT="$PID"
    for K in $(pgrep -P "$PID"); do
      # Einen laufenden "recording start" nicht abbrechen: Der Daemon könnte trotzdem aufnehmen.
      # stop-recording.sh wartet darauf und beendet die Aufnahme danach.
      ps -o command= -p "$K" 2>/dev/null | grep -q "cua-driver recording" || WAIT="$WAIT $K"
    done
    # shellcheck disable=SC2086
    kill $WAIT 2>/dev/null
    echo "gestoppt $PID"
  fi
  rm -f listen.pid
fi
pkill -x pi-voice-panel 2>/dev/null || true
pkill -x pi-answer-panel 2>/dev/null || true
pkill -x pi-alert-panel 2>/dev/null || true
pkill -f "wake_oww.py" 2>/dev/null || true
pkill -f "ffmpeg.*avfoundation" 2>/dev/null || true
# Erst wenn der Listener weg ist, kann er keine neue Aufnahme mehr starten: max. 10 s, dann hart beenden.
for P in $WAIT; do
  for _ in $(seq 1 50); do kill -0 "$P" 2>/dev/null || break; sleep 0.2; done
  kill -9 "$P" 2>/dev/null
done
./scripts/stop-recording.sh
exit 0
