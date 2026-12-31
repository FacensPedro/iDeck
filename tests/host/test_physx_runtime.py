import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class PhysXRuntimeTests(unittest.TestCase):
    def test_nvidia_downloads_are_pinned_and_checked(self):
        source = read("iDeck/PhysXRuntime.swift")
        self.assertEqual(len(re.findall(r'sha256: "[0-9a-f]{64}"', source)), 2)
        for url in re.findall(r'URL\(string: "([^"]+)"\)', source):
            self.assertTrue(url.startswith("https://us.download.nvidia.com/"), url)
        self.assertIn("sum == package.sha256", source)

    def test_installed_only_when_asked_in_settings(self):
        self.assertIn("coordinator.pendingPhysXInstall = true",
                      read("iDeck/Presentation/Settings/SettingsView+System.swift"))
        self.assertIn("coordinator.runPhysXInstaller()", read("iDeck/MainView.swift"))
        self.assertIn("PhysXRuntime.swift in Sources", read("iDeck.xcodeproj/project.pbxproj"))


if __name__ == "__main__":
    unittest.main()
