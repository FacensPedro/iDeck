import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from support import ROOT


class SteamGameProcessTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("xcrun"), "Runs on the macOS GitHub Actions host (iOS Build)")
    def test_log_parsing_and_game_program_choice(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "steam-process"
            subprocess.run(["xcrun", "swiftc", "-parse-as-library",
                            str(ROOT / "iDeck/Runtime/SteamGameProcess.swift"),
                            str(ROOT / "tests/host/SteamGameProcessTests.swift"), "-o", str(binary)], check=True)
            subprocess.run([str(binary)], check=True)

    def test_wired_into_the_steam_start(self):
        dock = (ROOT / "iDeck/Application/SystemCoordinator+Dock.swift").read_text()
        self.assertIn("self.watchSteamGameProcess(folder: gameFolder", dock)
        environment = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()
        self.assertIn("SteamGameProcess.remembered(folder: $0, profileID: sessionProfileID)", environment)


if __name__ == "__main__":
    unittest.main()
