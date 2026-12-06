import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class HedgehogHandoffTests(unittest.TestCase):
    def setUp(self):
        self.helper = (ROOT / "iDeck/MadeiraJIT/StikJITHelper.swift").read_text()
        self.plist = plistlib.loads((ROOT / "iDeck/Info.plist").read_bytes())

    def test_hedgehog_is_a_method_of_its_own_and_can_be_detected(self):
        menu = (ROOT / "iDeck/Presentation/Settings/JITSetup.swift").read_text()
        self.assertIn('case .hedgehog: return ["hedgehog"]', menu)
        self.assertIn('case .stikDebug: return ["stikdebug", "stikjit"]', menu)
        self.assertIn("static var jitSchemes: [String] { JITMethod.current.schemes }", self.helper)
        for scheme in ("hedgehog", "stikdebug", "stikjit", "localdevvpn"):
            self.assertIn(scheme, self.plist["LSApplicationQueriesSchemes"])

    def test_automatic_prefers_hedgehog_then_stikdebug_then_built_in(self):
        menu = (ROOT / "iDeck/Presentation/Settings/JITSetup.swift").read_text()
        resolved = menu[menu.index("var resolved: JITMethod {"):menu.index("static var automaticDescription")]
        order = [resolved.index(x) for x in ("return .hedgehog", "return .stikDebug", "return .builtIn")]
        self.assertEqual(order, sorted(order))

    def test_the_new_file_is_compiled(self):
        project = (ROOT / "iDeck.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(project.count("JITSetup.swift in Sources"), 2)

    def test_hedgehog_can_return_to_ideck(self):
        self.assertIn('URLQueryItem(name: "callback", value: "ideck")', self.helper)
        schemes = [s for kind in self.plist["CFBundleURLTypes"] for s in kind["CFBundleURLSchemes"]]
        self.assertIn("ideck", schemes)


if __name__ == "__main__":
    unittest.main()
