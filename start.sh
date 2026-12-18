#!/bin/bash
cd "$(dirname "$0")"
mkdir -p logs runtime
./scripts/rotate-log.sh logs/daemon.out 10485760 3 2>/dev/null || true
if [ -f listen.pid ] && kill -0 "$(cat listen.pid)" 2>/dev/null; then echo "läuft schon (PID $(cat listen.pid))"; exit 0; fi
nohup .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1 &
echo $! > listen.pid
echo "gestartet (PID $(cat listen.pid))"
