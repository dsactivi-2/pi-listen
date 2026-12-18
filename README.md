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

## STT-Engine wechseln (Soniox ⇄ Deepgram)

In `~/pi-listen/.env`:

```
PI_STT_ENGINE=soniox     # oder: deepgram  — genau EINE Engine läuft (exklusiv)
```

Wechsel: `./stop.sh && ./start.sh`. Log zeigt `STT-Engine: … (exklusiv …)`.

**Deepgram-Zusatzfunktionen** (alle über `.env`):
`DEEPGRAM_MODEL=nova-3-general` (Deutsch) · `DEEPGRAM_SMART_FORMAT`, `DEEPGRAM_PUNCTUATE`,
`DEEPGRAM_DIARIZE`, `DEEPGRAM_NUMERALS` (true/false) · `DEEPGRAM_ENDPOINTING=300` (ms) ·
`DEEPGRAM_UTTERANCE_END_MS=1000` · `DEEPGRAM_KEYWORDS=Begriff:3,…` (optional).

## Decision-Modelle (Cloudflare / Gateway)

Für die JEV-Target-Erkennung in pi-cua (cua-driver) — in `.env`:

```
CLOUDFLARE_ACCOUNT_ID=…
CLOUDFLARE_API_KEY=…          # API-Token (Bearer)
CUA_JEV_CLASSIFIER=workers-ai # optional: Workers AI statt Vercel AI Gateway
AI_GATEWAY_API_KEY=…          # Alternative (Vercel AI Gateway JEV)
```

Der Listener lädt `.env` in seine Umgebung → das pi-RPC-Kind erbt die Variablen.
`.env` ist lokal (chmod 600) und in `.gitignore`; Vorlage: **`.env.example`**.

## Sprache

```
PI_LANG=de      # default; oder PI_LANG=auto (automatische Erkennung)
```
- **Soniox:** `language_hints=[de]` (bessere Genauigkeit). Bei `auto`: keine Hints + `enable_language_identification`.
- **Deepgram:** `language=de`. Bei `auto`: `language=multi` (Nova-3 Multilingual).
- Überschreibbar per CLI: `--lang de|auto`.

Sprachen werden also nicht automatisch erkannt, solange `PI_LANG=de` steht — für Deutsch ist das die genauere Wahl.
