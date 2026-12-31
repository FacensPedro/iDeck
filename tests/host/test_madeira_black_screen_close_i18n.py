import unittest
from pathlib import Path

from support import ROOT, repo_text
class MadeiraBlackScreenCloseAndLocalizationTests(unittest.TestCase):
    def test_compositor_sync_is_not_gated_on_window_resizing(self):
        renderer = repo_text("iDeck/NativeRuntime/WindowsRendererView.swift")
        start = renderer.index("fileprivate static func layoutViewport(")
        end = renderer.index("fileprivate static func detachViewport(", start)
        code = renderer[start:end]
        self.assertIn("if host.frame != positioned", code)
        compositor = code.index('"winios_set_compositor_frame"')
        desktop = code.index('"winios_set_desktop_rect"')
        self.assertGreater(compositor, code.index("if host.frame != positioned"))
        self.assertIn("static func refreshNativeDisplay()", code)
        self.assertIn("attachViewport(viewport)", code)
        self.assertIn("layoutViewport(viewport)", renderer.split("fileprivate static func attachViewport", 1)[1].split("fileprivate static func layoutViewport", 1)[0])
        self.assertIn("Do NOT write host.metalLayer.drawableSize here", code)
        self.assertLess(code.index("if host.frame != positioned"), compositor)
        guard_start = code.index("if host.frame != positioned")
        guard_end = code.index("}\n", guard_start) + 2
        self.assertLess(guard_end, compositor)
        self.assertLess(guard_end, desktop)

    def test_guest_liveness_is_not_reported_as_rendered_app(self):
        coordinator = repo_text("iDeck/SystemCoordinator.swift")
        view = repo_text("iDeck/GameSessionView.swift")
        self.assertIn('? "Wine started; waiting for game..." : self.nativeLaunchFailure(result)', coordinator)
        self.assertIn("WindowsRendererView.refreshNativeDisplay()", view)
        self.assertIn("metrics.receivedNewFrames", view)
        self.assertIn('coordinator.setWindowsStatus("Running")', view)

    def test_close_retries_are_bounded_and_safe(self):
        coordinator = repo_text("iDeck/SystemCoordinator.swift")
        self.assertIn("var windowsCloseAttempts = 0", coordinator)
        self.assertIn("windowsCloseAttempts < 3", coordinator)
        self.assertIn("seconds >= Double((windowsCloseAttempts + 1) * 4)", coordinator)
        self.assertIn("ideck_wineprocess_request_close()", coordinator)
        self.assertIn("ideck_wineprocess_thread_finished()", coordinator)
        self.assertIn("ideck_runtime_complete_session()", coordinator)
        self.assertNotIn("kill(getpid()", coordinator)
        self.assertNotIn("pthread_cancel(", coordinator)

    def test_orphan_wineserver_can_only_be_stopped_after_guest_finished(self):
        server = repo_text("iDeck/NativeRuntime/WineBridge.mm")
        coordinator = repo_text("iDeck/SystemCoordinator.swift")
        native = repo_text("iDeck/NativeRuntime/MadeiraStaticABI.h")
        self.assertIn("void wineserver_stop(void);", native)
        self.assertIn("bool ideck_wineserver_stop_if_idle(void)", server)
        self.assertIn("!ideck_wineprocess_thread_finished()", server)
        self.assertIn("ideck_wineprocess_running()", server)
        self.assertIn("dispatch_async(dispatch_get_global_queue(", server)
        self.assertIn("wineserver_stop();", server)
        self.assertIn("ideck_wineserver_stop_if_idle()", coordinator)
        self.assertIn("!ideck_wineprocess_running() && ideck_wineprocess_thread_finished()", coordinator)
        self.assertNotIn("pthread_cancel(", server)
        self.assertNotIn("kill(getpid()", server)

    def test_all_requested_portuguese_and_spanish_ui_strings_exist(self):
        source = repo_text("iDeck/Localization.swift")
        for key in (
            "Closing Wine and wineserver...",
            "Wine did not close",
            "Retry Close",
            "Keep Waiting",
            "Return to Game",
        ):
            with self.subTest(key=key):
                pos = source.index('"' + key)
                self.assertIn('"pt":', source[pos:pos + 700])
                self.assertIn('"es":', source[pos:pos + 700])

    def test_jit_copy_and_updates_navigation_are_removed(self):
        source = repo_text("iDeck/SettingsView.swift")
        self.assertNotIn("copyJITDiagnostics", source)
        self.assertNotIn('tr("Copy JIT diagnostics")', source)
        self.assertIn("!coordinator.isJITEnabled", source)
        self.assertNotIn('actionButton(title: tr("Update iDeck %@', source)
        self.assertNotIn("updater.installIDeckUpdate()", source)
        self.assertNotIn("updater.openIDeckReleases()", source)
        main = repo_text("iDeck/MainView.swift")
        sidebar = repo_text("iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift")
        general = repo_text("iDeck/Presentation/Settings/SettingsView+General.swift")
        self.assertNotIn("isUpdatesPresented", main)
        self.assertNotIn("UpdatesPage", sidebar + general)

    def test_closing_and_child_process_controls_use_translation(self):
        session = repo_text("iDeck/GameSessionView.swift")
        main = repo_text("iDeck/MainView.swift")
        self.assertIn('Text(tr("Closing Wine and wineserver..."))', session)
        self.assertIn('.alert(tr("Wine did not close")', session)
        self.assertIn("Text(tr(coordinator.windowsCloseWarning ?? \"\"))", session)
        self.assertNotIn('Keep helper processes running', main)


if __name__ == "__main__":
    unittest.main()
