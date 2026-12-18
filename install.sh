#!/bin/bash
# pi-listen auf einem (neuen) Mac einrichten — idempotent.
# Installiert Abhängigkeiten, Python-venvs, Widgets, Pi-Projektprofil, CUA Driver + MCP + JEV,
# legt .env aus der Vorlage an (Secrets trägt der Mensch ein) und prüft die Installation.
set -euo pipefail
cd "$(dirname "$0")"
REPO="$(pwd)"

step() { printf '\n== %s ==\n' "$1"; }
warn() { printf 'HINWEIS: %s\n' "$1"; }
die()  { printf 'FEHLER: %s\n' "$1" >&2; exit 1; }

case "${1:-}" in
  -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
esac

step "System prüfen"
[ "$(uname -s)" = "Darwin" ] || die "Dieses Skript ist nur für macOS."
command -v swiftc >/dev/null || die "Xcode Command Line Tools fehlen: xcode-select --install"
if ! command -v brew >/dev/null; then
  die "Homebrew fehlt: https://brew.sh (oder /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\")"
fi
command -v ffmpeg >/dev/null || { step "ffmpeg installieren"; brew install ffmpeg; }
if ! command -v python3.12 >/dev/null; then
  step "python@3.12 installieren"; brew install python@3.12
fi
PY="$(command -v python3.12 || true)"
[ -n "$PY" ] || PY="$(brew --prefix python@3.12)/bin/python3.12"
[ -x "$PY" ] || die "python3.12 nicht gefunden."

if ! command -v pi >/dev/null; then
  step "pi installieren"
  command -v npm >/dev/null || brew install node
  npm install -g @earendil-works/pi-coding-agent
fi
command -v pi >/dev/null || die "pi nicht im PATH (npm global bin: $(npm prefix -g)/bin)."
command -v gh >/dev/null || warn "GitHub CLI (gh) fehlt – optional: brew install gh && gh auth login"

step "Python-Umgebungen"
[ -x .venv/bin/python ] || "$PY" -m venv .venv
.venv/bin/pip install --quiet --upgrade pip >/dev/null 2>&1 || true
.venv/bin/pip install --quiet -r requirements.txt
[ -x .venv-oww/bin/python ] || "$PY" -m venv .venv-oww
.venv-oww/bin/pip install --quiet --upgrade pip >/dev/null 2>&1 || true
.venv-oww/bin/pip install --quiet -r requirements-oww.txt
mkdir -p "$HOME/.venvs"
[ -x "$HOME/.venvs/cua-driver/bin/python" ] || "$PY" -m venv "$HOME/.venvs/cua-driver"
"$HOME/.venvs/cua-driver/bin/pip" install --quiet --upgrade pip >/dev/null 2>&1 || true
"$HOME/.venvs/cua-driver/bin/pip" install --quiet -r requirements-cua.txt
echo "OK: .venv, .venv-oww, ~/.venvs/cua-driver"

step "Verzeichnisse & .env"
mkdir -p logs runtime workspace "$HOME/.pi/agent" /Users/Shared/pi-voice/workspace
if [ ! -f .env ]; then
  cp .env.example .env
  chmod 600 .env
  echo ".env aus .env.example angelegt (chmod 600). Bitte eintragen: DEEPGRAM_API_KEY, TYPESAFE_API_KEY (Soniox optional)."
else
  echo ".env vorhanden – nicht überschrieben."
fi
if [ ! -f /Users/Shared/pi-voice/AGENTS.md ]; then
  cp voice-AGENTS.md /Users/Shared/pi-voice/AGENTS.md
  echo "Voice-pi-AGENTS.md nach /Users/Shared/pi-voice/AGENTS.md kopiert."
fi

step "Widgets bauen"
./widget/build.sh

step "Pi-Profil & Alias"
./install-agent-alias.sh

step "CUA Driver"
CUA_BIN="$(command -v cua-driver || echo "$HOME/.local/bin/cua-driver")"
if [ ! -x "$CUA_BIN" ] && [ ! -d /Applications/CuaDriver.app ]; then
  curl -fsSL https://cua.ai/driver/install.sh | bash
  CUA_BIN="$(command -v cua-driver || echo "$HOME/.local/bin/cua-driver")"
fi
[ -x "$CUA_BIN" ] || die "cua-driver nicht gefunden."
"$CUA_BIN" --version

step "Pi-Paket pi-cua + MCP-Server"
pi install npm:@edlsh/pi-cua >/dev/null 2>&1 || warn "pi install npm:@edlsh/pi-cua meldete einen Fehler – prüfen mit: pi list"
if ! python3 - <<'PY'
import json, os, sys
p = os.path.expanduser("~/.pi/agent/mcp.json")
try:
    d = json.load(open(p))
except Exception:
    d = {}
sys.exit(0 if "cua-driver" in (d.get("mcpServers") or {}) else 1)
PY
then
  pi mcp add cua-driver --description "Cua Driver: macOS/Desktop-Steuerung (Accessibility, Screenshots, Browser/CDP, Recording)" -- "$CUA_BIN" mcp >/dev/null
  echo "MCP-Server cua-driver in ~/.pi/agent/mcp.json eingetragen."
else
  echo "MCP-Server cua-driver bereits eingetragen."
fi

step "JEV-Patch & cua.json"
./setup-jev.sh

step "CUA-Berechtigungen & Daemon"
PERM="$("$CUA_BIN" permissions status --json 2>/dev/null || true)"
if printf '%s' "$PERM" | grep -q '"accessibility": true' && printf '%s' "$PERM" | grep -q '"screen_recording": true'; then
  ./scripts/cua-daemon.sh
else
  warn "CUA-Berechtigungen fehlen. Einmal '$CUA_BIN permissions grant' ausführen und in der GUI bestätigen, danach: ./scripts/cua-daemon.sh"
fi

step "Tests"
python3 -m unittest discover -s tests -v
"$HOME/.venvs/cua-driver/bin/python" -c "import cua_driver; print('CUA-Python-SDK OK')"

step "Autostart (LaunchAgents)"
./scripts/install-autostart.sh

cat <<EOF

Fertig eingerichtet: $REPO

Nächste Schritte (einmalig, nicht automatisierbar):
1. .env öffnen und Keys eintragen: DEEPGRAM_API_KEY und TYPESAFE_API_KEY (Soniox optional).
2. Bei pi anmelden: 'pi' starten und /login (oder 'pi auth login <provider>').
3. Falls CUA-Berechtigungen noch fehlen: '$CUA_BIN permissions grant' (GUI).
4. Starten: ./start.sh    ·    Alias: pi-listen    ·    Prüfen: python3 scripts/cua-check.py
5. Update später: ./scripts/update.sh    ·    Versionen: ./scripts/versions.sh

Autostart ist eingerichtet: LaunchAgents de.activi.pilisten und de.activi.cuadaemon (Start beim Login).

Nicht im Git (bewusst): .env (Secrets), pi-auth.json, Sessions, Logs, venvs, CUA-App, Chrome-Grant.
EOF
