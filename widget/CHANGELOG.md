# Changelog

## 0.2.0 — 2026-12-22 (Fixes nach Review)

- Fix: nach 60 Blöcken blieb das Panel stehen — das Nachrichtenfenster gleitet jetzt korrekt weiter
- Fix: der „keine Session“-Platzhalter verdeckte die erste echte Nachricht
- Fix: die Alarm-Karte ignoriert Einträge vor dem Panel-Start jetzt wirklich (`ts >= startTime`)
- Fix: ein neuer Alarm wurde vom Ausblenden des vorherigen versteckt (Race)

## 0.2.0 — 2026-12-22

**Verlauf-Panel neu gestaltet** (`main.swift`)

- Chat-Look statt Textwand: DU-Blase blau rechts, PI-Blase grün links, Werkzeug-Aufrufe als graue Chips
- Kopfzeile mit Statuspunkt: „aktiv — hört zu“ / „warte auf Weckwort“ (aus `runtime/wake.ts` + `PI_GATE_WINDOW`)
- Markdown wird gerendert (`**fett**`, `` `code` ``, führende `#` entfernt) statt roh angezeigt
- Milchglas-Hintergrund, Fensterposition wird gemerkt
- **Ein-/ausblendbar:** liest `runtime/panels.json` (`{"voice":"shown"|"hidden"}`), gesteuert vom Menüleisten-Schalter
- Schließen blendet nur aus und beendet die App nicht mehr (`isReleasedWhenClosed = false`, kein Terminate nach letztem Fenster)
- Log zusätzlich in `/tmp/pi-voice-panel.log` (bei Start durch `pi_listen.py` ist stderr `/dev/null`)
- Fix: `scrollToEndOfDocument` hing bei einem Auto-Layout-Dokumentview → ersetzt durch direktes Scrollen

**Alert-Karte neu gestaltet** (`alert_panel.swift`)

- Runde Karte mit Warnsymbol, Titel, Text und Hinweis „Klick schließt · Details im Log“
- Weiches Ein- und Ausblenden, Klick schließt sofort
- Alarme, die älter als 60 s vor dem Panel-Start sind, werden ignoriert (kein nachträgliches Test-Banner)
- Log zusätzlich in `/tmp/pi-alert-panel.log`

## 0.1.0 — 2026-12-18

- Erstes schwebendes Panel für den pi-Live-Voice-Modus
- Liest die laufende Session (`PI_SESSION_FILE`, JSONL) und zeigt **DU** / **PI** live
- Immer im Vordergrund, auf allen Spaces sichtbar
- `build.sh` / `run.sh` statt Xcode-Projekt
- Fallback auf die neueste Session, wenn kein Pfad angegeben ist
