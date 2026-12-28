#!/bin/bash
cd "$(dirname "$0")"
if [ -f listen.pid ]; then
  PID=$(cat listen.pid)
  KIDS=$(pgrep -P "$PID")
  pkill -TERM -P "$PID" 2>/dev/null
  kill "$PID" 2>/dev/null && echo "gestoppt $PID"
  rm -f listen.pid
fi
pkill -x pi-voice-panel 2>/dev/null || true
pkill -x pi-answer-panel 2>/dev/null || true
pkill -x pi-alert-panel 2>/dev/null || true
pkill -f "wake_oww.py" 2>/dev/null || true
pkill -f "ffmpeg.*avfoundation" 2>/dev/null || true
# Erst wenn der Listener wirklich weg ist, kann er keine neue Aufnahme mehr starten (max. 10 s warten).
for P in ${PID:-} ${KIDS:-}; do
  for _ in $(seq 1 50); do kill -0 "$P" 2>/dev/null || break; sleep 0.2; done
done
./scripts/stop-recording.sh
exit 0
