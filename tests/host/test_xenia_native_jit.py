import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class XeniaNativeJITTests(unittest.TestCase):
    def test_xbox_360_has_no_windows_xenia_fallback(self):
        emulators = (ROOT / "iDeck/Runtime/Consoles/ConsoleEmulators.swift").read_text()
        launch = (ROOT / "iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift").read_text()
        self.assertNotIn("xenia-canary/xenia-canary-releases", emulators)
        self.assertIn('name: "Xenia"', emulators)
        self.assertIn("XeniaCore.available", launch)
        self.assertIn("guard XeniaCore.available else", launch)
        self.assertIn("XeniaCore.start(game.launchURL)", launch)
        core = (ROOT / "iDeck/Runtime/Consoles/ConsoleLaunch.swift").read_text()
        self.assertIn("guard SystemCoordinator.nativeCoreCanStart()", core)
        self.assertIn("ensureJITForNativeRuntimeLaunch", launch)

    def test_native_console_jit_needs_a_live_debugger_not_the_wine_pool(self):
        jit = (ROOT / "iDeck/Application/SystemCoordinator+JIT.swift").read_text()
        start = jit.index("func ensureJITForNativeRuntimeLaunch")
        end = jit.index("func ensureJITForGameLaunch", start)
        method = jit[start:end]
        self.assertIn("ideck_process_has_jit_permission() && isDebuggerAttached()", method)
        self.assertIn("JailbreakEnvironment.providesJIT", method)
        self.assertIn("requestStikDebugJIT()", method)
        self.assertNotIn("MadeiraWinePool.prepare()", method)
        # The early Wine pool ends by detaching the debugger a console core needs.
        self.assertIn("!wineReady && !self.nativeCoreOwnsDebugger", jit)

    def test_xenia_core_starts_without_its_own_jit_wait_or_library(self):
        patch = (ROOT / "patches/xenia/xenia-embed.patch").read_text()
        removed = [line[1:].strip() for line in patch.splitlines() if line.startswith("-")]
        added = [line[1:].strip() for line in patch.splitlines() if line.startswith("+")]
        for gate in ("[self startJITPoll];", "if (!self.jitAcquired) {",
                     "if ([self noteJITTurnedOff]) {", "[self runAppearanceTasks];"):
            self.assertIn(gate, removed)
        self.assertIn("self.launcherOverlayView.hidden = YES;", added)
        self.assertIn("if (xe_ios_embed_failure_shown) {", added)

    def test_ipa_build_requires_the_native_xenia_core(self):
        build = (ROOT / "scripts/build_ipa.sh").read_text()
        workflow = (ROOT / ".github/workflows/ios.yml").read_text()
        xenia_workflow = (ROOT / ".github/workflows/xenia.yml").read_text()
        self.assertIn('IDECK_XENIA_CORE_DIR', build)
        self.assertIn('required xenia-ideck release is unavailable', build)
        self.assertIn('XeniaCore.framework binary is missing', build)
        self.assertNotIn('Xbox 360 games use Xenia under Wine', build)
        self.assertIn('uses: ./.github/workflows/xenia.yml', workflow)
        self.assertIn('needs: [xenia]', workflow)
        self.assertIn('name: Download Xenia native core', workflow)
        self.assertIn('workflow_call:', xenia_workflow)
        self.assertIn('name: xenia-core', xenia_workflow)
        self.assertIn('if: ${{ inputs.publish_release }}', xenia_workflow)

    def test_xenia_slang_download_is_cached_and_retried(self):
        workflow = (ROOT / ".github/workflows/xenia.yml").read_text()
        self.assertIn("SLANG_VERSION: 2026.8", workflow)
        self.assertIn("path: xenia/.slang", workflow)
        self.assertIn("xenia-slang-v1-", workflow)
        self.assertIn("curl --fail --location --silent --show-error", workflow)
        self.assertIn("--retry 10 --retry-all-errors --retry-delay 5 --retry-max-time 900", workflow)
        self.assertIn("--connect-timeout 30 --max-time 900", workflow)
        self.assertIn("unzip -tq", workflow)
        self.assertIn("does not contain bin/slangc", workflow)
        self.assertIn('test -x "$slangc"', workflow)
        self.assertNotIn('"$slangc" --version', workflow)
        self.assertIn("./xenia-build.py slang", workflow)

    def test_xenia_core_is_reused_until_its_inputs_change(self):
        workflow = (ROOT / ".github/workflows/xenia.yml").read_text()
        key = next(line for line in workflow.splitlines() if "key: xenia-core-v1-" in line)
        for part in ("steps.xcode.outputs.build", "env.XENIA_COMMIT", "env.SLANG_VERSION",
                     "ideck/patches/xenia/**", "ideck/.github/workflows/xenia.yml"):
            self.assertIn(part, key)
        build = workflow[workflow.index("- name: Build XeniaCore.framework"):]
        self.assertIn("steps.core.outputs.cache-hit != 'true'", build.split("run:")[0])
        self.assertLess(workflow.index("test -s out/XeniaCore.framework/XeniaCore"),
                        workflow.index("uses: actions/cache/save@v5"))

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
