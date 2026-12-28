# pi-listen — Live: du redest, pi handelt

Start:  ./start.sh      Stop: ./stop.sh      Log: logs/listen.log

**Vollständige Dokumentation:** [`docs/DOKUMENTATION.md`](docs/DOKUMENTATION.md)
**Analyse & Roadmap:** [`docs/EMPFEHLUNGEN.md`](docs/EMPFEHLUNGEN.md)

Ablauf (Default): Mikro (ffmpeg, 16 kHz mono) → openWakeWord lokal (`alexa`) → Intent Gate →
Deepgram Live-STT (`nova-3-general`, erst nach Wake) → finaler Satz → `pi --mode rpc`
(cwd /Users/Shared/pi-voice, Allowlist desktop_observe/desktop_act/desktop_driver/bash/read) →
pi handelt mit cua-driver (Maus/Bildschirm) oder bash (API). Kein Hermes. Antworten
erscheinen in Panels; optional liest pi sie vor (Schalter „Sprechen“, Standard aus).
Soniox (`stt-rt-v6`) ist als alternative Engine umschaltbar.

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
PI_STT_ENGINE=deepgram   # default; oder: soniox — genau EINE Engine läuft (exklusiv)
```

Wechsel: `./stop.sh && ./start.sh`. Log zeigt `STT-Engine: … (exklusiv …)`.

**Deepgram-Zusatzfunktionen** (alle über `.env`):
`DEEPGRAM_MODEL=nova-3-general` (Deutsch) · `DEEPGRAM_SMART_FORMAT`, `DEEPGRAM_PUNCTUATE`,
`DEEPGRAM_DIARIZE`, `DEEPGRAM_NUMERALS` (true/false) · `DEEPGRAM_ENDPOINTING=300` (ms) ·
`DEEPGRAM_UTTERANCE_END_MS=1000` · `DEEPGRAM_KEYWORDS=Begriff:3,…` (optional).

## Decision-Modelle (Cloudflare / Gateway)

Für die JEV-Target-Erkennung in pi-cua (cua-driver) — in `.env`:

```
# JEV läuft über TypeSafe direkt (TYPESAFE_API_KEY) – Cloudflare/AI-Gateway sind Altlasten und nicht nötig.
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

### Deepgram-Variablen (vollständig)

| Env | Default | Param | Hinweis |
|---|---|---|---|
| `DEEPGRAM_SMART_FORMAT` | true | `smart_format` | Formatierung (Datum/Uhrzeit/Zahlen), aktiviert zugleich Punctuation |
| `DEEPGRAM_INTERIM_RESULTS` | true | `interim_results` | vorläufige Ergebnisse beim Streamen |
| `DEEPGRAM_ENDPOINTING` | 300 | `endpointing` | ms, 0–5000 (10–999 meist am besten) |
| `DEEPGRAM_KEYTERMS` | – | `keyterm` | bis 100 Begriffe, mehrere mit `\|` trennen — **bei Nova 3 der richtige Weg** |
| `DEEPGRAM_DIARIZE` | true | `diarize` (false → aus) | Sprecherwechsel |
| `DEEPGRAM_DIARIZE_MODEL` | latest | `diarize_model` | **nicht mit `diarize` kombinierbar** (Deepgram 400) — wenn gesetzt, wird nur `diarize_model` gesendet |
| `DEEPGRAM_PUNCTUATE` | true | `punctuate` | Satzzeichen + Groß/Klein |
| `DEEPGRAM_PROFANITY_FILTER` | false | `profanity_filter` | Schimpfwörter entfernen |
| `DEEPGRAM_REDACT` | – | `redact` | z. B. `pii` — **nicht für `de`** (wird dann übersprungen + geloggt) |
| `DEEPGRAM_REPLACE` | – | `replace` | `find:replace` (find lowercase), mehrere mit `\|` |
| `DEEPGRAM_SEARCH` | – | `search` | Suchbegriffe, mehrere mit `\|` |
| `DEEPGRAM_KEYWORDS` | – | `keywords` | `wort:boost`, mehrere mit `\|` — **nicht für Nova 3** (wird ignoriert + geloggt) |
| `DEEPGRAM_VAD_EVENTS` | true | `vad_events` | „SpeechStarted"-Events |
| `DEEPGRAM_DICTATION` | false | `dictation` | gesprochene Satzzeichen — **nicht für `de`** (übersprungen + geloggt) |
| `DEEPGRAM_NUMERALS` | true | `numerals` | Zahlen als Ziffern („neunhundert" → „900") |

Finden sich in `.env` / `.env.example`; alle werden beim Verbinden geloggt (`Deepgram-Parameter: …`).

## JEV Desktop-Targeting (default ON)

Der Listener schickt nach dem Start automatisch `/desktop jev on` an die pi-RPC-Session →
`desktop_act` akzeptiert `target: "Speichern-Button"` (Klassifikator wählt das Element aus dem
Accessibility-Baum).

**Credential-Situation (historisch):** Vercel AI Gateway → 401, Cloudflare Workers AI → 402. **TypeSafe direkt
(`TYPESAFE_API_KEY`) funktioniert** (GETESTET: choice=richtig, ~0.35 s, 0.97 confidence).
Deshalb: `setup-jev.sh` patcht `@edlsh/cua-core/dist/jev.js` auf
`https://api.typesafe.ai/v1/systemone` + Modell `jev-latest` und legt
`~/.pi/agent/cua.json` mit `"jevApiKey": "!printf %s \"$TYPESAFE_API_KEY\""` an.
Nach `pi update` ggf. `./setup-jev.sh` erneut ausführen.

## Intent Gate / Weckwort (default: session)

Standard: **`PI_GATE_MODE=session`** — pi reagiert erst, wenn das Weckwort fällt;
danach bleibt das Fenster für Folgesätze offen.

```
PI_GATE_MODE=session        # session | wake | off
PI_WAKE_WORD=pi|hey pi|hallo pi|ok pi
PI_GATE_WINDOW=120           # Sekunden offen nach Weckwort (nächster Satz verlängert)
PI_GATE_MIN_WORDS=1         # Wörter nach dem Weckwort nötig (sonst „Weckwort allein“)
PI_GATE_LANG_CHECK=true     # fremdsprachigen Hintergrund (nicht Deutsch) verwerfen
PI_GATE_NOTIFY_REJECT=false # verworfene Sätze als Notification anzeigen
```

- `wake`: jede Äußerung braucht das Weckwort; `off`: alles geht an pi.
- Deepgram: Weckwort-Varianten werden zusätzlich als `keyterm` gepromptet (sonst schluckt es kurze Wörter wie „Pi").
- **Deepgram hat keine eingebaute Wake-Word-Erkennung** — die Schranke ist clientseitig (Transkript-Prüfung nach dem Erkennen).

## Lokaler Wecker: openWakeWord (parallel, offline)

`wake_oww.py` läuft in `.venv-oww` (Python 3.12, `openwakeword` + onnxruntime) neben dem Listener,
hört über ein eigenes ffmpeg-Mikro (Auto-Follow) und erkennt das Weckwort **lokal** (ONNX, ~80-ms-Frames):

```
PI_WAKE_OWW=true                 # default: lokaler Wecker an
PI_WAKE_OWW_MODEL=hey_jarvis     # vortrainiert: alexa | hey_mycroft | hey_jarvis | hey_rhasspy
PI_WAKE_OWW_THRESHOLD=0.6
PI_WAKE_OWW_COOLDOWN=2
```

- Bei Erkennung schreibt `wake_oww.py` einen Zeitstempel nach `runtime/wake.ts`; der `WakeGate` öffnet
  beim nächsten Transkript das Fenster (120 s) und loggt `Gate: openWakeWord hat geweckt …`.
- Weckwort-Varianten in `PI_WAKE_WORD` (inkl. `hey jarvis`, …) werden im Deepgram-Transkript erkannt/entfernt
  und als `keyterm` gepromptet — so wirkt der Weck-Weg auch, wenn openWakeWord das Wort nicht erkennt.
- **Kein fertiges Modell für „Pi"**: openWakeWord bringt nur englische Weckwörter mit. Für „Hey Pi" bräuchte es
  Custom-Training resp. Porcupine (Picovoice AccessKey + Console). Für Tests: `wake_oww.py --audio-file x.pcm`.

## STT-Aktivmodus (Schalter): dauerhaft vs. nur nach Wake

```
PI_STT_ACTIVE=always   # default: Deepgram laeuft durchgehend (Wake per openWakeWord ODER Transkript-Weckwort)
PI_STT_ACTIVE=wake     # Deepgram (WS) startet NUR bei Wake (openWakeWord 'Hey Jarvis'); 120s-Fenster;
                       # danach Verbindung zu; ~2s Ringpuffer wird beim Start mitgeschickt (kein Wortverlust)
```
- Bei `wake` läuft lokal immer nur der openWakeWord-Wecker (kein Cloud-Traffic bis Wake). Transkript-Weckwörter („Pi") gehen dann nicht (kein STT aktiv) — nur openWakeWord weckt.
- `wake` ist nur für Deepgram implementiert (Soniox → Hinweis im Log, läuft dauerhaft).
- Wechsel: `./stop.sh && ./start.sh`. Log: `STT-Aktivmodus: …`, `Deepgram-Bereitschaft: warte auf Wake …`, `Gate: openWakeWord hat geweckt …`, `Deepgram verbunden … Wake aktiv`.

## Wake-Word-Modelle (openWakeWord) & eigene Weckwörter

Vortrainiert (PI_WAKE_OWW_MODEL): `alexa`, `hey_mycroft`, `hey_jarvis` (default), `hey_rhasspy` (+ `timer`, `weather` ungeeignet).
Eigene Weckwörter:
1. **Transkript-Weg (sofort, ohne Modell):** `PI_WAKE_WORD` erweitern (mehrere mit `|`) — erkennt Deepgram im Text (z. B. `pi|hey pi|…`).
2. **Porcupine (Picovoice):** `pvporcupine.train_wake_word_from_phrase(access_key, out.pptx?, 'de', 'hey pi')` erzeugt ein deutsches Custom-Modell — braucht kostenlosen **Picovoice AccessKey** (Console).
3. **openWakeWord custom:** eigenes ONNX-Modell trainieren (openwakeword.train, synthetische Positiv-Samples + Negativ-Daten; aufwändiger).

## Voice-pi: eingeschraenkte Tools & Skills

Die RPC-Instanz wird mit `--no-skills --no-mcp --tools desktop_observe,desktop_act,desktop_driver,bash,read` gestartet
(`PI_VOICE_TOOLS` ueberschreibt die Liste). Kontext: `/Users/Shared/pi-voice/AGENTS.md` (Kopie: `voice-AGENTS.md`) —
nur Bildschirm/Maus/Tastatur per cua-driver + API per bash; Ziel nennen statt Schrittliste.


## Tests & CI

```bash
python3 -m unittest discover -s tests -v        # 26 Unit-Tests
./tests/smoke.sh                                 # lokal: inkl. Wake-Simulation (TTS-Audio)
pip-audit --disable-pip --no-deps -r requirements.txt
pip-audit --disable-pip --no-deps -r requirements-oww.txt
python3 scripts/cua-check.py                      # CUA-Driver-Check (Live-Lesetests)
```
GitHub Actions: `.github/workflows/ci.yml` (Job `tests`: py_compile, `bash -n`, Unit-Tests, Swift-Build, pip-audit) und `.github/workflows/audit.yml` (wöchentlich montags 06:00 UTC + manuell: pip-audit auf `requirements.txt`/`requirements-oww.txt`). `.github/dependabot.yml`: wöchentliche Dependency-PRs (pip, Minor/Patch gruppiert).
`main` ist geschützt (PR + linear history + required check `tests`) — nur Squash-Merge.


## Für Agenten

- **`AGENTS.md`** — Regeln, Befehle, Architektur-Kurz (immer zuerst lesen)
- **`CLAUDE.md`** — Einstieg für Claude-Code (verweist auf AGENTS.md)
- **`docs/HANDOFF.md`** — aktueller Stand, offene Issues, Übergabe
- **`.pi/skills/pi-listen/SKILL.md`** — Skill: Projekt übernehmen/betreiben (`.claude/skills/pi-listen` verweist darauf)
- **`.pi/`** — Pi-Projektprofil: Skill, `APPEND_SYSTEM.md`, `settings.json` (projektgebundene Pakete/Skills/MCPs); Start: `cd ~/pi-listen && pi`, `./pi-profile.sh` oder **globaler Alias `pi-listen`** (`./install-agent-alias.sh [name]` legt ihn in `~/.local/bin` an)
- **Andere Repos:** `pi-agent-init [--name ALIAS] [REPO]` legt dasselbe Muster dort an (idempotent; Skill-Starter + Alias)
- **Doku:** `docs/DOKUMENTATION.md` · **Roadmap:** `docs/EMPFEHLUNGEN.md`


## Neuer Mac (komplett einrichten)

```bash
git clone https://github.com/dsactivi-2/pi-listen.git ~/pi-listen
cd ~/pi-listen && ./install.sh
$EDITOR .env          # DEEPGRAM_API_KEY + TYPESAFE_API_KEY eintragen
./start.sh
```

- **Autostart:** LaunchAgents `de.activi.pilisten` (Listener) und `de.activi.cuadaemon` (CUA-Daemon mit Chrome-Grant) in `~/Library/LaunchAgents`, Start beim Login.
- **Logs:** `logs/listen.log`, `errors.log`, `daemon.out` (Rotation bei 10 MB, 3 Backups), `logs/pi-events.jsonl` (Rotation bei 50 MB, 3 Backups; `PI_LOG_MAX_BYTES`, `PI_EVENTS_MAX_BYTES`, `PI_LOG_BACKUPS`).
- **Update:** `./scripts/update.sh` (pull, pi-Erweiterungen, cua-driver, install.sh, Tests) · **Versionen:** `./scripts/versions.sh` → [docs/VERSIONEN.md](docs/VERSIONEN.md)
- **S3-Backup:** `./scripts/backup-s3.sh` (täglich 03:30 per LaunchAgent `de.activi.s3backup`), konfiguriert über `S3_BUCKET`, `S3_PREFIX`, `S3_ENDPOINT_URL`, `S3_INCLUDE_SESSIONS`, `S3_EXTRA_PATHS` + AWS-Credentials in `.env` oder `~/.aws`.

`install.sh` ist idempotent und richtet ein: Homebrew-Pakete (`ffmpeg`, `python@3.12`), `pi` + `pi-cua`,
`.venv`, `.venv-oww`, CUA-Python-SDK (`~/.venvs/cua-driver`), Widget-Build, Projektprofil + Alias
`pi-listen`, CUA Driver + MCP-Eintrag + JEV-Patch, Daemon mit Chrome-Grant, Tests.

**Bewusst nicht im Git (macht man auf dem neuen Mac einmal selbst):**
- `.env` mit Secrets (Deepgram-/Soniox-/TypeSafe-Keys) → aus `.env.example` anlegen und eintragen
- pi-Anmeldung (`pi auth login <provider>` / `/login`) und `~/.pi/agent/auth.json`
- macOS-Berechtigungen für CUA (`cua-driver permissions grant`: Bedienungshilfen + Bildschirmaufnahme)
- Git/GitHub-Login (`gh auth login`), optional weitere persönliche MCP-Server (`rea`, `radius`)
- alte Chats/Sessions, Logs, `.venv`-Binärdateien, CuaDriver.app, Chrome-Grant (wird vom Skript neu gesetzt)


## Secrets (1Password)

Alle Secrets (Deepgram, Soniox, TypeSafe, Cloudflare, S3/Contabo) liegen in **1Password** → Vault `pi-listen` → Item `pi-listen-secrets`. Zugriff über **Service Account** `pi-listen-agent` (nur `read_items` auf `pi-listen`, 90 Tage); Token lokal in `~/.config/pi-listen/op-service-account-token` (chmod 600). Der Start lädt sie per `op run --env-file=.env.tpl`; `.env` enthält nur noch nicht-geheime Konfiguration. Voraussetzung: 1Password-App offen/entsperrt und **Settings → Developer → Integrate with 1Password CLI** aktiv. S3-Platzhalter im Item (`BITTE_EINTRAGEN`) vor dem ersten Backup ausfüllen.


## Aufnahme & History

- **Computer History:** nicht mehr verfügbar — `cua-driver` kennt `--experimental-history` und `history` nicht mehr (geprüft mit 0.86.0).
- **Video-Trajektorien:** standardmäßig aus. `pi_listen.py` nimmt nur auf, während pi per Sprachbefehl den Desktop steuert (`desktop_*`-Tools), und stoppt am Auftragsende. Ablage: `~/cua-trajectories/pi-<Zeit>/` (Screenshots + `recording.mp4`), Upload mit dem täglichen S3-Backup. Prüfen: `cua-driver recording status`.
