#!/bin/bash
# Startet den CUA-Driver-Daemon neu MIT Grant für das eingeloggte Chrome/Edge/Brave-Profil.
# Nötig nach Neustart/daemon stop (ohne Grant verweigert browser_prepare existing_profile).
set -euo pipefail
cua-driver stop >/dev/null 2>&1 || true
sleep 1
open -n -g -a CuaDriver --args serve --grant existing-profile
sleep 2
cua-driver status 2>&1 | head -8
