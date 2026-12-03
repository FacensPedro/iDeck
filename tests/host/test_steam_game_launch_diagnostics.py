import split_sources  # noqa: F401  (iDeck 3.0 split files)
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
STEAM = (ROOT / "iDeck/SteamManager.swift").read_text(encoding="utf-8")
GAME = (ROOT / "iDeck/GameSessionView.swift").read_text(encoding="utf-8")
COORDINATOR = (ROOT / "iDeck/SystemCoordinator.swift").read_text(encoding="utf-8")

class SteamWebSocketBackpressureTests(unittest.TestCase):
    def test_wine_process_must_match_requested_game(self):
        self.assertIn("activeSteamGameID == game.appID", COORDINATOR)
        self.assertIn("activeSteamPrefix == standardizedPrefix", COORDINATOR)
        self.assertIn("pendingSteamGameID == game.appID", COORDINATOR)
        self.assertIn("let running = success == 0 && ideck_wineprocess_running()", COORDINATOR)
        self.assertIn("func refreshWindowsSessionHealth()", COORDINATOR)
        self.assertIn("coordinator.refreshWindowsSessionHealth()", GAME)

    def test_metal_surface_required_before_wine_launch(self):
        coordinator = COORDINATOR
        renderer = (ROOT / "iDeck/NativeRuntime/WindowsRendererView.swift").read_text(encoding="utf-8")
        main = (ROOT / "iDeck/MainView.swift").read_text(encoding="utf-8")
        self.assertIn('withPreparedMetalDisplay(expectedStatus: "Launching Steam game...")', coordinator)
        self.assertIn('withPreparedMetalDisplay(expectedStatus: "Launching Steam client...")', coordinator)
        self.assertIn('coordinator.windowsStatus == "Launching Steam client..."',
                      (ROOT / "iDeck/MainView.swift").read_text(encoding="utf-8"))
        self.assertIn('withPreparedMetalDisplay(expectedStatus: "Launching Windows app...")', coordinator)
        self.assertIn("WindowsRendererView.isReadyForFrames", coordinator)
        self.assertNotIn("asyncAfter(deadline: .now() + 0.3)", coordinator)
        self.assertIn("static var isReadyForFrames", renderer)
        self.assertIn("override func didMoveToWindow()", renderer)
        self.assertIn("guard activeViewport === viewport else { return }", renderer)
        self.assertIn("previous.generation > viewport.generation", renderer)
        self.assertIn("fileprivate static func detachViewport(_ viewport: UIView)", renderer)
        self.assertIn("window.addSubview(host)", renderer)
        self.assertIn("override class var layerClass: AnyClass { CAMetalLayer.self }", renderer)
        self.assertNotIn("private final class MadeiraMetalView: MTKView", renderer)
        self.assertNotIn("view.drawableSize = target", renderer)
        runtime = (ROOT / "iDeck/NativeRuntime/MadeiraRuntimeBridge.mm").read_text(encoding="utf-8")
        environment = (ROOT / "iDeck/WindowsEnvironment.swift").read_text(encoding="utf-8")
        self.assertIn("let actualMachine = binary.path.withCString", environment)
        self.assertIn("ideck_native_pe_machine($0)", environment)
        self.assertIn("let needsWoW64 = actualMachine == 0x014c", environment)
        self.assertIn("guard !needsWoW64 || hasWoW64Runtime() else", environment)
        self.assertIn("uint16_t guestMachine = ideck_native_pe_machine", runtime)
        self.assertIn("if (guestMachine == 0x014c)", runtime)
        self.assertIn('@"i386-windows/ntdll.dll"', runtime)
        self.assertIn('coordinator.windowsStatus == "Launching Windows app..."', main)

    def test_32_bit_steam_installer_requires_real_wow64(self):
        workflow = (ROOT / ".github/workflows/ios.yml").read_text(encoding="utf-8")
        environment = (ROOT / "iDeck/WindowsEnvironment.swift").read_text(encoding="utf-8")
        self.assertIn("guard self.windowsEnvironment.hasWoW64Runtime() else", COORDINATOR)
        self.assertIn("Self.isPE32WindowsExecutable(downloadPath)", environment)
        self.assertIn("func hasWoW64Runtime() -> Bool", environment)
        self.assertIn("IDECK_BUILD_WOW64:", workflow)
        self.assertNotIn("build_wow64:", workflow)
        self.assertIn("manifest[\"wow64Enabled\"] as? Bool == true", environment)
        self.assertIn("guard !needsWoW64 || hasWoW64Runtime() else", environment)
        self.assertIn("completion(Int(ENOTSUP))", environment)

    def test_stable_steam_machine_and_wine_prefix_identity(self):
        device = (ROOT / "iDeck/SwiftSteam/Helpers/SteamDevice.swift").read_text(encoding="utf-8")
        session = (ROOT / "iDeck/SwiftSteam/Core/SteamSession.swift").read_text(encoding="utf-8")
        runtime = (ROOT / "iDeck/Runtime/WindowsEnvironment+Runtime.swift").read_text(encoding="utf-8")
        self.assertIn('identityKey = "ideck.steam.machineIdentity"', device)
        self.assertIn("UUID().uuidString.lowercased()", device)
        self.assertIn("logon.machineName = SteamDevice.machineName", session)
        self.assertIn('appendingPathComponent(".ideck-prefix-id"', runtime)
        self.assertIn('[wine-prefix] path=', runtime)

    def test_session_is_not_finalized_before_wine_worker_and_server_exit(self):
        session_end = (ROOT / "iDeck/Application/SystemCoordinator+SessionEnd.swift").read_text(encoding="utf-8")
        self.assertIn("guard ideck_wineprocess_thread_finished() else", session_end)
        self.assertIn("guard !ideck_wineserver_running(), ideck_runtime_complete_session() else", session_end)
        self.assertIn("preserving session identity", session_end)

    def test_ea_displayname_error_is_not_misclassified_as_steam_failure(self):
        session_end = (ROOT / "iDeck/Application/SystemCoordinator+SessionEnd.swift").read_text(encoding="utf-8")
        self.assertIn("DisplayName field missing from registry", session_end)
        self.assertIn("EA activation failed", session_end)
        self.assertIn("does not fabricate EA licence or ownership registry values", session_end)

    def test_dlc_requests_stop_after_details_close(self):
        self.assertIn("guard !Task.isCancelled else { return }", STEAM)
        self.assertIn("await StoreProviders.of(.steam).loadDLC(of: String(game.appID), prefix: prefixPath)",
                      (ROOT / "iDeck/MainView.swift").read_text(encoding="utf-8"))
        self.assertIn("await model.loadDLC(appID: app)", (ROOT / "iDeck/Stores/StoreProvider.swift").read_text())

    def test_graphics_diagnostic_requires_elapsed_time(self):
        self.assertIn("metrics.secondsSinceLaunch >= 20 && !metrics.receivedNewFrames", GAME)
        self.assertIn('coordinator.windowsStatus == "Wine started; waiting for game..."', GAME)
        self.assertIn('coordinator.setWindowsStatus("Running")', GAME)
        self.assertIn("!WindowsRendererView.isNativeDisplayLinked", GAME)
        self.assertIn("!metrics.presentCounterAvailable", GAME)
        self.assertIn('coordinator.windowsStatus.hasPrefix("Execution Error:")',
                      (ROOT / "iDeck/MainView.swift").read_text(encoding="utf-8"))

if __name__ == "__main__":
    unittest.main()
