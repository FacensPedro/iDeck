import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGETS = [line for line in (ROOT / "scripts/arm64ec_extra_modules.txt").read_text().splitlines()
           if line and not line.startswith("#")]


class ExtraWindowsModules(unittest.TestCase):
    def test_no_duplicates(self):
        self.assertEqual(len(TARGETS), len(set(TARGETS)))

    def test_web_database_and_device_modules_are_built(self):
        names = {target.rsplit("/", 1)[-1] for target in TARGETS}
        for name in ("mshtml.dll", "ieframe.dll", "oledb32.dll", "sapi.dll", "wuapi.dll",
                     "windows.ui.xaml.dll"):
            self.assertIn(name, names)
        # These need a native library iOS does not have.
        for name in ("winedmo.dll", "mfmp4srcsnk.dll", "odbc32.dll"):
            self.assertNotIn(name, names)


if __name__ == "__main__":
    unittest.main()
