#!/bin/bash
# Sichert Logs, CUA-Aufnahmen (Videos/Trajektorien) und optional Pi-Sessions in einen S3-Bucket.
# Konfiguration in .env (nicht im Git): S3_BUCKET, S3_PREFIX, S3_ENDPOINT_URL, S3_INCLUDE_SESSIONS,
# S3_EXTRA_PATHS und optional AWS_ACCESS_KEY_ID/AWS_SECRET_ACCESS_KEY/AWS_DEFAULT_REGION/AWS_PROFILE.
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

for k in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_DEFAULT_REGION AWS_REGION AWS_PROFILE; do
  if [ -z "${!k:-}" ]; then
    v="$(val "$k")"
    if [ -n "$v" ]; then export "$k=$v"; fi
  fi
done

BUCKET="${S3_BUCKET:-$(val S3_BUCKET)}"
case "$BUCKET" in
  ""|BITTE_EINTRAGEN*|*PLATZHALTER*)
    echo "$(date '+%F %T') S3_Konfiguration unvollständig/Platzhalter (in 1Password Item pi-listen-secrets eintragen) – übersprungen."
    exit 0 ;;
esac
AKEY="${AWS_ACCESS_KEY_ID:-$(val AWS_ACCESS_KEY_ID)}"
case "$AKEY" in
  ""|BITTE_EINTRAGEN*|*PLATZHALTER*)
    echo "$(date '+%F %T') AWS_ACCESS_KEY_ID fehlt/Platzhalter (in 1Password Item pi-listen-secrets eintragen) – übersprungen."
    exit 0 ;;
esac
command -v aws >/dev/null || { echo "$(date '+%F %T') FEHLER: aws CLI fehlt (brew install awscli)"; exit 1; }
PREFIX="${S3_PREFIX:-$(val S3_PREFIX)}"; PREFIX="${PREFIX:-pi-listen}"
ENDPOINT="${S3_ENDPOINT_URL:-$(val S3_ENDPOINT_URL)}"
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
