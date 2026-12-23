"""Tests fuer die Laufzeit-Schalter (runtime/toggles.json) und das optionale Vorlesen."""
import json
import pathlib
import tempfile
import unittest
from unittest import mock

import pi_listen


class TogglesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self._orig = pi_listen.TOGGLES_FILE
        pi_listen.TOGGLES_FILE = pathlib.Path(self.tmp.name) / "toggles.json"

    def tearDown(self) -> None:
        pi_listen.TOGGLES_FILE = self._orig
        self.tmp.cleanup()

    def test_ohne_datei_ist_alles_aus(self) -> None:
        self.assertEqual(pi_listen.toggles(), {})
        self.assertFalse(pi_listen.tts_enabled())

    def test_lesen(self) -> None:
        pi_listen.TOGGLES_FILE.write_text(json.dumps({"tts": True}), encoding="utf-8")
        self.assertTrue(pi_listen.tts_enabled())

    def test_kaputte_datei_ist_aus(self) -> None:
        pi_listen.TOGGLES_FILE.write_text("{kaputt", encoding="utf-8")
        self.assertFalse(pi_listen.tts_enabled())

    def test_kein_json_objekt_ist_aus(self) -> None:
        pi_listen.TOGGLES_FILE.write_text("[1, 2]", encoding="utf-8")
        self.assertEqual(pi_listen.toggles(), {})

    def test_sprechen_ohne_schalter_startet_nichts(self) -> None:
        with mock.patch("pi_listen.subprocess.Popen") as popen:
            pi_listen.speak("Hallo Welt")
        popen.assert_not_called()

    def test_sprechen_mit_schalter_ruft_say_ohne_markdown(self) -> None:
        pi_listen.TOGGLES_FILE.write_text(json.dumps({"tts": True}), encoding="utf-8")
        with mock.patch("pi_listen.subprocess.Popen") as popen:
            pi_listen.speak("**Fertig.** Der Fix von `pi_listen.py` ist drin.")
        popen.assert_called_once()
        argv = popen.call_args[0][0]
        self.assertEqual(argv[0], "say")
        self.assertIn("Fertig.", argv[-1])
        self.assertIn("pi_listen.py", argv[-1])
        self.assertNotIn("*", argv[-1])
        self.assertNotIn("`", argv[-1])

    def test_sprechen_entfernt_auch_ueberschriften_ab_zeile_zwei(self) -> None:
        pi_listen.TOGGLES_FILE.write_text(json.dumps({"tts": True}), encoding="utf-8")
        with mock.patch("pi_listen.subprocess.Popen") as popen:
            pi_listen.speak("Ergebnis:\n## Details\n### Noch tiefer")
        gesprochen = popen.call_args[0][0][-1]
        self.assertNotIn("#", gesprochen)
        self.assertIn("Details", gesprochen)

    def test_leerer_text_wird_nicht_vorgelesen(self) -> None:
        pi_listen.TOGGLES_FILE.write_text(json.dumps({"tts": True}), encoding="utf-8")
        with mock.patch("pi_listen.subprocess.Popen") as popen:
            pi_listen.speak("  \n ")
        popen.assert_not_called()


if __name__ == "__main__":
    unittest.main()
