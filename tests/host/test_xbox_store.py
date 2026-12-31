import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class XboxStoreTests(unittest.TestCase):
    def test_tab_lists_games_and_keeps_only_the_refresh_token(self):
        source = read("iDeck/Stores/Xbox/XboxStore.swift")
        self.assertIn("XboxKeychain.save(value.refresh_token)", source)
        self.assertNotIn("UserDefaults", source)
        self.assertIn("XboxStoreView()", read("iDeck/Presentation/Library/WindowsWorkspaceView+Shelves.swift"))
        self.assertIn("XboxStore.swift in Sources", read("iDeck.xcodeproj/project.pbxproj"))

    def test_uses_apples_symbol_as_the_icon(self):
        shelves = read("iDeck/Presentation/Library/WindowsWorkspaceView+Shelves.swift")
        self.assertIn('case .xbox: return "xbox.logo"', shelves)


if __name__ == "__main__":
    unittest.main()
