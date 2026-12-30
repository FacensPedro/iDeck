import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from support import ROOT


class BlockedGamesTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("xcrun"), "Runs on the macOS GitHub Actions host (iOS Build)")
    def test_block_list(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "blocked-games"
            subprocess.run(["xcrun", "swiftc", "-parse-as-library",
                            str(ROOT / "iDeck/Runtime/BlockedGames.swift"),
                            str(ROOT / "tests/host/BlockedGamesTests.swift"), "-o", str(binary)], check=True)
            subprocess.run([str(binary)], check=True)

    def test_every_start_checks_the_list(self):
        launch = (ROOT / "iDeck/Application/SystemCoordinator+Launch.swift").read_text()
        self.assertEqual(launch.count("setWindowsStatus(BlockedGames.message)"), 2)
        self.assertIn("BlockedGames.blocks(program: requestedBinary", (ROOT / "iDeck/WindowsEnvironment.swift").read_text())


if __name__ == "__main__":
    unittest.main()
