#!/bin/bash
# Vom LaunchAgent de.activi.pilisten gestarteter Wrapper: Listener im Vordergrund, listen.pid = PID,
# daemon.out wird vor dem Start rotiert (max 10 MB, 3 Backups).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
if [ -z "${OP_SERVICE_ACCOUNT_TOKEN:-}" ] && [ -f "$HOME/.config/pi-listen/op-service-account-token" ]; then
  OP_SERVICE_ACCOUNT_TOKEN="$(cat "$HOME/.config/pi-listen/op-service-account-token")"
  export OP_SERVICE_ACCOUNT_TOKEN
fi
mkdir -p logs runtime workspace
./scripts/rotate-log.sh logs/daemon.out 10485760 3 || true
echo $$ > listen.pid
if [ -f "$REPO/.env.tpl" ] && command -v op >/dev/null 2>&1; then
  exec op run --env-file="$REPO/.env.tpl" -- .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1
fi
echo "$(date '+%F %T') HINWEIS: op oder .env.tpl fehlt – starte ohne 1Password-Injektion" >> logs/daemon.out
exec .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1
