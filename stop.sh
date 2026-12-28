#!/bin/bash
cd "$(dirname "$0")"
if [ -f listen.pid ]; then
  PID=$(cat listen.pid)
  pkill -TERM -P "$PID" 2>/dev/null
  kill "$PID" 2>/dev/null && echo "gestoppt $PID"
  rm -f listen.pid
fi
pkill -x pi-voice-panel 2>/dev/null || true
pkill -x pi-answer-panel 2>/dev/null || true
pkill -x pi-alert-panel 2>/dev/null || true
pkill -f "wake_oww.py" 2>/dev/null || true
pkill -f "ffmpeg.*avfoundation" 2>/dev/null || true
# Aufnahme beenden, falls pi-listen sie gestartet hat (Ordner pi-…); fremde Aufnahmen bleiben an.
CUA="/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
if [ -x "$CUA" ] && "$CUA" recording status 2>/dev/null | grep -q "/cua-trajectories/pi-"; then
  "$CUA" recording stop >/dev/null 2>&1 && echo "Aufnahme beendet"
fi
exit 0
