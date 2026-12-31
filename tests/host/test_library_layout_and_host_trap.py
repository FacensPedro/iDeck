"""Library layout fixes and the runtime-raised illegal instruction."""
import split_sources  # noqa: F401  (iDeck 3.0 split files)
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VIEW = (ROOT / "iDeck/MainView.swift").read_text()
COORDINATOR = (ROOT / "iDeck/SystemCoordinator.swift").read_text()
ENVIRONMENT = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()


class LibraryLayoutTests(unittest.TestCase):
    def test_card_titles_are_centered(self):
        start = VIEW.index("    func cardTitle(_ title: String)")
        card = VIEW[start:VIEW.index("\n    }\n", start)]
        self.assertIn(".multilineTextAlignment(.center)", card)
        self.assertIn(".frame(maxWidth: .infinity, alignment: .center)", card)
        self.assertNotIn("topLeading", card)


class HostTrapTests(unittest.TestCase):
    def test_runtime_trap_does_not_turn_avx_on(self):
        self.assertIn("enum IllegalInstructionOrigin", ENVIRONMENT)
        self.assertIn("static let guestBase: UInt64 = 0x70_0000_0000", ENVIRONMENT)
        self.assertIn('"Unhandled exception code c000001d"', ENVIRONMENT)
        host = COORDINATOR.index("let hostTrap = outcome.ntstatus == 0xC000001D")
        avx = COORDINATOR.index("let guestAVXFailure = ntstatus == 0xC000001D && !hostTrap")
        self.assertLess(host, avx)
        self.assertIn("AutomaticCompatibilityFixes.guestAVX", COORDINATOR)
        self.assertIn("newlyEnabledAutomaticFix == AutomaticCompatibilityFixes.guestAVX", COORDINATOR)
        self.assertNotIn("AVXAuto.enable(endedGame)", COORDINATOR)

    def test_origin_is_read_before_the_log_offset_is_cleared(self):
        read = COORDINATOR.index("IllegalInstructionOrigin.isHost(logURL: Self.wineLogURL, since: wineLogStartOffset)")
        self.assertLess(read, COORDINATOR.index("wineLogStartOffset = nil", read))



class BottomNavigationTests(unittest.TestCase):
    def test_sidebar_is_replaced_by_a_liquid_glass_bottom_bar(self):
        main = (ROOT / "iDeck/MainView.swift").read_text()
        navigation = (ROOT / "iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift").read_text()
        self.assertIn('.safeAreaInset(edge: .bottom', main)
        self.assertIn('bottomNavigationBar', main)
        self.assertIn('enum WorkspaceTab', navigation)
        self.assertIn('tr("Library")', navigation)
        self.assertIn('tr("Stores")', navigation)
        self.assertIn('tr("Settings")', navigation)
        self.assertIn('glassEffect(.regular, in: Capsule())', navigation)
        self.assertNotIn('Image("iDeckLogo")', navigation)
        self.assertNotIn('sidebarRow', navigation)
        self.assertNotIn('UpdatesPage', (ROOT / "iDeck/Presentation/Settings/SettingsView+General.swift").read_text())

    def test_store_selection_is_grouped_inside_the_stores_tab(self):
        navigation = (ROOT / "iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift").read_text()
        self.assertIn('[GameStore.steam, .gog, .epic, .ea, .ubisoft, .xbox]', navigation)
        self.assertIn('var storesPage: some View', navigation)


if __name__ == "__main__":
    unittest.main()
