import pathlib, unittest
ROOT = pathlib.Path(__file__).resolve().parents[2]
GECKO = (ROOT / "iDeck/NativeRuntime/WineGeckoRuntime.swift").read_text()
REGISTRY = (ROOT / "iDeck/Runtime/VisualCRuntimeRegistry.swift").read_text()


class GeckoButtonAndLegacyKeys(unittest.TestCase):
    def test_metered_network_only_when_asked(self):
        self.assertIn("settings.allowsExpensiveNetworkAccess = userRequested", GECKO)
        self.assertIn("userRequested: Bool = false", GECKO)

    def test_legacy_keys_need_the_legacy_runtimes(self):
        self.assertIn("VisualCRuntimeLegacy.installed(documents: documents) { wanted += legacyValues }", REGISTRY)
        for release in ("10.0", "11.0", "12.0"):
            self.assertIn(release + "\\\\VC", REGISTRY)


if __name__ == "__main__":
    unittest.main()
