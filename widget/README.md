# pi-voice-widget

Schwebende Panels für den Live-Voice-Modus von pi. Das Verlauf-Panel liest die
laufende pi-Session (`PI_SESSION_FILE`, JSONL) und zeigt das Gespräch als Chat:
**DU** (blau, rechts) und **PI** (grün, links), Werkzeug-Aufrufe als kleine Chips.

Das Fenster liegt immer im Vordergrund, ist auf allen Spaces sichtbar und
verschwindet nicht hinter anderen Fenstern. Damit ist es ein dauerhaft
verfügbares "Widget" für den Voice-Betrieb — und über den Menüleisten-Schalter
schnell aus- und wieder einblendbar.

## Warum kein echtes macOS-Widget?

Ein Desktop-/Notification-Center-Widget (WidgetKit) aktualisiert nur nach
Zeitplan – realistisch alle paar Minuten. Für Live-Diktat ist das zu langsam.
Ein schwebendes Fenster aktualisiert im Sekundentakt.

## Die drei Panels

| Panel | Zeigt | Verhalten |
| --- | --- | --- |
| `pi-voice-panel` | Gesprächsverlauf (Chat-Blasen) | dauerhaft, ein-/ausblendbar |
| `pi-answer-panel` | nur die letzte Antwort | verschwindet nach `PI_ANSWER_HIDE_S` |
| `pi-alert-panel` | Backend-Fehler (`runtime/alert.json`) | Karte oben mittig, verschwindet nach `PI_ALERT_HIDE_S` |

## Bauen & Starten

```bash
./build.sh          # kompiliert alle 3 Panels (pi-voice-panel, pi-answer-panel, pi-alert-panel)
./run.sh            # startet das Verlauf-Panel für PI_SESSION_FILE
./run.sh /pfad/zur/session.jsonl
```

Logs: `/tmp/pi-voice-panel.log`, `/tmp/pi-alert-panel.log`
(bei Start durch `pi_listen.py` ist stderr `/dev/null`, darum schreiben die Panels zusätzlich in diese Dateien)

## Bedienung

- **Ein-/Ausblenden:** Menüleisten-Schalter (`menubar/`) → Eintrag **Verlauf-Fenster**.
  Der Schalter schreibt `runtime/panels.json` (`{"voice":"shown"|"hidden"}`), das Panel liest sie
  im Sekundentakt. Der Prozess läuft beim Ausblenden weiter.
- **Schließen** (⌘W / rotes Kreuz): blendet aus, **beendet die App nicht** — sie kann über den
  Menüleisten-Schalter wieder eingeblendet werden.
- **Verschieben:** am Fensterhintergrund ziehen; die Position wird gemerkt.
- **Kopfzeile:** grüner Punkt = hört gerade zu (letztes Weckwort jünger als `PI_GATE_WINDOW`,
  Standard 120 s), grauer Punkt = wartet auf Weckwort.
- **Alarm-Karte:** Klick irgendwo schließt sie sofort.

## Dateien

| Datei | Zweck |
| --- | --- |
| `main.swift` | Verlauf-Panel: liest die Session-JSONL, rendert Chat-Blasen, steuert die Sichtbarkeit |
| `alert_panel.swift` | Fehlerkarte: liest `runtime/alert.json` |
| `answer_panel.swift` | Antwort-Panel (letzte Antwort) |
| `build.sh` | Build aller Panels (swiftc) |
| `run.sh` | Start/Neustart des Verlauf-Panels |
