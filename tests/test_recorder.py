"""Tests fuer die Aufnahme-Steuerung: nur bei Desktop-Tools an, am Auftragsende aus."""
import unittest
from unittest import mock

import pi_listen

TOOL = {"type": "tool_execution_start", "toolName": "desktop_act"}
ENDE = {"type": "agent_settled"}


class RecorderTest(unittest.TestCase):
    def setUp(self) -> None:
        self.rec = pi_listen.TrajectoryRecorder()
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
        self.ordner = "/Users/x/cua-trajectories/pi-20260101-000000"
        self.rec.stop(wait=True)
        self.assertEqual([c[0] for c in self.calls], ["stop"])


if __name__ == "__main__":
    unittest.main()
