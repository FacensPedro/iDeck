import pathlib, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class RarSupportTests(unittest.TestCase):
    def test_unrar_sources_are_built_with_rardll(self):
        project = (ROOT / "iDeck.xcodeproj/project.pbxproj").read_text()
        for name in ("RarExtract.cpp", "unpack.cpp", "dll.cpp", "extract.cpp", "threadpool.cpp"):
            self.assertIn(f"{name} in Sources", project, name)
        self.assertIn("-DRARDLL", project)
        self.assertTrue((ROOT / "iDeck/ThirdParty/unrar/license.txt").exists())

    def test_wrapper_checks_paths_and_solid(self):
        text = (ROOT / "iDeck/SteamLZMA/RarExtract.cpp").read_text()
        for needle in ("unsafe path", "ROADF_SOLID", "RHDF_ENCRYPTED", "UCM_NEEDPASSWORD"):
            self.assertIn(needle, text)


if __name__ == "__main__":
    unittest.main()
