#!/bin/bash
# Zeigt die aktuell installierten Versionen der Komponenten (für docs/VERSIONEN.md / Fehlersuche).
set -euo pipefail
cd "$(dirname "$0")/.."
v() { "$@" 2>/dev/null | head -1 || echo "?"; }
echo "Stand: $(date '+%Y-%m-%d %H:%M')"
echo "pi:            $(v pi --version)"
echo "pi-cua:        $(python3 -c 'import json,os; print(json.load(open(os.path.expanduser("~/.pi/agent/npm/node_modules/@edlsh/pi-cua/package.json")))["version"])' 2>/dev/null || echo '?')"
echo "cua-core:      $(python3 -c 'import json,os; print(json.load(open(os.path.expanduser("~/.pi/agent/npm/node_modules/@edlsh/cua-core/package.json")))["version"])' 2>/dev/null || echo '?')"
echo "cua-driver:    $(v cua-driver --version)"
echo "cua-sdk:       $("$HOME/.venvs/cua-driver/bin/python" -c 'import importlib.metadata as m; print(m.version("cua-driver"))' 2>/dev/null || echo '?')"
echo "python .venv:  $(v .venv/bin/python --version)"
echo "python oww:    $(v .venv-oww/bin/python --version)"
echo "openwakeword:  $(.venv-oww/bin/pip show openwakeword 2>/dev/null | awk '/^Version:/{print $2}')"
echo "onnxruntime:   $(.venv-oww/bin/pip show onnxruntime 2>/dev/null | awk '/^Version:/{print $2}')"
echo "node:          $(v node --version)"
echo "ffmpeg:        $(ffmpeg -version 2>/dev/null | head -1 | awk '{print $3}')"
echo "macOS:         $(sw_vers -productVersion 2>/dev/null || echo '?')"
