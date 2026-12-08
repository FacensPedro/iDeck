import pathlib, unittest
R = pathlib.Path(__file__).resolve().parents[2]
read = lambda p: (R / p).read_text()

class NVSEInstall(unittest.TestCase):
    def test_steam_install_of_new_vegas_installs_nvse(self):
        steam = read("iDeck/SteamManager.swift")
        self.assertIn("Int(appID) == GameRecommendations.falloutNewVegasAppID", steam)
        self.assertIn("NVSEInstaller.installIfNeeded(gameFolder: folder)", steam)

    def test_installer_reads_the_release_and_opens_the_7z_on_device(self):
        src = read("iDeck/NVSEInstaller.swift")
        self.assertIn("api.github.com/repos/xNVSE/NVSE/releases/latest", src)
        self.assertIn("ideck_7z_extract_all", src)
        self.assertIn('.hasSuffix(".pdb")', src)
        self.assertIn('"nvse_loader.exe"', src)

    def test_game_starts_with_nvse_through_appinit_not_a_second_process(self):
        src = read("iDeck/NVSEInstaller.swift")
        self.assertIn("AppInit_DLLs", src)
        self.assertIn("nvse_steam_loader.dll", src)
        self.assertIn("hookValues(enabled: wanted)", src)
        self.assertIn("NVSEInstaller.prepareLaunch(", read("iDeck/Application/SystemCoordinator+Dock.swift"))

    def test_file_is_in_the_project(self):
        self.assertIn("NVSEInstaller.swift in Sources", read("iDeck.xcodeproj/project.pbxproj"))

if __name__ == "__main__":
    unittest.main()
