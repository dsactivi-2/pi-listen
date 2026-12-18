#!/bin/bash
# Startet das pi-voice Panel.
#   ./run.sh                 -> liest PI_SESSION_FILE bzw. die neueste Session
#   ./run.sh /pfad/datei.jsonl
set -euo pipefail
cd "$(dirname "$0")"

[ -x ./pi-voice-panel ] || ./build.sh

SESSION="${1:-${PI_SESSION_FILE:-}}"

pkill -x pi-voice-panel 2>/dev/null || true
sleep 0.3
nohup ./pi-voice-panel "$SESSION" >> /tmp/pi-voice-panel.log 2>&1 &
echo "pi-voice Panel laeuft (PID $!)"
echo "Session: ${SESSION:-<neueste>}"
echo "Log:     /tmp/pi-voice-panel.log"
