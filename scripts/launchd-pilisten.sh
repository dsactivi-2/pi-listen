#!/bin/bash
# Vom LaunchAgent de.activi.pilisten gestarteter Wrapper: Listener im Vordergrund, listen.pid = PID,
# daemon.out wird vor dem Start rotiert (max 10 MB, 3 Backups).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
TOKEN_FILE="$HOME/.config/pi-listen/op-service-account-token"
OP_TOKEN="${OP_SERVICE_ACCOUNT_TOKEN:-}"
if [ -z "$OP_TOKEN" ] && [ -r "$TOKEN_FILE" ]; then
  OP_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE" | sed 's/[[:space:]]*$//')"
fi
mkdir -p logs runtime workspace
./scripts/rotate-log.sh logs/daemon.out 10485760 3 || true
echo $$ > listen.pid
if [ -n "$OP_TOKEN" ] && [ -f "$REPO/.env.tpl" ] && command -v op >/dev/null 2>&1; then
  exec env OP_SERVICE_ACCOUNT_TOKEN="$OP_TOKEN" op run --env-file="$REPO/.env.tpl" -- env -u OP_SERVICE_ACCOUNT_TOKEN .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1
fi
echo "$(date '+%F %T') HINWEIS: Service-Account-Token/.env.tpl/op fehlt – starte ohne 1Password-Injektion" >> logs/daemon.out
exec .venv/bin/python pi_listen.py >> logs/daemon.out 2>&1
