import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class HedgehogHandoffTests(unittest.TestCase):
    def setUp(self):
        self.helper = (ROOT / "iDeck/MadeiraJIT/StikJITHelper.swift").read_text()
        self.plist = plistlib.loads((ROOT / "iDeck/Info.plist").read_bytes())

    def test_hedgehog_is_preferred_and_can_be_detected(self):
        self.assertIn('static let jitSchemes = ["hedgehog", "stikdebug", "stikjit"]', self.helper)
        for scheme in ("hedgehog", "stikdebug", "stikjit"):
            self.assertIn(scheme, self.plist["LSApplicationQueriesSchemes"])

    def test_hedgehog_can_return_to_ideck(self):
        self.assertIn('URLQueryItem(name: "callback", value: "ideck")', self.helper)
        schemes = [s for kind in self.plist["CFBundleURLTypes"] for s in kind["CFBundleURLSchemes"]]
        self.assertIn("ideck", schemes)


if __name__ == "__main__":
    unittest.main()
