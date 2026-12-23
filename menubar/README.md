# Menüleisten-Schalter (`menubar/`)

Ein/Aus-Schalter für den pi-listen-Listener in der macOS-Menüleiste. Natives AppKit-Tool,
keine Fremd-App (kein SwiftBar/xbar), gebaut mit `swiftc` wie die Panels in `widget/`.

## Bauen

```bash
./menubar/build.sh          # → ~/Applications/pi-listen Switch.app
```

## Bedienung

- **Klick links** — umschalten (an ⇄ aus)
- **Klick rechts** — Menü: Status, Weckwort-Alter, Ein-/Ausschalten, **Neu starten**,
  **Transkription dauerhaft**, **Sprechen**, **Computer Use**, **Verlauf-Fenster**
  (Häkchen = an/sichtbar), Log öffnen, Repo im Finder, Schalter beenden
- **Symbol** — grünes `mic.fill` = an, graues `mic.slash` = aus, `hourglass` = schaltet gerade um

## Was der Schalter tut

Kopfprozess ist der LaunchAgent `de.activi.pilisten`; der Schalter fasst nur ihn an:

| Aktion | Befehle |
|---|---|
| **an** | `launchctl bootstrap gui/$UID ~/Library/LaunchAgents/de.activi.pilisten.plist` (falls nicht geladen), dann `launchctl kickstart gui/$UID/de.activi.pilisten` |
| **aus** | `launchctl bootout gui/$UID/de.activi.pilisten` (stoppt **und** entlädt → kein Auto-Neustart), dann `./stop.sh` für Reste (ffmpeg, `wake_oww.py`, Panels) |
| **Verlauf-Fenster** | schreibt `runtime/panels.json` (`{"voice":"shown"|"hidden"}`); das Verlauf-Panel liest sie im Sekundentakt und blendet sich aus/ein, ohne sich zu beenden |
| **Neu starten** | `aus` + `an` — behebt den Fall „Wecker lebt, hört aber nichts“ |
| **Transkription dauerhaft** | `PI_STT_ACTIVE` in `.env` (`always` ↔ `wake`), danach Listener-Neustart. Dateirechte bleiben `600` |
| **Sprechen** | schreibt `runtime/toggles.json` (`{"tts":true}`); der Listener liest es bei jeder Antwort und liest sie über macOS `say` vor. Wirkt sofort, kein Neustart |
| **Computer Use** | CUA-Daemon an/aus: `launchctl bootstrap/kickstart` bzw. `bootout` + `cua-driver stop` auf `de.activi.cuadaemon` |

Zustand wird aus `listen.pid` gelesen (`kill -0`) — die PID schreibt `scripts/launchd-pilisten.sh`
bzw. `start.sh`. Der Schalter pollt sie alle 1,5 s und färbt das Symbol entsprechend.

## CLI (gleiche Codepfade wie die GUI)

```bash
SW="$HOME/Applications/pi-listen Switch.app/Contents/MacOS/pi-listen-switch"
"$SW" --status                          # "an"/"aus", Exit 0 nur wenn wirklich an
"$SW" --on | --off | --toggle | --restart
"$SW" --tts on|off                       # Sprechen (sofort)
"$SW" --stt wake|always                  # Transkription (Neustart)
"$SW" --cua on|off                       # Computer Use
```

ENV `PI_LISTEN_REPO` überschreibt den Repo-Pfad (Default `~/pi-listen`) — nötig, wenn die App
auf einem anderen Mac aus einem anderen Checkout läuft.

Diagnose des Menüleisten-Items:

```bash
"$HOME/Applications/pi-listen Switch.app/Contents/MacOS/pi-listen-switch" --selftest
# isVisible/length/Frame + ob die SF-Symbole mic.fill / mic.slash auflösen
```

## Fehlersuche

| Symptom | Ursache / Abhilfe |
|---|---|
| Symbol erscheint **gar nicht**, Schalter läuft aber | macOS parkt neue Menüleisten-Items, wenn die Leiste voll ist (Diagnose: `--selftest` meldet `isVisible=true`, das Symbol wird trotzdem nicht gezeichnet). Abhilfe: in **Systemeinstellungen → Kontrollzentrum → Menüleiste** den Eintrag aktivieren/verschieben, oder Platz schaffen (Item mit **Cmd-Ziehen** aus der Menüleiste ziehen) |
| Symbol bleibt grau, Klick tut nichts | LaunchAgent fehlt → `./scripts/install-autostart.sh`; Tooltip zeigt die Fehlermeldung |
| „gestartet, aber listen.pid fehlt noch" | Start dauerte > 12 s → `logs/launchd-pilisten.err` prüfen |
| „gestoppt, aber PID … lebt noch" | `stop.sh` kam nicht durch → Tooltip/Menü zeigt die Ausgabe |
| Schalter startet nach dem Login nicht | Autostart ist bewusst **nicht** eingerichtet (siehe unten) |
| App startet gar nicht | Bundle neu bauen: `./menubar/build.sh` |

## Autostart

Standardmäßig **nicht** eingerichtet: der Schalter startet nur, wenn er gestartet wird (Finder,
`open "…/pi-listen Switch.app"` oder von Hand). Für Autostart entweder als Login-Objekt
(Systemeinstellungen → Allgemein → Anmeldeobjekte) oder als LaunchAgent `de.activi.pilistenswitch`
mit `RunAtLoad` + `KeepAlive` hinzufügen.
