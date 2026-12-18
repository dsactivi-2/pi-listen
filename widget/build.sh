#!/bin/bash
# Baut das pi-voice Panel.
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O main.swift -o pi-voice-panel
echo "gebaut: $(pwd)/pi-voice-panel"
