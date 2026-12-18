# pi-listen — Live: du redest, Soniox schreibt, pi handelt

Start:  ./start.sh      Stop: ./stop.sh      Log: logs/listen.log

Ablauf: Mikro (ffmpeg avfoundation :0, 16 kHz mono) → Soniox Realtime `stt-rt-v6`
(de, Endpoint Detection → `<end>`-Token) → finaler Satz als Prompt an
`pi --mode rpc` (cwd /Users/Shared/pi-voice, AGENTS.md dort) → pi nutzt seine
Tools (cua-desktop, bash, …). Kein Hermes, kein TTS.
