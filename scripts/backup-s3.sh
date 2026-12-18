#!/bin/bash
# Sichert Logs, CUA-Aufnahmen (Videos/Trajektorien) und optional Pi-Sessions in einen S3-Bucket.
# Konfiguration in .env (nicht im Git): S3_BUCKET, S3_PREFIX, S3_ENDPOINT_URL, S3_INCLUDE_SESSIONS,
# S3_EXTRA_PATHS und optional AWS_ACCESS_KEY_ID/AWS_SECRET_ACCESS_KEY/AWS_DEFAULT_REGION/AWS_PROFILE.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(pwd)"
mkdir -p logs
LOG="$REPO/logs/s3-backup.log"
./scripts/rotate-log.sh "$LOG" 5242880 2 2>/dev/null || true
exec >>"$LOG" 2>&1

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
if [ -z "$BUCKET" ]; then
  echo "$(date '+%F %T') S3_BUCKET nicht gesetzt – S3-Backup übersprungen."
  exit 0
fi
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
