import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class XeniOSNativeJITTests(unittest.TestCase):
    def test_xbox_360_has_no_windows_xenia_fallback(self):
        emulators = (ROOT / "iDeck/Runtime/Consoles/ConsoleEmulators.swift").read_text()
        launch = (ROOT / "iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift").read_text()
        self.assertNotIn("xenia-canary/xenia-canary-releases", emulators)
        self.assertIn('name: "XeniOS"', emulators)
        self.assertIn("guard XeniOSCore.available else", launch)
        self.assertIn("XeniOSCore.start(game.launchURL)", launch)
        core = (ROOT / "iDeck/Runtime/Consoles/ConsoleLaunch.swift").read_text()
        self.assertIn("guard ideck_process_has_jit_permission() || JailbreakEnvironment.providesJIT", core)
        self.assertIn("ensureJITForNativeRuntimeLaunch", launch)

    def test_native_console_jit_uses_process_permission_not_wine_pool(self):
        jit = (ROOT / "iDeck/Application/SystemCoordinator+JIT.swift").read_text()
        start = jit.index("func ensureJITForNativeRuntimeLaunch")
        end = jit.index("func ensureJITForGameLaunch", start)
        method = jit[start:end]
        self.assertIn("ideck_process_has_jit_permission()", method)
        self.assertIn("JailbreakEnvironment.providesJIT", method)
        self.assertIn("requestStikDebugJIT()", method)
        self.assertNotIn("MadeiraWinePool.prepare()", method)

    def test_wow64_cache_requires_a_complete_pe_farm(self):
        build = (ROOT / "scripts/build_madeira_components.sh").read_text()
        self.assertIn("I386_CACHE_VALID=1", build)
        for dll in ("ntdll.dll", "kernel32.dll", "kernelbase.dll", "user32.dll",
                    "advapi32.dll", "gdi32.dll", "d3d11.dll", "dxgi.dll",
                    "d3d9.dll", "ws2_32.dll"):
            self.assertIn(dll, build)
        self.assertIn('== "MZ"', build)


if __name__ == "__main__":
    unittest.main()
