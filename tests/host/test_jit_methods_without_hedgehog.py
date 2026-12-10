import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class JITMethodsTests(unittest.TestCase):
    def setUp(self):
        self.menu = (ROOT / "iDeck/Presentation/Settings/JITSetup.swift").read_text()
        self.plist = plistlib.loads((ROOT / "iDeck/Info.plist").read_bytes())

    def test_hedgehog_is_gone_but_stored_choice_migrates(self):
        self.assertNotIn("case hedgehog", self.menu)
        self.assertNotIn("hedgehog", self.plist["LSApplicationQueriesSchemes"])
        self.assertIn("migrateStoredChoice", self.menu)

    def test_automatic_prefers_stikdebug_then_built_in(self):
        resolved = self.menu[self.menu.index("var resolved: JITMethod {"):self.menu.index("static var automaticDescription")]
        self.assertLess(resolved.index("return .stikDebug"), resolved.index("return .builtIn"))


if __name__ == "__main__":
    unittest.main()
