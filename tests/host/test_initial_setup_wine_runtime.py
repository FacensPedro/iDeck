import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class InitialSetupWineRuntimeTests(unittest.TestCase):
    def test_wine_runtime_is_a_separate_required_setup_step(self):
        source = (ROOT / "iDeck/Presentation/Setup/IDeckFirstRunSetupView.swift").read_text()
        self.assertIn("case welcome, localDevVPN, jit, wineRuntime, visualCpp, wineMono, launchers", source)
        self.assertIn("func installWineRuntime()", source)
        self.assertIn("MadeiraRuntime.packages where !MadeiraRuntime.installed(package.id)", source)
        self.assertIn("case .wineRuntime: return wineRuntimeReady", source)
        visual_cpp = source[source.index("private func installVisualCpp()"):source.index("// MARK: - Launchers")]
        self.assertNotIn("MadeiraRuntime.install(package.id)", visual_cpp)

    def test_bundled_runtime_does_not_download_again(self):
        source = (ROOT / "iDeck/Presentation/Setup/IDeckFirstRunSetupView.swift").read_text()
        self.assertIn("MadeiraRuntime.available && MadeiraRuntime.packages.allSatisfy", source)
        self.assertIn("MadeiraRuntime.available", source)


if __name__ == "__main__":
    unittest.main()
