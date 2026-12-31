import unittest

from support import repo_text

VIEW = repo_text("iDeck/MainView.swift")


class GamePageCoverTests(unittest.TestCase):
    def test_cover_is_a_backdrop_that_does_nothing(self):
        page = VIEW.split("func gamePage(_ item: ShelfItem) -> some View {", 1)[1].split("var shelfBackdrop", 1)[0]
        self.assertNotIn("onTapGesture", page)
        self.assertNotIn("onLongPressGesture", page)
        self.assertNotIn("gameHero(item)", page)
        backdrop = VIEW.split("var shelfBackdrop: some View {", 1)[1].split("\n    }\n", 1)[0]
        self.assertIn(".allowsHitTesting(false)", backdrop)
        # 3.3.1: no cover behind the library; plain black.
        self.assertIn("Color.black", backdrop)
        self.assertNotIn(".blur(", backdrop)
        self.assertIn("bottomNavigationBar", VIEW)
        self.assertIn(".safeAreaInset(edge: .bottom", VIEW)
        self.assertNotIn("sidebarRow", VIEW)
        self.assertNotIn("launchFromCover", VIEW)

    def test_game_tile_opens_details_with_launch(self):
        self.assertIn("if case .store = item {} else if wasSelected {", VIEW)
        self.assertIn("DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openSettings(item) }", VIEW)
        self.assertIn("coordinator: coordinator) { game in launchSteamGame(game) }", VIEW)
        self.assertIn("coordinator.launchWindowsProgram(at: executableURL, profile: profile)", VIEW)


class StoreDetailsLaunchTests(unittest.TestCase):
    def test_store_details_show_launch_when_installed(self):
        actions = VIEW.split("@ViewBuilder var actions: some View {", 1)[1].split("/// GOG game page.", 1)[0]
        installed = actions.split("} else if installed {", 1)[1].split("} else if canInstall {", 1)[0]
        self.assertIn("onLaunch()", installed)
        self.assertIn('Label(tr("Launch"), systemImage: "play.fill")', installed)


class EAShelfTests(unittest.TestCase):
    def test_ea_games_join_the_shelf(self):
        self.assertIn("case ea(String)", VIEW)
        self.assertIn("+ eaShelfIDs.map { .ea($0) }", VIEW)
        self.assertIn("StoreProviders.of(.ea).installedOrDownloadingIDs", VIEW)
        self.assertIn("selectedEAGame = eaLibrary.game(id)", VIEW)


if __name__ == "__main__":
    unittest.main()
