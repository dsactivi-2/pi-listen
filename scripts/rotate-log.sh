#!/bin/bash
# Rotiert eine Logdatei, wenn sie größer als max_bytes ist: datei → .1 → .2 … (älteste fliegt raus).
# Aufruf: scripts/rotate-log.sh <datei> [max_bytes=10485760] [backups=3]
set -euo pipefail
f="${1:?datei fehlt}"; max="${2:-10485760}"; backups="${3:-3}"
[ -f "$f" ] || exit 0
sz=$(wc -c < "$f" | tr -d ' ')
[ "$sz" -gt "$max" ] || exit 0
for i in $(seq $((backups - 1)) -1 1); do
  [ -f "$f.$i" ] && mv -f "$f.$i" "$f.$((i + 1))"
done
mv -f "$f" "$f.1"
