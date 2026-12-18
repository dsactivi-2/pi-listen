#!/bin/bash
cd "$(dirname "$0")"
mkdir -p logs runtime
./scripts/rotate-log.sh logs/daemon.out 10485760 3 2>/dev/null || true
if [ -f listen.pid ] && kill -0 "$(cat listen.pid)" 2>/dev/null; then echo "läuft schon (PID $(cat listen.pid))"; exit 0; fi
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
TOKEN_FILE="$HOME/.config/pi-listen/op-service-account-token"
OP_TOKEN="${OP_SERVICE_ACCOUNT_TOKEN:-}"
if [ -z "$OP_TOKEN" ] && [ -r "$TOKEN_FILE" ]; then
  OP_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE" | sed 's/[[:space:]]*$//')"
fi
if [ -n "$OP_TOKEN" ] && [ -f .env.tpl ] && command -v op >/dev/null 2>&1; then
  nohup env OP_SERVICE_ACCOUNT_TOKEN="$OP_TOKEN" op run --env-file=.env.tpl -- env -u OP_SERVICE_ACCOUNT_TOKEN .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1 &
else
  echo "HINWEIS: Service-Account-Token/.env.tpl/op fehlt – starte ohne 1Password-Injektion" >> logs/daemon.out
  nohup .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1 &
fi
echo $! > listen.pid
echo "gestartet (PID $(cat listen.pid))"
