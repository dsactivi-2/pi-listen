#!/bin/bash
# Installiert/aktualisiert die LaunchAgents (Autostart beim Login):
#   de.activi.pilisten       → Listener (startet Wecker, Voice-pi, Widgets)
#   de.activi.cuadaemon      → CUA-Driver-Daemon mit --grant existing-profile
#   de.activi.pilistenswitch → Menüleisten-Schalter (bleibt an, KeepAlive)
# Lädt sie neu (bestehender Listener/Daemon/Schalter wird dafür beendet und neu gestartet).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
AGENTS="$HOME/Library/LaunchAgents"
UID_NUM="$(id -u)"
mkdir -p "$AGENTS" "$REPO/logs" "$REPO/runtime"

write_plist() { # label script logfile [keepalive]
  local label="$1" script="$2" log="$3" keep="${4:-false}" plist="$AGENTS/$1.plist"
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>-lc</string><string>exec "$script"</string></array>
  <key>WorkingDirectory</key><string>$REPO</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><$keep/>
  <key>StandardOutPath</key><string>$log.out</string>
  <key>StandardErrorPath</key><string>$log.err</string>
</dict>
</plist>
PLIST
  echo "geschrieben: $plist"
}

write_plist de.activi.pilisten "$REPO/scripts/launchd-pilisten.sh" "$REPO/logs/launchd-pilisten"
write_plist de.activi.cuadaemon "$REPO/scripts/launchd-cuadaemon.sh" "$REPO/logs/launchd-cuadaemon"
write_plist de.activi.pilistenswitch "$REPO/scripts/launchd-pilistenswitch.sh" "$REPO/logs/launchd-pilistenswitch" true

# Tägliches S3-Backup (Logs, CUA-Aufnahmen, optional Sessions) — no-op wenn S3_BUCKET leer.
cat > "$AGENTS/de.activi.s3backup.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>de.activi.s3backup</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>-lc</string><string>exec "$REPO/scripts/backup-s3.sh"</string></array>
  <key>WorkingDirectory</key><string>$REPO</string>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>3</integer><key>Minute</key><integer>30</integer></dict>
  <key>RunAtLoad</key><false/>
  <key>KeepAlive</key><false/>
  <key>StandardOutPath</key><string>$REPO/logs/launchd-s3backup.out</string>
  <key>StandardErrorPath</key><string>$REPO/logs/launchd-s3backup.err</string>
</dict>
</plist>
PLIST
echo "geschrieben: $AGENTS/de.activi.s3backup.plist"

# Bestehende Instanzen sauber beenden, damit keine Doppel-Listener entstehen.
launchctl bootout "gui/$UID_NUM/de.activi.pilisten" 2>/dev/null || true
launchctl bootout "gui/$UID_NUM/de.activi.cuadaemon" 2>/dev/null || true
launchctl bootout "gui/$UID_NUM/de.activi.pilistenswitch" 2>/dev/null || true
launchctl bootout "gui/$UID_NUM/de.activi.s3backup" 2>/dev/null || true
if [ -f "$REPO/listen.pid" ] && kill -0 "$(cat "$REPO/listen.pid")" 2>/dev/null; then
  (cd "$REPO" && ./stop.sh) >/dev/null 2>&1 || true
  sleep 1
fi
if cua-driver status 2>/dev/null | grep -q "daemon is running"; then
  cua-driver stop >/dev/null 2>&1 || true
  sleep 1
fi

launchctl bootstrap "gui/$UID_NUM" "$AGENTS/de.activi.pilisten.plist"
launchctl bootstrap "gui/$UID_NUM" "$AGENTS/de.activi.cuadaemon.plist"
launchctl bootstrap "gui/$UID_NUM" "$AGENTS/de.activi.pilistenswitch.plist"
launchctl bootstrap "gui/$UID_NUM" "$AGENTS/de.activi.s3backup.plist"
sleep 3

echo "--- Status ---"
launchctl print "gui/$UID_NUM/de.activi.pilisten" 2>/dev/null | grep -E "state = |pid = " | head -3 || true
launchctl print "gui/$UID_NUM/de.activi.cuadaemon" 2>/dev/null | grep -E "state = |pid = " | head -3 || true
launchctl print "gui/$UID_NUM/de.activi.pilistenswitch" 2>/dev/null | grep -E "state = |pid = " | head -3 || true
cua-driver status 2>&1 | head -5 || true
if [ -f "$REPO/listen.pid" ] && kill -0 "$(cat "$REPO/listen.pid")" 2>/dev/null; then
  echo "Listener läuft (PID $(cat "$REPO/listen.pid"))"
else
  echo "WARNUNG: Listener noch nicht gestartet – Log: $REPO/logs/launchd-pilisten.err"
fi
