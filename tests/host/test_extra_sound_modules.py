import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LIST = (ROOT / "scripts/arm64ec_extra_modules.txt").read_text().splitlines()
MODULES = [line for line in LIST if line and not line.startswith("#")]


class ExtraSoundModulesTests(unittest.TestCase):
    def test_every_entry_is_a_module_folder_and_its_output(self):
        for line in MODULES:
            kind, folder, arch, name = line.split("/")
            self.assertIn(kind, ("dlls", "programs"), line)
            self.assertEqual(arch, "arm64ec-windows", line)
            self.assertEqual(folder.split(".")[0], name.split(".")[0], line)

    def test_directmusic_and_audio_codecs_are_carried(self):
        names = {line.rsplit("/", 1)[1] for line in MODULES}
        for wanted in ("dmusic.dll", "dmime.dll", "dswave.dll", "dsdmo.dll", "mp3dmod.dll", "wmadmod.dll",
                       "msadp32.acm", "msg711.acm", "midimap.dll", "l3codeca.acm", "mcicda.dll", "wdmaud.drv",
                       "ksproxy.ax", "dpvoice.dll", "wmvcore.dll"):
            self.assertIn(wanted, names)

    def test_no_entry_is_listed_twice(self):
        self.assertEqual(len(MODULES), len(set(MODULES)))


if __name__ == "__main__":
    unittest.main()
