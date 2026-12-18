#!/bin/bash
cd "$(dirname "$0")"
mkdir -p logs runtime
./scripts/rotate-log.sh logs/daemon.out 10485760 3 2>/dev/null || true
if [ -f listen.pid ] && kill -0 "$(cat listen.pid)" 2>/dev/null; then echo "läuft schon (PID $(cat listen.pid))"; exit 0; fi
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if [ -z "${OP_SERVICE_ACCOUNT_TOKEN:-}" ] && [ -f "$HOME/.config/pi-listen/op-service-account-token" ]; then
  OP_SERVICE_ACCOUNT_TOKEN="$(cat "$HOME/.config/pi-listen/op-service-account-token")"
  export OP_SERVICE_ACCOUNT_TOKEN
fi
if [ -f .env.tpl ] && command -v op >/dev/null 2>&1; then
  nohup op run --env-file=.env.tpl -- .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1 &
else
  echo "HINWEIS: op/.env.tpl fehlt – starte ohne 1Password-Injektion" >> logs/daemon.out
  nohup .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1 &
fi
echo $! > listen.pid
echo "gestartet (PID $(cat listen.pid))"
