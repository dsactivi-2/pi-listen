#!/usr/bin/env python3
"""Live-Voice-Bridge: Mikrofon -> Soniox Realtime STT -> pi RPC.

- Hört per ffmpeg (AVFoundation) auf das Mikrofon (16 kHz, mono, s16le).
- Streamt Audio zu Soniox (stt-rt-v6, Endpoint Detection -> <end>-Token).
- Finale Tokens werden gesammelt; bei <end> (oder Stille-Fallback) geht der
  Satz als prompt an eine laufende "pi --mode rpc"-Session.
- Kein TTS, kein Hermes. pi liest/handelt selbst (cua-driver-Tools etc.).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
LOGS = HERE / "logs"
LOGS.mkdir(exist_ok=True)
LOG_FILE = LOGS / "listen.log"
EVENTS_FILE = LOGS / "pi-events.jsonl"
VOICE_CWD = Path("/Users/Shared/pi-voice")

_log_lock = threading.Lock()


def log(msg: str) -> None:
    line = f"{time.strftime('%H:%M:%S')} {msg}"
    with _log_lock:
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(line + "\n")
        print(line, flush=True)


def notify(title: str, text: str) -> None:
    """macOS-Notification (sichtbares Feedback, da pi RPC headless ist)."""
    try:
        t = text.replace('"', "'").replace("\n", " ")[:220]
        tt = title.replace('"', "'")
        subprocess.run(["osascript", "-e", f'display notification "{t}" with title "{tt}"'],
                       timeout=5, capture_output=True)
    except Exception:
        pass


def load_soniox_key() -> str:
    key = os.environ.get("SONIOX_API_KEY")
    if key:
        return key
    envp = Path.home() / ".config/soniox/env"
    if envp.exists():
        for raw in envp.read_text().splitlines():
            if raw.startswith("SONIOX_API_KEY="):
                return raw.split("=", 1)[1].strip().strip('"').strip("'")
    raise SystemExit("SONIOX_API_KEY nicht gefunden")


def load_dotenv() -> None:
    """Projekt-.env laden (KEY=VALUE); vorhandene Umgebungsvariablen haben Vorrang."""
    p = HERE / ".env"
    if not p.exists():
        return
    for raw in p.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        v = v.strip().strip('"').strip("'")
        if k:
            os.environ[k] = v   # .env ist für den Listener authoritativ (überschreibt geerbte Shell-Werte)


WIDGET_DIR = HERE / "widget"


def widget_enabled() -> bool:
    return os.environ.get("PI_VOICE_WIDGET", "true").strip().lower() in ("1", "true", "yes", "on")


def stop_widget() -> None:
    subprocess.run(["pkill", "-x", "pi-voice-panel"], capture_output=True)


def start_widget(session_file: str) -> None:
    exe = WIDGET_DIR / "pi-voice-panel"
    if not exe.exists():
        log("Widget-Binary fehlt – baue ...")
        r = subprocess.run([str(WIDGET_DIR / "build.sh")], cwd=str(WIDGET_DIR),
                           capture_output=True, text=True, timeout=180)
        if r.returncode != 0 or not exe.exists():
            log(f"Widget-Build fehlgeschlagen: {(r.stderr or '')[-200:]}")
            return
    stop_widget()
    time.sleep(0.3)
    subprocess.Popen([str(exe), session_file or ""], cwd=str(WIDGET_DIR),
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    log(f"Widget gestartet (Session: {session_file})")


# --------------------------------------------------------------------------
# pi RPC
# --------------------------------------------------------------------------
class PiRPC:
    def __init__(self) -> None:
        self.proc = None
        self.lock = threading.Lock()
        self.busy = False
        self._seq = 0
        self._pending: dict[str, threading.Event] = {}
        self._results: dict[str, dict] = {}
        self._reader = None
        self.session_file: str | None = None
        self._evf = open(EVENTS_FILE, "a", encoding="utf-8")

    def _pi_bin(self) -> str:
        return shutil.which("pi") or "/Users/activi/.npm-global/bin/pi"

    def start(self) -> None:
        cmd = [self._pi_bin(), "--mode", "rpc"]
        log(f"starte pi RPC: {' '.join(cmd)} (cwd={VOICE_CWD})")
        self.proc = subprocess.Popen(
            cmd,
            cwd=str(VOICE_CWD),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()
        res = self._request("init-state", {"id": "init-state", "type": "get_state"}, timeout=8.0)
        if res and res.get("success"):
            self.session_file = (res.get("data") or {}).get("sessionFile")
            log(f"pi Session: {self.session_file}")
        else:
            log(f"pi get_state fehlgeschlagen: {res}")
        jev = self._request("jev-on", {"id": "jev-on", "type": "prompt", "message": "/desktop jev on"}, timeout=10.0)
        if jev and jev.get("success"):
            log("JEV-Targeting: default ON (/desktop jev on)")
        else:
            log(f"JEV konnte nicht aktiviert werden: {jev}")

    def _request(self, rid: str, payload: dict, timeout: float = 5.0):
        assert self.proc and self.proc.stdin
        ev = threading.Event()
        self._pending[rid] = ev
        try:
            self.proc.stdin.write(json.dumps(payload) + "\n")
            self.proc.stdin.flush()
        except Exception as e:
            log(f"pi stdin Fehler: {e}")
            self._pending.pop(rid, None)
            return None
        ev.wait(timeout)
        res = self._results.pop(rid, None)
        self._pending.pop(rid, None)
        return res

    def _read_loop(self) -> None:
        assert self.proc and self.proc.stdout
        for line in self.proc.stdout:
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except Exception:
                log(f"pi raw: {line[:200]}")
                continue
            try:
                self._evf.write(line + "\n")
                self._evf.flush()
            except Exception:
                pass
            t = ev.get("type")
            if t == "response":
                rid = ev.get("id")
                evobj = self._pending.get(rid)
                if evobj:
                    self._results[rid] = ev
                    evobj.set()
            elif t == "agent_start":
                self.busy = True
            elif t == "agent_settled":
                self.busy = False
                log(f"pi: fertig (settled aborted={ev.get('aborted')})")
            elif t == "tool_execution_start":
                log(f"pi: tool {ev.get('toolName')}")
            elif t == "tool_execution_end":
                pass
            elif t == "message_end":
                msg = ev.get("message") or {}
                if isinstance(msg, dict) and msg.get("role") == "assistant":
                    content = msg.get("content")
                    texts = []
                    if isinstance(content, list):
                        for c in content:
                            if isinstance(c, dict) and c.get("type") == "text":
                                texts.append(c.get("text", ""))
                    elif isinstance(content, str):
                        texts.append(content)
                    txt = "".join(texts).strip()
                    if txt:
                        log(f"pi sagt: {txt[:300]}")
                        notify("pi sagt", txt)

    def prompt(self, text: str) -> bool:
        if self.proc is None or self.proc.poll() is not None:
            self.start()
            time.sleep(1.0)
        assert self.proc and self.proc.stdin
        with self.lock:
            self._seq += 1
            rid = f"v{self._seq}"
            ev = threading.Event()
            self._pending[rid] = ev
            msg = {"id": rid, "type": "prompt", "message": text}
            if self.busy:
                msg["streamingBehavior"] = "steer"
            try:
                self.proc.stdin.write(json.dumps(msg) + "\n")
                self.proc.stdin.flush()
            except Exception as e:
                log(f"pi stdin Fehler: {e}")
                return False
        ev.wait(timeout=5.0)
        res = self._results.pop(rid, None)
        self._pending.pop(rid, None)
        if res is None:
            log("pi: keine Antwort auf prompt (timeout)")
            return False
        ok = bool(res.get("success"))
        disp = (res.get("data") or {}).get("disposition")
        if ok:
            if disp in ("started",):
                self.busy = True
            log(f"pi prompt akzeptiert (disposition={disp})")
        else:
            log(f"pi prompt abgelehnt: {res}")
        return ok


# --------------------------------------------------------------------------
# Audio (Mikro / Datei) -> PCM s16le 16k mono
# --------------------------------------------------------------------------
def default_input_name() -> str | None:
    """Name des System-Standard-Eingabegeräts (system_profiler, ~0,3 s)."""
    try:
        sp = subprocess.run(["system_profiler", "SPAudioDataType"], capture_output=True, text=True, timeout=10).stdout
        cur = None
        for line in sp.splitlines():
            stripped = line.strip()
            if line.startswith("        ") and not line.startswith("            ") and stripped.endswith(":"):
                cur = stripped[:-1]
            elif "Default Input Device: Yes" in line and cur:
                return cur
    except Exception:
        pass
    return None


def detect_input_device() -> tuple[str, str]:
    """Default-Eingabegerät des Systems ermitteln und auf ffmpeg-AVFoundation-Index mappen."""
    name = default_input_name()
    devs: dict[int, str] = {}
    try:
        p = subprocess.run(["ffmpeg", "-hide_banner", "-f", "avfoundation", "-list_devices", "true", "-i", ""],
                           capture_output=True, text=True, timeout=20)
        in_audio = False
        for line in ((p.stderr or "") + (p.stdout or "")).splitlines():
            if "AVFoundation audio devices:" in line:
                in_audio = True
                continue
            if in_audio:
                m = re.search(r"\[(\d+)\]\s+(.*?)\s+\[uid:", line)
                if m:
                    devs[int(m.group(1))] = m.group(2).strip()
    except Exception:
        pass
    if name:
        for idx, nm in devs.items():
            if nm.lower() == name.lower() or name.lower() in nm.lower() or nm.lower() in name.lower():
                return str(idx), nm
    if devs:
        idx = sorted(devs)[0]
        return str(idx), devs[idx]
    return "0", "?"


def mic_chunks(device: str | None):
    """Mikro-PCM-Stream. device=None → folgt automatisch dem System-Standard-Eingang
    (Wechsel z. B. AirPods <-> MacBook-Mikrofon werden erkannt und der ffmpeg-Capture neu gestartet)."""
    state: dict = {"proc": None}
    stop = threading.Event()

    if device is None:
        def watcher() -> None:
            last = default_input_name()
            while not stop.wait(1.0):
                cur = default_input_name()
                if cur and last and cur != last:
                    log(f"Mikrofon-Wechsel erkannt: {last} -> {cur}")
                    p = state.get("proc")
                    if p is not None:
                        try:
                            p.terminate()
                        except Exception:
                            pass
                if cur:
                    last = cur
        threading.Thread(target=watcher, daemon=True).start()

    try:
        while not stop.is_set():
            if device is None:
                idx, name = detect_input_device()
                log(f"Mikrofon: {name} [Index {idx}]")
            else:
                idx = device
                log(f"Mikrofon: Index {device} (fix)")
            cmd = [
                "ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error",
                "-f", "avfoundation", "-i", f":{idx}",
                "-ac", "1", "-ar", "16000", "-f", "s16le", "-acodec", "pcm_s16le", "pipe:1",
            ]
            p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            state["proc"] = p
            assert p.stdout
            try:
                while True:
                    b = p.stdout.read(2048)
                    if not b:
                        break
                    yield b
            finally:
                state["proc"] = None
                try:
                    p.terminate()
                except Exception:
                    pass
            if device is not None:
                break
            time.sleep(0.4)
    finally:
        stop.set()


def file_chunks(path: str, realtime: bool = True):
    data = Path(path).read_bytes()
    step = 2048
    for i in range(0, len(data), step):
        yield data[i:i + step]
        if realtime:
            time.sleep(step / 32000.0)  # 16 kHz * 2 bytes


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
def run_soniox(args, state: dict, lock: threading.Lock, flush, stop_timer: threading.Event) -> None:
    """Soniox Realtime STT (stt-rt-v6) — Endpoint Detection liefert <end>-Token."""
    key = load_soniox_key()
    from soniox import SonioxClient
    from soniox.types import RealtimeSTTConfig

    model = args.model or os.environ.get("SONIOX_MODEL") or "stt-rt-v6"
    client = SonioxClient(api_key=key)
    cfg = RealtimeSTTConfig(
        model=model,
        audio_format="pcm_s16le",
        sample_rate=16000,
        num_channels=1,
        language_hints=[] if args.lang == "auto" else [args.lang],
        enable_language_identification=(args.lang == "auto"),
        enable_endpoint_detection=True,
    )
    with client.realtime.stt.connect(config=cfg) as session:
        chunks = file_chunks(args.audio_file, realtime=not args.no_realtime_file) if args.audio_file else mic_chunks(args.device)
        threading.Thread(target=lambda: session.send_bytes(chunks, finish=args.audio_file is not None), daemon=True).start()
        log(f"Soniox verbunden ({model}) — lausche …")
        for event in session.receive_events():
            if getattr(event, "error_code", None):
                log(f"Soniox Fehler: {event.error_code} {event.error_message}")
            for tok in (getattr(event, "tokens", None) or []):
                text = tok.text
                if tok.is_final:
                    if text.strip() == "<end>":
                        flush("end")
                    else:
                        with lock:
                            state["buf"].append(text)
                            state["last_final"] = time.time()
                else:
                    state["partial"] = text
            if getattr(event, "finished", False):
                log("Soniox Session beendet")
                break


def _env_bool(name: str, default: bool) -> bool:
    v = os.environ.get(name)
    if v is None:
        return default
    return v.strip().lower() in ("1", "true", "yes", "on")


def run_deepgram(args, state: dict, lock: threading.Lock, flush, stop_timer: threading.Event) -> None:
    """Deepgram Live-STT (nova-3) inkl. Zusatzfunktionen — alle über DEEPGRAM_*-ENV steuerbar:
    smart_format, interim_results, endpointing, keyterm, diarize/diarize_model, punctuate,
    profanity_filter, redact, replace, search, keywords, vad_events, dictation, numerals, utterance_end_ms."""
    import asyncio
    from urllib.parse import urlencode
    import websockets

    key = os.environ.get("DEEPGRAM_API_KEY", "").strip()
    if not key:
        raise SystemExit("DEEPGRAM_API_KEY fehlt (in ~/pi-listen/.env setzen)")
    model = os.environ.get("DEEPGRAM_MODEL", "nova-3-general").strip()
    lang = "multi" if args.lang == "auto" else args.lang

    def _flag(name: str, default: bool) -> str:
        return "true" if _env_bool(name, default) else "false"

    def _split(env_name: str) -> list[str]:
        raw = os.environ.get(env_name, "").strip()
        return [x.strip() for x in re.split(r"[|\n]", raw) if x.strip()] if raw else []

    params: list[tuple[str, str]] = [
        ("model", model),
        ("language", lang),
        ("encoding", "linear16"),
        ("sample_rate", "16000"),
        ("channels", "1"),
        ("interim_results", _flag("DEEPGRAM_INTERIM_RESULTS", True)),
        ("smart_format", _flag("DEEPGRAM_SMART_FORMAT", True)),
        ("punctuate", _flag("DEEPGRAM_PUNCTUATE", True)),
        ("numerals", _flag("DEEPGRAM_NUMERALS", True)),
        ("vad_events", _flag("DEEPGRAM_VAD_EVENTS", True)),
        ("profanity_filter", _flag("DEEPGRAM_PROFANITY_FILTER", False)),
        ("endpointing", os.environ.get("DEEPGRAM_ENDPOINTING", "300")),
        ("utterance_end_ms", os.environ.get("DEEPGRAM_UTTERANCE_END_MS", "1000")),
    ]
    # Diarization: diarize_model und diarize duerfen NICHT kombiniert werden (Deepgram 400)
    dm = os.environ.get("DEEPGRAM_DIARIZE_MODEL", "").strip()
    if _env_bool("DEEPGRAM_DIARIZE", True):
        if dm:
            params.append(("diarize_model", dm))
        else:
            params.append(("diarize", "true"))
    else:
        params.append(("diarize", "false"))
    for term in _split("DEEPGRAM_KEYTERMS"):
        params.append(("keyterm", term))
    for phrase in _split("DEEPGRAM_SEARCH"):
        params.append(("search", phrase))
    for item in _split("DEEPGRAM_REPLACE"):
        params.append(("replace", item))
    kws = os.environ.get("DEEPGRAM_KEYWORDS", "").strip()
    if kws:
        if "nova-3" in model.lower():
            log("Deepgram: DEEPGRAM_KEYWORDS wird bei Nova 3 nicht unterstützt — ignoriert (nutze DEEPGRAM_KEYTERMS)")
        else:
            params.append(("keywords", kws.replace("|", ",")))
    if _env_bool("DEEPGRAM_DICTATION", False):
        if lang == "de":
            log("Deepgram: DEEPGRAM_DICTATION ist für Deutsch (de) nicht verfügbar — ignoriert")
        else:
            params.append(("dictation", "true"))
    redact = os.environ.get("DEEPGRAM_REDACT", "").strip()
    if redact:
        if lang == "de":
            log("Deepgram: DEEPGRAM_REDACT ist für Deutsch (de) nicht verfügbar — ignoriert")
        else:
            params.append(("redact", redact))
    url = "wss://api.deepgram.com/v1/listen?" + urlencode(params)
    log("Deepgram-Parameter: " + ", ".join(f"{k}={v}" for k, v in params if k not in ("encoding", "sample_rate", "channels")))

    async def _run() -> None:
        headers = {"Authorization": f"Token {key}"}
        try:
            cm = websockets.connect(url, additional_headers=headers, max_size=None, ping_interval=20)
        except TypeError:
            cm = websockets.connect(url, extra_headers=headers, max_size=None, ping_interval=20)
        async with cm as ws:
            loop = asyncio.get_running_loop()
            q: asyncio.Queue = asyncio.Queue(maxsize=64)

            def reader() -> None:
                try:
                    gen = file_chunks(args.audio_file, realtime=not args.no_realtime_file) if args.audio_file else mic_chunks(args.device)
                    for b in gen:
                        asyncio.run_coroutine_threadsafe(q.put(b), loop)
                    asyncio.run_coroutine_threadsafe(q.put(None), loop)
                except Exception as e:
                    log(f"Audio-Reader Fehler: {e}")

            threading.Thread(target=reader, daemon=True).start()
            log(f"Deepgram verbunden ({model}) — lausche …")

            async def sender() -> None:
                while True:
                    b = await q.get()
                    if b is None:
                        try:
                            await ws.send(json.dumps({"type": "CloseStream"}))
                        except Exception:
                            pass
                        return
                    await ws.send(b)

            stask = asyncio.create_task(sender())
            try:
                async for message in ws:
                    try:
                        ev = json.loads(message)
                    except Exception:
                        continue
                    t = ev.get("type")
                    if t == "Results":
                        alts = (ev.get("channel") or {}).get("alternatives") or [{}]
                        transcript = ((alts[0] or {}).get("transcript") or "").strip()
                        if transcript:
                            if ev.get("is_final"):
                                with lock:
                                    state["buf"].append(transcript + " ")
                                    state["last_final"] = time.time()
                                state["partial"] = ""
                            else:
                                state["partial"] = transcript
                        if ev.get("speech_final"):
                            flush("end")
                    elif t == "UtteranceEnd":
                        flush("end")
                    elif t == "Error":
                        log(f"Deepgram Fehler: {ev}")
            except websockets.ConnectionClosed:
                pass
            finally:
                stask.cancel()

    try:
        asyncio.run(_run())
    except KeyboardInterrupt:
        log("Abbruch (KeyboardInterrupt)")
    finally:
        log("Deepgram Session beendet")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--audio-file", help="PCM s16le 16k mono Datei statt Mikro (Test)")
    ap.add_argument("--no-realtime-file", action="store_true", help="Datei ohne Throttle einspeisen")
    ap.add_argument("--device", default=None, help="AVFoundation Audio-Geraeteindex (default: automatisch = System-Default-Input)")
    ap.add_argument("--engine", default=None, help="STT-Engine: soniox | deepgram (default: ENV PI_STT_ENGINE oder soniox)")
    ap.add_argument("--model", default=None, help="Soniox-Modell (default SONIOX_MODEL oder stt-rt-v6)")
    ap.add_argument("--lang", default=None, help="Sprache: de (default) | auto/multi (automatische Erkennung) — oder ENV PI_LANG")
    ap.add_argument("--silence-flush", type=float, default=1.5, help="Flush nach X s ohne neue finale Tokens")
    ap.add_argument("--no-pi", action="store_true", help="nur STT, kein pi")
    args = ap.parse_args()

    load_dotenv()
    args.lang = (args.lang or os.environ.get("PI_LANG") or "de").strip().lower()
    if args.lang in ("", "autodetect", "multi"):
        args.lang = "auto"
    if not args.audio_file and args.device is None:
        _idx, devname = detect_input_device()
        log(f"Mikrofon (System-Default, folgt automatisch): {devname} [Index {_idx}]")
    log("=" * 60)
    log(f"pi_listen start (model={args.model}, lang={args.lang}, audio={'file:'+args.audio_file if args.audio_file else 'mic:'+(str(args.device) if args.device is not None else 'auto')})")

    pi = None if args.no_pi else PiRPC()
    if pi:
        pi.start()
        if not args.audio_file:
            if widget_enabled():
                start_widget(pi.session_file or "")
            else:
                stop_widget()
                log("Widget aus (PI_VOICE_WIDGET=false)")

    engine = (args.engine or os.environ.get("PI_STT_ENGINE") or "soniox").strip().lower()
    if engine not in ("soniox", "deepgram"):
        raise SystemExit(f"Ungültige PI_STT_ENGINE: {engine!r} (erlaubt: soniox | deepgram)")
    log(f"STT-Engine: {engine} (exklusiv — die andere ist aus)")

    lock = threading.Lock()
    state = {"buf": [], "last_final": 0.0, "partial": ""}

    def flush(reason: str) -> None:
        if args.no_pi:
            with lock:
                if state["buf"]:
                    state["buf"].clear()
            return
        with lock:
            if not state["buf"]:
                return
            text = re.sub(r"\s+", " ", "".join(state["buf"])).strip()
            state["buf"].clear()
        if not text:
            return
        log(f"STT [{reason}]: {text}")
        notify("🎤 STT", text)
        assert pi is not None
        ok = pi.prompt(text)
        if not ok:
            log("prompt nicht angenommen")

    stop_timer = threading.Event()

    def timer_loop() -> None:
        while not stop_timer.is_set():
            time.sleep(0.25)
            with lock:
                age = time.time() - state["last_final"]
            if age > args.silence_flush:
                flush("stille")

    t = threading.Thread(target=timer_loop, daemon=True)
    t.start()

    try:
        if engine == "soniox":
            run_soniox(args, state, lock, flush, stop_timer)
        else:
            run_deepgram(args, state, lock, flush, stop_timer)
    except KeyboardInterrupt:
        log("Abbruch (KeyboardInterrupt)")
    finally:
        stop_timer.set()
        flush("ende")


if __name__ == "__main__":
    main()
