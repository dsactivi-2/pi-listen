"""Tests fuer die Aufnahme-Steuerung: nur bei Desktop-Tools an, am Auftragsende aus."""
import os
import pathlib
import subprocess
import tempfile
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
        self.rec._cua = self._fake
        p = mock.patch("pi_listen.log")
        p.start()
        self.addCleanup(p.stop)
        self.addCleanup(self.rec._pool.shutdown)

    def _fake(self, *args):
        if args[0] == "status":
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
        self.ordner = "/tmp/cua-trajectories/pi-manuell"
        self.assertEqual(self._events(TOOL, ENDE), [])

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

    def _run(self, unterordner: str, per_path: bool = False, start_laeuft: bool = False) -> bool:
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
                '  status) cat "$S" 2>/dev/null;;\n'
                f'  stop) touch "{d}/gestoppt";;\n'
                "esac\n", encoding="utf-8")
            cua.chmod(0o755)
            ziel = f"{d}/{unterordner}"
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
        self.assertTrue(self._run("cua-trajectories/pi-1"))

    def test_fremde_aufnahme_bleibt(self) -> None:
        self.assertFalse(self._run("cua-trajectories/demo1"))
        self.assertFalse(self._run("anderswo/cua-trajectories/pi-1"))

    def test_cua_driver_ueber_path(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-1", per_path=True))

    def test_laufender_start_wird_abgewartet(self) -> None:
        self.assertTrue(self._run("cua-trajectories/pi-1", start_laeuft=True))


if __name__ == "__main__":
    unittest.main()
