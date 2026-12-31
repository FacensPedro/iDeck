import pathlib, re, unittest
ROOT = pathlib.Path(__file__).resolve().parents[2]
RECS = (ROOT / "iDeck/GameRecommendations.swift").read_text()
CATALOG = (ROOT / "iDeck/Vendor/Madeira/MadeiraGameCatalog.swift").read_text()


class MadeiraCatalog(unittest.TestCase):
    def test_own_lists_win_over_the_catalog(self):
        body = RECS.split("static func match(", 1)[1].split("static func adopting(", 1)[0]
        self.assertLess(body.index("ownMatch("), body.index("MadeiraGameCatalog.match("))
        self.assertIn("return own\n", body)
        self.assertNotIn("ownListIDs", RECS)

    def test_catalog_types_do_not_collide(self):
        self.assertNotRegex(CATALOG, r"(enum|struct) GameRecommendations?\b")
        self.assertIn("enum MadeiraGameCatalog {", CATALOG)
        self.assertGreater(len(re.findall(r"MadeiraGameRecommendation\(\s*id:", CATALOG)), 200)

    def test_madeira_03030_profiles_are_present(self):
        for profile in ("senren-banka", "aokana", "enshrouded", "dead-island-definitive", "fnaf-remake-maps", "control-resonant", "nfs-underground-2", "dmc-devil-may-cry", "inzoi", "mechwarrior-5-clans", "limbo", "singularity"):
            self.assertIn(f'id: "{profile}"', CATALOG)
        self.assertIn("wrongLines: [String] = []", CATALOG)

    def test_catalog_is_consulted_and_built(self):
        self.assertIn("MadeiraGameCatalog.match(windowsPath:", RECS)
        project = (ROOT / "iDeck.xcodeproj/project.pbxproj").read_text()
        self.assertIn("MadeiraGameCatalog.swift in Sources", project)


if __name__ == "__main__":
    unittest.main()
