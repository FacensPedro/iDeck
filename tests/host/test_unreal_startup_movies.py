import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = (ROOT / "iDeck/Runtime/UnrealStartupMovies.swift").read_text()
ENV = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()


class UnrealStartupMoviesTests(unittest.TestCase):
    def test_spyro_start_up_movies_are_cleared_in_the_profile_game_ini(self):
        self.assertIn("steamAppIDs: Set<UInt32> = [996580]", SRC)
        self.assertIn('"!StartupMovies=ClearArray"', SRC)
        self.assertIn("AppData/Local/\\(project)/Saved/Config/WindowsNoEditor", SRC)
        self.assertIn("if existing.contains(section) && existing.contains(lines[0]) { return nil }", SRC)

    def test_called_before_every_steam_launch(self):
        self.assertIn("UnrealStartupMovies.ensure(steamAppID: steamAppID, installFolder: steamInstallDirectory, prefix: MadeiraDock.prefix)", ENV)


class SetAsideTests(unittest.TestCase):
    def test_videos_are_set_aside_into_a_folder(self):
        import pathlib
        text = (pathlib.Path(__file__).resolve().parents[2] / "iDeck/Runtime/UnrealStartupMovies.swift").read_text()
        for needle in ('"mp4"', '"bk2"', "_skipped_by_ideck", "setAsideMovies(installFolder: installFolder, project: project)",
                       "video(s) set aside"):
            self.assertIn(needle, text)


class ScreenEffectsTests(unittest.TestCase):
    def test_block_producing_effects_are_turned_off_in_engine_ini(self):
        for needle in ('"[SystemSettings]"', '"r.TiledDeferredShading=0"', '"r.BloomQuality=0"',
                       '("Engine.ini", mergedEngine,'):
            self.assertIn(needle, SRC)


class DockPathTests(unittest.TestCase):
    def test_dock_start_writes_game_ini(self):
        import pathlib
        dock = (pathlib.Path(__file__).resolve().parents[2] / "iDeck/Application/SystemCoordinator+Dock.swift").read_text()
        self.assertIn("UnrealStartupMovies.ensure(steamAppID: game.appID, installFolder: gameFolder", dock)


if __name__ == "__main__":
    unittest.main()
