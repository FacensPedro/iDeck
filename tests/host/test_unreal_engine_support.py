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

    def test_unreal_performance_mode_is_removed(self):
        self.assertNotIn("performanceStorageKey", SOURCE)
        self.assertNotIn("performanceSwitch", SOURCE)
        launch = (ROOT / "iDeck/WindowsEnvironment.swift").read_text()
        self.assertNotIn("UnrealEngine.performanceSwitch", launch)
        dock = (ROOT / "iDeck/Application/SystemCoordinator+Dock.swift").read_text()
        self.assertNotIn("UnrealEngine.withPerformanceSwitch", dock)
        settings = (ROOT / "iDeck/Presentation/Settings/SettingsView+System.swift").read_text()
        self.assertNotIn('settingsSection(title: "Unreal Engine 4 / 5")', settings)
        self.assertNotIn("unrealPerformance", (ROOT / "iDeck/SettingsView.swift").read_text())


if __name__ == "__main__":
    unittest.main()
