"""3.3: EA's and Ubisoft's DRM under Wine, as SteamOS/Proton and DroidDeck give it."""
import unittest

from support import ROOT, repo_text


class EASteamCopies(unittest.TestCase):
    def test_bridge_prepares_the_ea_session_and_link_handlers(self):
        bridge = repo_text("iDeck/Stores/EA/EASteamBridge.swift")
        self.assertIn('static let schemes = ["steam2ea", "link2ea"]', bridge)
        self.assertIn("try await library.prepareLaunch(record: record)", bridge)
        self.assertIn('"\\\\shell\\\\open\\\\command"', bridge)
        self.assertIn("removeHandlers()", bridge)
        launch = repo_text("iDeck/Stores/EA/EALibrary+Launch.swift")
        self.assertIn("func prepareLaunch(record: EAInstalledGame, nvidiaGPU nvidia: Bool = false, avx: Bool = false) async throws", launch)
        dock = repo_text("iDeck/Application/SystemCoordinator+Dock.swift")
        self.assertIn("await EASteamBridge.prepare(steamAppID: game.appID, gameFolder: gameFolder)", dock)
        self.assertLess(dock.index("await EASteamBridge.prepare"), dock.index("DockInstallers.prepare(dockGame"))
        self.assertEqual(repo_text("iDeck.xcodeproj/project.pbxproj").count("EASteamBridge.swift"), 6)


class UbisoftConnect(unittest.TestCase):
    def test_uninstall_entry_and_composition_off(self):
        setup = repo_text("iDeck/Stores/Ubisoft/UbisoftConnectSetup.swift")
        self.assertIn('"Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Uplay"', setup)
        self.assertIn('name: "dcomp", data: .string("")', setup)
        self.assertIn('"UplayWebCore.exe"', setup)
        self.assertIn('"uplay_r1_loader", "upc_r2_loader"', setup)
        sheet = repo_text("iDeck/Presentation/GameDetails/UbisoftGameDetailsSheet.swift")
        self.assertIn("UbisoftConnectSetup.apply()", sheet)
        self.assertIn("UbisoftConnectSetup.apply()", repo_text("iDeck/Application/SystemCoordinator+Dock.swift"))
        self.assertEqual(repo_text("iDeck.xcodeproj/project.pbxproj").count("UbisoftConnectSetup.swift"), 6)


if __name__ == "__main__":
    unittest.main()
