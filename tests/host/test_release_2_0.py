import split_sources  # noqa: F401  (iDeck 3.0 split files)
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(name):
    return (ROOT / "iDeck" / name).read_text()


class Release20Tests(unittest.TestCase):
    def test_achievements_card(self):
        self.assertIn("\"achievements\"", read("GameDetailComponents.swift"))
        self.assertIn("SteamAchievementsCard(appID: steamAppID, showsEmpty: true)", read("Presentation/GameDetails/GameSettingsPage.swift"))

    def test_easy_anti_cheat_and_enigma_do_not_block_installation(self):
        models = read("WindowsLibraryModels.swift")
        self.assertIn("enum AntiCheatPolicy", models)
        self.assertIn("static func isBlocked(title: String", models)
        self.assertIn("static func isBlocked(profileID: String, title: String", models)
        self.assertGreaterEqual(models.count("        false"), 2)
        self.assertNotIn("enum EnigmaCurator", models)
        self.assertNotIn("EnigmaCurator.refresh()", read("MainView.swift"))


    def test_game_language_follows_ideck(self):
        self.assertIn("AppLanguage.chosenCode", read("SwiftSteam/Library/SteamAppInfo.swift"))
        self.assertIn('GameLanguage.locale("ea:" + id, separator: "_")', read("EALibrary.swift"))
        self.assertIn('GameLanguage.locale("epic:" + app, separator: "-")', read("EpicLibrary.swift"))

    def test_stores_in_separate_sections(self):
        page = read("SettingsView.swift").split("var accountsPage")[1].split("private var ubisoftPage")[0]
        self.assertEqual(page.count("Section"), 6)  # five stores and the Rockstar launcher

    def test_i386_farm_key_ignores_the_components_script(self):
        workflow = (ROOT / ".github/workflows/ios.yml").read_text()
        line = next(l for l in workflow.splitlines() if "madeira-i386-farm-" in l)
        self.assertNotIn("build_madeira_components.sh", line)
        self.assertIn("native_fp.outputs.i386", line)

    def test_ccache_wraps_the_windows_compilers(self):
        workflow = (ROOT / ".github/workflows/ios.yml").read_text()
        self.assertIn('echo "CCACHE=1" >> "$GITHUB_ENV"', workflow)
        self.assertIn("ccache --set-config=hash_dir=false", workflow)
        self.assertIn("ideck-ccache-v2-", workflow)
        self.assertLess(workflow.index("Save compiled ARM64EC and iOS LLVM toolchains"),
                        workflow.index("scripts/check_mingw_ccache.sh"))
        self.assertTrue((ROOT / "scripts/check_mingw_ccache.sh").is_file())

    def test_no_multiversus(self):
        self.assertNotIn("multiversus", read("WindowsLibraryModels.swift").lower())
        self.assertNotIn("multiversus", (ROOT / "RELEASE_NOTES.md").read_text().lower())


if __name__ == "__main__":
    unittest.main()
