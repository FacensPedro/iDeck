import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class UnrealRenderSwitch(unittest.TestCase):
    def test_both_starts_pass_the_effects_on_the_command_line(self):
        movies = (ROOT / "iDeck/Runtime/UnrealStartupMovies.swift").read_text()
        self.assertIn('"-ini:Engine:"', movies)
        self.assertIn('"r.DepthOfFieldQuality=0"', movies)
        dock = (ROOT / "iDeck/Application/SystemCoordinator+Dock.swift").read_text()
        self.assertIn("UnrealStartupMovies.withRenderSwitch(", dock)
        direct = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()
        self.assertIn("launchArguments.append(UnrealStartupMovies.iniSwitch)", direct)

    def test_retired_settings_are_removed_and_not_passed(self):
        movies = (ROOT / "iDeck/Runtime/UnrealStartupMovies.swift").read_text()
        render = movies[movies.index("static let renderLines"):movies.index("static let retiredLines")]
        for line in ('"r.PostProcessAAQuality=0"', '"r.ShadowQuality=1"'):
            self.assertNotIn(line, render)
            self.assertIn(line, movies)
        self.assertIn('"r.SSS.Scale=0"', render)


if __name__ == "__main__":
    unittest.main()
