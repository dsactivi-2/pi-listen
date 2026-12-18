#!/bin/bash
# Aktualisiert Repo, pi-Erweiterungen, cua-driver, JEV-Patch, Daemon/LaunchAgents und startet den Stack neu.
set -euo pipefail
cd "$(dirname "$0")/.."
echo "== git pull =="
git pull --ff-only
echo "== pi-Erweiterungen =="
pi update --extensions 2>&1 | tail -3 || echo "HINWEIS: pi update --extensions mit Fehler (bitte prüfen)"
echo "== cua-driver =="
cua-driver update --apply 2>&1 | tail -5 || echo "HINWEIS: cua-driver update mit Fehler (bitte prüfen)"
echo "== install.sh (idempotent, inkl. setup-jev, Daemon, LaunchAgents, Tests) =="
./install.sh
echo "== Versionen =="
./scripts/versions.sh
