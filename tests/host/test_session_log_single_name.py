import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class SessionLogSingleName(unittest.TestCase):
    def test_patch_applies_once(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "build/ntdll-unix/process_ios.c"
            source.parent.mkdir(parents=True)
            source.write_text(
                '''    if (link( src, dst ) == 0)
        dprintf( 2, "[session-log] Steam game %s: logs/%s-%s.txt\\n", name, name, stamp );
    else
        dprintf( 2, "failed\\n" );
''')
            script = ROOT / "scripts/apply_madeira_session_log.py"
            for _ in range(2):
                subprocess.run([sys.executable, str(script), tmp], check=True, capture_output=True)
            text = source.read_text()
            self.assertEqual(text.count("ideck_session_log_single_name"), 1)
            self.assertIn("rename( last, dst )", text)

    def test_app_separates_sessions_before_a_launch(self):
        swift = (ROOT / "iDeck/Application/SystemCoordinator+Diagnostics.swift").read_text()
        self.assertIn("Self.separateSessionLogs(url)", swift)
        fetch = (ROOT / "scripts/fetch_madeira_sources.sh").read_text()
        self.assertIn("apply_madeira_session_log.py", fetch)


if __name__ == "__main__":
    unittest.main()
