import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = (ROOT / "iDeck/Runtime/UnrealStartupMovies.swift").read_text()


class UnrealEngineSupportTest(unittest.TestCase):
    def test_starter_program_is_skipped_only_for_the_exact_layout(self):
        self.assertIn("project.lowercased() == stem else { return nil }", SOURCE)
        self.assertIn("guard programs.count == 1 else { return nil }", SOURCE)
        launch = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()
        self.assertIn("let binary = bethesdaGame ?? unrealProgram ?? vulkanOrRequested", launch)

    def test_performance_mode_is_optional_and_reaches_both_starts(self):
        self.assertIn("guard UserDefaults.standard.bool(forKey: performanceStorageKey)", SOURCE)
        self.assertIn("UnrealEngine.performanceSwitch(", (ROOT / "iDeck/WindowsEnvironment.swift").read_text())
        dock = (ROOT / "iDeck/Application/SystemCoordinator+Dock.swift").read_text()
        self.assertIn("UnrealEngine.withPerformanceSwitch(", dock)


if __name__ == "__main__":
    unittest.main()
