import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAUNCHER = (ROOT / "iDeck/Runtime/Consoles/ConsoleLaunch.swift").read_text()


class DukeXCoreTests(unittest.TestCase):
    def test_original_xbox_runs_on_the_native_core_never_under_wine(self):
        sidebar = (ROOT / "iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift").read_text()
        start = sidebar.index("func launchConsoleGame")
        launch = sidebar[start:sidebar.index("struct ConsoleGameDetailsSheet", start)]
        self.assertIn("DukeXCore.start(game.launchURL)", launch)
        self.assertIn("ensureJITForNativeRuntimeLaunch(start)", launch)
        self.assertNotIn("launchWindowsProgram", launch)
        emulators = (ROOT / "iDeck/Runtime/Consoles/ConsoleEmulators.swift").read_text()
        self.assertIn('name: "DukeX"', emulators)
        self.assertNotIn("xemu.exe", emulators)

    def test_only_the_emulation_core_of_dukex_is_used(self):
        for symbol in ("xemu_ios_main", "xemu_ios_set_external_metal_layer", "xemu_ios_request_shutdown"):
            self.assertIn(f'"{symbol}"', LAUNCHER)
        self.assertIn("show_menubar = false", LAUNCHER)
        self.assertIn("show_welcome = false", LAUNCHER)
        self.assertIn('"XEMU_IOS_VK_SWAPCHAIN": "1"', LAUNCHER)

    def test_the_core_detaches_the_debugger_as_dukexs_own_app_does(self):
        self.assertNotIn('"XEMU_IOS_UNIVERSAL_JIT_DETACH": "0"', LAUNCHER)
        self.assertIn('unsetenv("XEMU_IOS_UNIVERSAL_JIT_DETACH")', LAUNCHER)

    def test_core_is_started_once_with_jit_and_returns_ideck_its_state(self):
        core = LAUNCHER[LAUNCHER.index("enum DukeXCore"):LAUNCHER.index("private final class DukeXMetalView")]
        self.assertIn("guard SystemCoordinator.nativeCoreCanStart()", core)
        self.assertIn("guard !started", core)
        self.assertIn("RunLoop.main.perform(inModes: [.common])", core)
        self.assertEqual(len(re.findall(r"sigaction\(number,", core)), 2)

    def test_core_build_gives_the_configuration_generator_its_module(self):
        workflow = (ROOT / ".github/workflows/dukex.yml").read_text()
        self.assertIn("pip\" install --quiet pyyaml", workflow)
        self.assertIn("workflow_call:", workflow)
        self.assertIn("name: dukex-core", workflow)
        # SDL built for iOS, not DukeX's fallback, which configured it for macOS.
        self.assertIn("'sdl3[core,vulkan]'", workflow)

    def test_the_ipa_carries_the_core_what_it_links_and_its_license(self):
        workflow = (ROOT / ".github/workflows/ios.yml").read_text()
        self.assertIn("uses: ./.github/workflows/dukex.yml", workflow)
        self.assertIn("IDECK_DUKEX_CORE_DIR:", workflow)
        script = (ROOT / "scripts/build_ipa.sh").read_text()
        for item in ("libxemu-ios-core.dylib", "libslirp.0.dylib", "MoltenVK.framework",
                     "DukeX-LICENSE.txt", "DukeX-SOURCE.txt"):
            self.assertIn(item, script)


if __name__ == "__main__":
    unittest.main()
