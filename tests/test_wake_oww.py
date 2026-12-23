"""Unit-Tests: Wake-Datei-Auswahl in wake_oww (ohne openWakeWord)."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import wake_oww  # noqa: E402


class TestResolveWakeFile(unittest.TestCase):
    def test_audio_file_without_wake_file_writes_nothing(self):
        self.assertIsNone(wake_oww.resolve_wake_file("clip.pcm", None, Path("/tmp/here")))

    def test_live_writes_runtime_wake_ts(self):
        here = Path("/tmp/here")
        self.assertEqual(
            wake_oww.resolve_wake_file(None, None, here),
            here / "runtime" / "wake.ts",
        )

    def test_explicit_wake_file_wins_over_audio_file(self):
        self.assertEqual(
            wake_oww.resolve_wake_file("clip.pcm", "/tmp/out.ts", Path("/tmp/here")),
            Path("/tmp/out.ts"),
        )


if __name__ == "__main__":
    unittest.main()
