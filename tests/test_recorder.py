"""Tests fuer die Aufnahme-Steuerung: nur bei Desktop-Tools an, am Auftragsende aus."""
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock

import pi_listen

TOOL = {"type": "tool_execution_start", "toolName": "desktop_act"}
ENDE = {"type": "agent_settled"}


class RecorderTest(unittest.TestCase):
    def setUp(self) -> None:
        self.rec = pi_listen.TrajectoryRecorder()
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.rec.BASE = pathlib.Path(self.tmp.name) / "cua-trajectories"
        self.ordner = None      # Ordner der laufenden Aufnahme, None = aus
        self.calls = []
        self.start_ok = True
        self.status_fehler = 0  # so viele Statusabfragen schlagen fehl
        self.rec.RETRY_S = 0
        self.rec._cua = self._fake
        p = mock.patch("pi_listen.log")
        p.start()
        self.addCleanup(p.stop)
        self.addCleanup(self.rec._pool.shutdown)

    def _fake(self, *args):
        if args[0] == "status":
            if self.status_fehler:
                self.status_fehler -= 1
                return False, "timeout"
            return True, f"Recording: enabled\n  output_dir: {self.ordner}" if self.ordner else "Recording: disabled"
        self.calls.append(args)
        if args[0] == "start":
            if not self.start_ok:
                return False, "permissions_pending"
            self.ordner = args[1]
        else:
            self.ordner = None
        return True, ""

    def _events(self, *evs) -> list:
        for ev in evs:
            self.rec.on_event(ev)
        self.rec._pool.submit(lambda: None).result(5)
        return [c[0] for c in self.calls]

    def test_ohne_desktop_tool_keine_aufnahme(self) -> None:
        bash = {"type": "tool_execution_start", "toolName": "bash"}
        self.assertEqual(self._events({"type": "agent_start"}, bash, ENDE), [])

    def test_ein_start_und_ein_stopp_je_auftrag(self) -> None:
        self.assertEqual(self._events(TOOL, TOOL, ENDE), ["start", "stop"])
        self.assertIn("/cua-trajectories/pi-", self.calls[0][1])
        self.assertIn("--video", self.calls[0])

    def test_fremde_aufnahme_bleibt(self) -> None:
        self.ordner = "/Users/x/cua-trajectories/demo1"
        self.assertEqual(self._events(TOOL, ENDE), [])

    def test_fehlstart_wird_beim_naechsten_tool_wiederholt(self) -> None:
        self.start_ok = False
        self._events(TOOL)
        self.start_ok = True
        self.assertEqual(self._events(TOOL, ENDE), ["start", "start", "stop"])

    def test_stop_beendet_rest_einer_alten_sitzung(self) -> None:
        self.ordner = f"{self.rec.BASE}/pi-20260101-000000"
        self.rec.stop()
        self._events()
        self.assertEqual([c[0] for c in self.calls], ["stop"])

    def test_gleicher_ordnername_ausserhalb_bleibt(self) -> None:
        self.ordner = "/tmp/cua-trajectories/pi-20260101-000000"
        self.assertEqual(self._events(TOOL, ENDE), [])

    def test_eigener_name_mit_pi_praefix_bleibt(self) -> None:
        self.ordner = f"{self.rec.BASE}/pi-notes"
        self.assertEqual(self._events(TOOL, ENDE), [])

    def test_statusfehler_verhindert_stopp_nicht(self) -> None:
        self._events(TOOL)
        self.status_fehler = 2
        self.assertEqual(self._events(ENDE), ["start", "stop"])

    def test_unbekannter_status_startet_nichts(self) -> None:
        self.status_fehler = 3
        self.assertEqual(self._events(TOOL), [])

    def test_cua_laeuft_in_eigener_sitzung(self) -> None:
        with mock.patch("pi_listen.subprocess.run") as run:
            run.return_value = mock.Mock(returncode=0, stdout="", stderr="")
            pi_listen.TrajectoryRecorder()._cua("status")
        self.assertTrue(run.call_args.kwargs["start_new_session"])

    def test_cleanup_laeuft_vor_der_ersten_aufnahme(self) -> None:
        def run(cmd, **_):
            self.calls.append((pathlib.Path(cmd[0]).name,))
            return mock.Mock(stdout="", stderr="")
        with mock.patch("pi_listen.subprocess.run", side_effect=run):
            self.rec.cleanup()
            self.assertEqual(self._events(TOOL), ["stop-recording.sh", "start"])

    def test_gleiche_sekunde_ergibt_zwei_ordner(self) -> None:
        with mock.patch("pi_listen.time.strftime", return_value="20260101-000000"):
            self._events(TOOL, ENDE)
            pathlib.Path(self.calls[0][1]).mkdir(parents=True)
            self._events(TOOL, ENDE)
        ordner = [c[1] for c in self.calls if c[0] == "start"]
        self.assertEqual(len(set(ordner)), 2)

    def test_nach_close_startet_nichts_mehr(self) -> None:
        self._events(TOOL)
        self.rec.close()
        self.assertEqual(self._events(TOOL), ["start", "stop"])


class StopRecordingScriptTest(unittest.TestCase):
    """scripts/stop-recording.sh mit einem nachgebauten cua-driver."""

    def _run(self, unterordner: str, per_path: bool = False, start_laeuft: bool = False,
             statusfehler: bool = False) -> bool:
        script = pathlib.Path(pi_listen.__file__).parent / "scripts" / "stop-recording.sh"
        with tempfile.TemporaryDirectory() as d:
            home = pathlib.Path(d)
            (home / "bin").mkdir()
            cua = home / "bin" / "cua-driver"
            cua.write_text(
                "#!/bin/bash\n"
                f'S="{d}/status"\n'
                'case "$2" in\n'
                '  start) sleep 1; echo "Recording: enabled" > "$S"; echo "  output_dir: $3" >> "$S";;\n'
                f'  status) if [ -e "{d}/fehler" ]; then rm "{d}/fehler"; echo timeout; exit 1; fi; cat "$S";;\n'
                f'  stop) touch "{d}/gestoppt";;\n'
                "esac\n", encoding="utf-8")
            cua.chmod(0o755)
            ziel = f"{d}/{unterordner}"
            if statusfehler:
                (home / "fehler").touch()
            proc = None
            if start_laeuft:
                proc = subprocess.Popen([str(cua), "recording", "start", ziel])
            else:
                (home / "status").write_text(f"Recording: enabled\n  output_dir: {ziel}\n", encoding="utf-8")
            text = script.read_text(encoding="utf-8")
            if per_path:   # App-Pfad ausblenden, damit der PATH-Fallback greift
                text = text.replace("/Applications/CuaDriver.app", f"{d}/fehlt.app")
            kopie = home / "stop-recording.sh"
            kopie.write_text(text, encoding="utf-8")
            env = {**os.environ, "HOME": d, "PATH": f"{d}/bin:{os.environ['PATH']}"}
            subprocess.run(["bash", str(kopie)] + ([] if per_path else [str(cua)]), env=env, check=True, timeout=60)
            if proc:
                proc.wait(10)
            return (home / "gestoppt").exists()

    def test_eigene_aufnahme_wird_beendet(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-20260101-000000"))

    def test_fremde_aufnahme_bleibt(self) -> None:
        self.assertFalse(self._run("cua-trajectories/demo1"))
        self.assertFalse(self._run("cua-trajectories/pi-notes"))
        self.assertFalse(self._run("anderswo/cua-trajectories/pi-20260101-000000"))

    def test_cua_driver_ueber_path(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-20260101-000000", per_path=True))

    def test_statusfehler_wird_wiederholt(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-20260101-000000", statusfehler=True))

    def test_laufender_start_wird_abgewartet(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-20260101-000000", start_laeuft=True))


class StopScriptTest(unittest.TestCase):
    """stop.sh in einer Kopie; pkill ist stillgelegt, damit echte Prozesse unberuehrt bleiben."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)
        repo = pathlib.Path(pi_listen.__file__).parent
        (self.dir / "scripts").mkdir()
        (self.dir / "bin").mkdir()
        (self.dir / "stop.sh").write_text((repo / "stop.sh").read_text(encoding="utf-8"), encoding="utf-8")
        self._script("bin/pkill", "exit 0")
        cua = self.dir / "bin" / "cua-driver"
        cua.write_text(f"#!{sys.executable}\nimport time\ntime.sleep(60)\n", encoding="utf-8")
        cua.chmod(0o755)
        self._script("scripts/stop-recording.sh", 'touch "$(dirname "$0")/../aufgerufen"')

    def _script(self, name: str, body: str) -> None:
        p = self.dir / name
        p.write_text(f"#!/bin/bash\n{body}\n", encoding="utf-8")
        p.chmod(0o755)

    def _start(self, name: str, code: str) -> subprocess.Popen:
        p = self.dir / name
        p.write_text(code, encoding="utf-8")
        proc = subprocess.Popen([sys.executable, str(p)], stdout=subprocess.PIPE, text=True)
        self.addCleanup(proc.stdout.close)
        self.addCleanup(proc.wait)
        threading.Thread(target=proc.wait, daemon=True).start()   # sonst wartet stop.sh auf einen Zombie
        self.addCleanup(proc.kill)
        self.zeile = proc.stdout.readline().strip()
        (self.dir / "listen.pid").write_text(str(proc.pid), encoding="utf-8")
        return proc

    def _stop(self) -> None:
        env = {**os.environ, "PATH": f"{self.dir}/bin:{os.environ['PATH']}"}
        subprocess.run(["bash", str(self.dir / "stop.sh")], env=env, check=True, timeout=60, capture_output=True)
        self.assertTrue((self.dir / "aufgerufen").exists())
        self.assertFalse((self.dir / "listen.pid").exists())

    def test_laufender_aufnahmestart_wird_nicht_abgebrochen(self) -> None:
        proc = self._start("pi_listen.py", (
            "import subprocess, time\n"
            f"p = subprocess.Popen([{str(self.dir / 'bin' / 'cua-driver')!r}, 'recording', 'start', 'x'])\n"
            "time.sleep(0.5)\nprint(p.pid, flush=True)\ntime.sleep(60)\n"))
        kind = int(self.zeile)
        self.addCleanup(os.kill, kind, signal.SIGKILL)
        self._stop()
        self.assertIsNotNone(proc.wait(5))
        os.kill(kind, 0)   # wirft, wenn der Start abgebrochen wurde

    def test_haengender_listener_wird_hart_beendet(self) -> None:
        proc = self._start("pi_listen.py", (
            "import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\n"
            "print('ok', flush=True)\ntime.sleep(60)\n"))
        self._stop()
        self.assertEqual(proc.wait(5), -signal.SIGKILL)

    def test_veraltete_pid_trifft_keinen_fremden_prozess(self) -> None:
        proc = self._start("fremd.py", "import time\nprint('ok', flush=True)\ntime.sleep(60)\n")
        self._stop()
        self.assertIsNone(proc.poll())


if __name__ == "__main__":
    unittest.main()
