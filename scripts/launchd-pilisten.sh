#!/bin/bash
# Vom LaunchAgent de.activi.pilisten gestarteter Wrapper: Listener im Vordergrund, listen.pid = PID,
# daemon.out wird vor dem Start rotiert (max 10 MB, 3 Backups).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p logs runtime workspace
./scripts/rotate-log.sh logs/daemon.out 10485760 3 || true
echo $$ > listen.pid
exec .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1
