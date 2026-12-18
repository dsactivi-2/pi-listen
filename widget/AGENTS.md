# AGENTS.md — pi-voice-widget

Anweisungen für Coding-Agenten, die in diesem Projekt arbeiten.

## Was das ist

Ein kleines AppKit-Schwebefenster für den Live-Voice-Modus von pi. Es liest die
laufende pi-Session (JSONL) und zeigt den Gesprächsverlauf live an — als
dauerhaft sichtbares Panel statt eines langsamen macOS-Widgets.

## Aufbau

| Datei | Zweck |
| --- | --- |
| `main.swift` | Gesamte App: Fenster, JSONL-Parser, Renderer, Poll-Loop |
| `build.sh` | Kompiliert `main.swift` zu `pi-voice-panel` (swiftc, keine Xcode-Abhängigkeit) |
| `run.sh` | Startet/ersetzt den laufenden Prozess, Log nach `/tmp/pi-voice-panel.log` |
| `README.md` | Nutzer-Doku |
| `CHANGELOG.md` | Änderungen |

Es gibt bewusst **kein** Xcode-Projekt und kein SwiftPM-Manifest: ein einzelnes
Swift-File mit `swiftc` hält Build und Wartung minimal.

## Bauen und testen

```bash
./build.sh
./run.sh "$PI_SESSION_FILE"
pkill -f pi-voice-panel     # beenden
cat /tmp/pi-voice-panel.log # Diagnose
```

Verifikation nach Änderungen:

1. `./build.sh` läuft ohne Fehler durch.
2. `./run.sh` startet den Prozess (`pgrep -fl pi-voice-panel`).
3. Das Log zeigt `didFinishLaunching` und `visible=true`.
4. Neue Nachrichten in der Session erscheinen im Panel (max. 0,6 s Verzögerung).

## Konventionen

- **Sprache:** Kommentare, Doku und Log-Meldungen auf Deutsch; Bezeichner im Code englisch.
- **Datenschutz:** Das Panel liest nur die Session-Datei lokal. Keine Netzwerkzugriffe.
- **Kein Netzwerk, kein Tracking.** Der Renderer zeigt ausschließlich lokal vorhandene Daten.
- **Fensterverhalten:** `level = .floating` und `collectionBehavior = [.canJoinAllSpaces,
  .fullScreenAuxiliary]` sind Kernfunktion — nicht entfernen.
- **Session-Format ändert sich?** Wenn pi sein JSONL-Schema ändert, nur den
  Block in `App.render(force:)` anpassen, der `role` und `content` ausliest.
- **Denk-/Tool-Nachrichten:** `thinking` wird nicht angezeigt, `toolCall` nur als
  `⚙ Name`, `tool`-Rollen werden übersprungen.
- **Stil:** Kleine, klar benannte Funktionen. Keine externen Abhängigkeiten hinzufügen,
  außer es ist zwingend nötig — dann im README begründen.
- **Sicherheit:** `run.sh` beendet gezielt nur `pi-voice-panel` (`pkill -f`), keine breiten Muster.
