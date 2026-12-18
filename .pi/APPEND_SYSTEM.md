# Projektprofil pi-listen (Pi)

Du arbeitest im Repo `~/pi-listen` (GitHub `dsactivi-2/pi-listen`) — dieses Profil gilt nur hier:
- Projekt-Skill: `.pi/skills/pi-listen/SKILL.md` (Betrieb, Tests, Fehlerfallen) bei Aufgaben zu pi-listen nutzen.
- Verbindliche Regeln & Befehle: `AGENTS.md` · Doku: `docs/DOKUMENTATION.md` · Stand/Übergabe: `docs/HANDOFF.md`.
- `main` ist geschützt: nur Branch + PR + CI grün (`tests`) + Squash-Merge; niemals Secrets aus `.env` ausgeben/committen.
- CUA/Desktop-Tools (`desktop_observe`, `desktop_act`, `desktop_driver`) kommen aus `npm:@edlsh/pi-cua` in `.pi/settings.json`; JEV-Patch via `setup-jev.sh` (nach `pi update` erneut).
- Projektgebundene Skills/Erweiterungen/MCPs liegen unter `.pi/` und werden mit dem Repo committet:
  `pi install -l <source>` → `.pi/settings.json`, `pi mcp add -l ...` → `.pi/mcp.json`, eigene Skills → `.pi/skills/`.
