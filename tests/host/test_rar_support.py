import pathlib, unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class RarSupportTests(unittest.TestCase):
    def test_rar_is_routed_to_unrar(self):
        archive = (ROOT / "iDeck/Runtime/Consoles/GameArchive.swift").read_text()
        self.assertIn("ideck_rar_extract_all", archive)
        self.assertNotIn("Failure.rar", archive)
        self.assertIn('#import "SteamLZMA/RarExtract.h"', (ROOT / "iDeck/iDeck-Bridging-Header.h").read_text())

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

    def test_xenia_uses_ideck_pad(self):
        patch = (ROOT / "patches/xenia/xenia-ideck-pad.patch").read_text()
        for needle in ("xenia_embed_set_pad", "xenia_embed_use_external_pad", "ios_touch_overlay"):
            self.assertIn(needle, patch)
        launch = (ROOT / "iDeck/Runtime/Consoles/ConsoleLaunch.swift").read_text()
        self.assertIn('dlsym(handle, "xenia_embed_set_pad")', launch)
        self.assertIn("VirtualPadState.shared.sink", launch)


if __name__ == "__main__":
    unittest.main()
