import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class CloudGameUninstallTests(unittest.TestCase):
    def test_external_game_deletion_requires_the_ideck_games_path(self):
        source = (ROOT / "iDeck/SteamInstall.swift").read_text()
        self.assertIn("static func isExternalInstall(at local: URL)", source)
        self.assertIn('components[gamesIndex + 2] == local.lastPathComponent', source)
        self.assertIn("try fm.removeItem(at: target)", source)
        self.assertIn("try fm.removeItem(at: local)", source)

    def test_steam_keeps_its_install_record_when_provider_deletion_fails(self):
        source = (ROOT / "iDeck/SteamManager.swift").read_text()
        self.assertIn("guard SteamInstallFiles.delete(appID:", source)
        self.assertIn("The game files could not be deleted from the selected storage location.", source)

    def test_gog_detects_external_link_before_resolving_it(self):
        source = (ROOT / "iDeck/Stores/GOG/GOGLibraryModel.swift").read_text()
        start = source.index("func uninstall(_ gameID: Int, prefixPath: URL)")
        end = source.index("/// Wide artwork", start)
        body = source[start:end]
        self.assertIn("ExternalInstallLink.isSymbolicLink(at: localFolder)", body)
        self.assertIn("ExternalInstallLink.remove(at: localFolder)", body)

    def test_legacy_icloud_bookmark_is_migrated_without_deleting_its_files(self):
        source = (ROOT / "iDeck/ExternalDrives.swift").read_text()
        self.assertIn('list[index].cloudProvider == "icloud"', source)
        self.assertIn("list[index].cloudProvider = nil", source)


if __name__ == "__main__":
    unittest.main()
