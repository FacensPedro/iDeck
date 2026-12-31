import split_sources  # noqa: F401  (iDeck 3.0 split files)
import unittest
from pathlib import Path

VIEW = (Path(__file__).resolve().parents[2] / "iDeck/MainView.swift").read_text()


class SetupTests(unittest.TestCase):
    def test_steps(self):
        self.assertIn("case welcome, localDevVPN, jit, wineRuntime, visualCpp, wineMono, launchers", VIEW)
        self.assertIn("func installWineRuntime()", VIEW)
        self.assertIn("case .wineRuntime: return wineRuntimeReady", VIEW)
        self.assertNotIn('statusRow("x64 Wine environment"', VIEW)

    def test_visual_cpp_installs_everything(self):
        block = VIEW[VIEW.index("func installVisualCpp()"):VIEW.index("// MARK: - Launchers")]
        self.assertIn("VisualCRuntimeBootstrap.download(in: MadeiraDock.prefix)", block)
        self.assertIn("VisualCRuntimeLegacy.installAll(documents: docs)", block)
        self.assertIn("coordinator.openMadeiraWorkspace()", block)
        self.assertNotIn("MadeiraRuntime.install(package.id)", block)

    def test_wine_mono_step(self):
        self.assertIn("wineMono.install()", VIEW)
        self.assertIn("(current == .wineMono && !wineMono.installed)", VIEW)

    def test_design(self):
        # 0.4.1, as Madeira's setup: a welcome page and "Step N of M" instead of a stepper.
        self.assertNotIn("private func stepper(", VIEW)
        self.assertIn("var welcomeStep: some View", VIEW)
        self.assertIn('Label("Get started"', VIEW)
        self.assertIn("private func stepHeader(_ item: Step, _ subtitle: String) -> some View", VIEW)
        self.assertNotIn('Picker("Setup step", selection: $step)', VIEW)


if __name__ == "__main__":
    unittest.main()
