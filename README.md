# pi-listen — Live: du redest, Soniox schreibt, pi handelt

Start:  ./start.sh      Stop: ./stop.sh      Log: logs/listen.log

Ablauf: Mikro (ffmpeg avfoundation :0, 16 kHz mono) → Soniox Realtime `stt-rt-v6`
(de, Endpoint Detection → `<end>`-Token) → finaler Satz als Prompt an
`pi --mode rpc` (cwd /Users/Shared/pi-voice, AGENTS.md dort) → pi nutzt seine
Tools (cua-desktop, bash, …). Kein Hermes, kein TTS.

## Widget (Live-Panel)

`widget/` = `pi-voice-widget` (AppKit-Schwebepanel, immer vorn) zeigt DU/PI live aus der
RPC-pi-Session. Der Listener startet es automatisch mit der richtigen `sessionFile`.

Steuerung über `~/pi-listen/.env`:

```
PI_VOICE_WIDGET=true     # Panel beim Start anzeigen (default)
PI_VOICE_WIDGET=false    # kein Panel (laufendes wird beendet)
```

Nach Änderung: `./stop.sh && ./start.sh`. (Umgebungsvariable schlägt `.env`.)
