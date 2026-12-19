#!/bin/bash
# Sichert Logs, CUA-Aufnahmen (Videos/Trajektorien) und optional Pi-Sessions in einen S3-Bucket.
# Konfiguration in .env (nicht im Git): S3_BUCKET, S3_PREFIX, S3_ENDPOINT_URL, S3_INCLUDE_SESSIONS,
# S3_EXTRA_PATHS. Werte liegen in 1Password (Vault pi-listen / pi-listen-secrets) und kommen per op run.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
TOKEN_FILE="$HOME/.config/pi-listen/op-service-account-token"
OP_TOKEN="${OP_SERVICE_ACCOUNT_TOKEN:-}"
if [ -z "$OP_TOKEN" ] && [ -r "$TOKEN_FILE" ]; then
  OP_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE" | sed 's/[[:space:]]*$//')"
fi
mkdir -p logs
LOG="$REPO/logs/s3-backup.log"
./scripts/rotate-log.sh "$LOG" 5242880 2 2>/dev/null || true
exec >>"$LOG" 2>&1

# Secrets (inkl. S3-Zugang) kommen aus 1Password – außer die Umgebung wurde schon injiziert.
if [ -z "${PI_S3_OP_INNER:-}" ] && [ -f "$REPO/.env.tpl" ] && command -v op >/dev/null 2>&1; then
  if [ -z "$OP_TOKEN" ]; then
    echo "$(date '+%F %T') FEHLER: OP_SERVICE_ACCOUNT_TOKEN fehlt (Token-Datei nicht lesbar) – S3-Backup abgebrochen."
    exit 1
  fi
  export PI_S3_OP_INNER=1
  if env OP_SERVICE_ACCOUNT_TOKEN="$OP_TOKEN" op run --env-file="$REPO/.env.tpl" -- env -u OP_SERVICE_ACCOUNT_TOKEN "$0" "$@"; then
    exit 0
  else
    echo "$(date '+%F %T') FEHLER: op run mit Service-Account-Token fehlgeschlagen."
    exit 1
  fi
fi

val() {
  python3 - "$1" <<'PY'
import sys, pathlib
key = sys.argv[1]
p = pathlib.Path(".env")
if not p.exists():
    sys.exit(0)
for raw in p.read_text(errors="ignore").splitlines():
    line = raw.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    if k.strip() == key:
        v = v.strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        print(v)
        break
PY
}

BUCKET="${S3_BUCKET:-$(val S3_BUCKET)}"
case "$BUCKET" in
  ""|BITTE_EINTRAGEN*|*PLATZHALTER*)
    echo "$(date '+%F %T') S3_Konfiguration unvollständig/Platzhalter (in 1Password Item pi-listen-secrets eintragen) – übersprungen."
    exit 0 ;;
esac
AKEY="${S3_ACCESS_KEY:-$(val S3_ACCESS_KEY)}"
SKEY="${S3_SECRET_KEY:-$(val S3_SECRET_KEY)}"
case "$AKEY" in
  ""|BITTE_EINTRAGEN*|*PLATZHALTER*)
    echo "$(date '+%F %T') S3_ACCESS_KEY fehlt/Platzhalter (in 1Password Item pi-listen-secrets eintragen) – übersprungen."
    exit 0 ;;
esac
case "$SKEY" in
  ""|BITTE_EINTRAGEN*|*PLATZHALTER*)
    echo "$(date '+%F %T') S3_SECRET_KEY fehlt/Platzhalter (in 1Password Item pi-listen-secrets eintragen) – übersprungen."
    exit 0 ;;
esac
SREGION="${S3_REGION:-$(val S3_REGION)}"; SREGION="${SREGION:-eu2}"
# AWS-CLI braucht diese Variablennamen – intern aus den generischen S3_*-Werten gesetzt (Contabo S3-kompatibel).
unset AWS_SESSION_TOKEN AWS_PROFILE
export AWS_ACCESS_KEY_ID="$AKEY" AWS_SECRET_ACCESS_KEY="$SKEY" AWS_DEFAULT_REGION="$SREGION"
command -v aws >/dev/null || { echo "$(date '+%F %T') FEHLER: aws CLI fehlt (brew install awscli)"; exit 1; }
PREFIX="${S3_PREFIX:-$(val S3_PREFIX)}"; PREFIX="${PREFIX:-pi-listen}"
ENDPOINT="${S3_ENDPOINT_URL:-$(val S3_ENDPOINT_URL)}"; ENDPOINT="${ENDPOINT%/}"
HOST="$(hostname -s | tr -cd 'A-Za-z0-9._-')"
BASE="s3://$BUCKET/$PREFIX/$HOST"

upload() {
  local src="$1" sub="$2"
  [ -e "$src" ] || return 0
  local args=(aws s3 sync "$src" "$BASE/$sub/" --only-show-errors)
  [ -n "$ENDPOINT" ] && args+=(--endpoint-url "$ENDPOINT")
  echo "$(date '+%F %T') sync $src -> $BASE/$sub/"
  "${args[@]}"
}

upload "$REPO/logs" "logs"
upload "$HOME/cua-trajectories" "cua-trajectories"
INC_SESS="${S3_INCLUDE_SESSIONS:-$(val S3_INCLUDE_SESSIONS)}"
if [ "${INC_SESS:-1}" != "0" ]; then
  upload "$HOME/.pi/agent/sessions" "pi-sessions"
fi
EXTRAS="${S3_EXTRA_PATHS:-$(val S3_EXTRA_PATHS)}"
if [ -n "$EXTRAS" ]; then
  IFS=':' read -ra _extras <<< "$EXTRAS"
  for p in "${_extras[@]}"; do
    [ -n "$p" ] && upload "${p/#\~/$HOME}" "$(basename "$p")"
  done
fi
echo "$(date '+%F %T') S3-Backup fertig."
