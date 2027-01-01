import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class RockstarLauncherStorageTests(unittest.TestCase):
    def test_rockstar_installer_preselects_the_iDeck_c_drive_folder(self):
        system = read("iDeck/SystemCoordinator.swift")
        launch = read("iDeck/Application/SystemCoordinator+Launch.swift")
        prepare = system.split("static func prepareInstaller", 1)[1].split("static func writeRegistry", 1)[0]
        registry = system.split("static func writeRegistry", 1)[1]

        self.assertIn('appendingPathComponent("drive_c", isDirectory: true)', prepare)
        self.assertIn("appendingPathComponent(installFolder, isDirectory: true)", prepare)
        self.assertIn("return writeRegistry(prefix: prefix)", prepare)
        self.assertIn('name: "InstallFolder"', registry)
        self.assertIn(r'"Software\\Rockstar Games\\Launcher"', registry)
        self.assertIn(r'"Software\\Wow6432Node\\Rockstar Games\\Launcher"', registry)

        preflight = launch.split("let prefix = URL(fileURLWithPath: mountPath, isDirectory: true)", 1)[1]
        preflight = preflight.split("if self.prepareVisualCRuntimeIfNeeded", 1)[0]
        self.assertIn('profile?.id == "ideck:store-rockstar"', preflight)
        self.assertIn("RockstarLauncher.prepareInstaller(prefix: prefix)", preflight)

        installer = system.split("func runRockstarInstaller", 1)[1].split("func launchSteamGame", 1)[0]
        self.assertIn('profile.arguments = "/s /f"', installer)

    def test_wine_uses_normal_ios_volume_capacity_when_important_capacity_is_zero(self):
        patch = read("patches/wine-ios-volume-capacity-fallback.patch")
        series = read("patches/series.txt")

        self.assertIn("kCFURLVolumeAvailableCapacityForImportantUsageKey", patch)
        self.assertIn("kCFURLVolumeAvailableCapacityKey", patch)
        self.assertIn("space = important_space > available_space ? important_space : available_space;", patch)
        self.assertIn("if (space <= 0) space = -1;", patch)
        self.assertIn("wine      wine   wine-ios-volume-capacity-fallback.patch", series)


if __name__ == "__main__":
    unittest.main()
