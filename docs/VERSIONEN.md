# Versionen (Stand: 2026-12-18)

Live anzeigen: `./scripts/versions.sh` · Prüfen: `python3 scripts/cua-check.py`

| Komponente | Version | Wo / Hinweis |
|---|---|---|
| pi | 1.10.0 | `~/.npm-global/bin/pi` (`pi --version`) |
| pi-cua | 0.4.1 | npm `@edlsh/pi-cua` (aktuell auf npm), Pi-Paket + Projektprofil `.pi/settings.json` |
| cua-core | 0.2.3 | npm `@edlsh/cua-core` (SDK in pi-cua; JEV-Patch von `setup-jev.sh`) |
| cua-driver (App/CLI/Daemon) | 0.76.8 | `/Applications/CuaDriver.app` + `~/.local/bin/cua-driver`, Kanal `stable` |
| CUA Python-SDK | 0.73.7 | `~/.venvs/cua-driver` (gepinnt in `requirements-cua.txt`; PyPI aktuell) |
| openWakeWord | 0.6.0 | `.venv-oww` |
| onnxruntime | 1.32.0 | `.venv-oww` |
| Python (.venv) | 3.15.3 | `requirements.txt` |
| Python (.venv-oww, CUA-SDK) | 3.12.16 | `requirements-oww.txt`, `requirements-cua.txt` |
| Node / npm | 22.24.0 / 10.9.9 | für pi |
| ffmpeg | 9.1 | Homebrew |
| macOS | 27.2.1 | Apple Silicon |
| cua-perception Extension | 0.2.1 | healthy (optional, `parse_visual_regions`) |

**Hinweis:** `cua-driver` App (0.76.8) und Python-SDK (0.73.7) haben unterschiedliche Versionsnummern;
der SDK ist die aktuellste Version auf PyPI und funktioniert mit dem 0.76.8-Daemon (getestet mit
`CuaDriver.create().get_screen_size()`).

## Auffrischen / Update
```bash
cd ~/pi-listen && ./scripts/update.sh
```
Das macht: `git pull --ff-only` → `pi update --extensions` → `cua-driver update --apply` →
`./install.sh` (venvs, Widgets, `setup-jev.sh`, Daemon mit Grant, LaunchAgents, Tests).

Einzeln:
- `pi update --extensions` → danach **`./setup-jev.sh`** (JEV-Patch in `cua-core` wird überschrieben) und
  `./scripts/cua-daemon.sh` bzw. `./scripts/install-autostart.sh`.
- `cua-driver update --apply` → danach `./scripts/cua-daemon.sh` (Daemon mit neuem Binary starten).
- `git pull && ./install.sh` nach jedem Repo-Update.
- Qt/App-Updates werden nicht automatisch installiert; `./scripts/update.sh` wöchentlich oder nach Bedarf.
