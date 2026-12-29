import split_sources  # noqa: F401  (iDeck 3.0 split files)
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def source(name):
    return (ROOT / name).read_text(encoding="utf-8")


class DownloadETACoreContract(unittest.TestCase):
    def test_eta_uses_real_speed_not_guess(self):
        eta = source("iDeck/DownloadSpeed.swift")
        self.assertIn("total - done", eta)
        self.assertIn("bytesPerSecond.isFinite", eta)
        self.assertIn("bytesPerSecond > 1_024", eta)
        view = source("iDeck/MainView.swift")
        # 3.1: pages read the time left through the StoreProvider's status.
        self.assertIn("etaSeconds: status?.etaSeconds", view)
        self.assertIn("downloadETASeconds[number]", source("iDeck/Stores/StoreProvider.swift"))
        self.assertIn('if let remaining = DownloadETA.label(status?.etaSeconds)', view)
        self.assertIn('Label(tr("Time left") + ": " + remaining', view)

    def test_cover_has_no_anti_cheat_or_drm_block_badge(self):
        view = source("iDeck/MainView.swift")
        self.assertNotIn("downloadCoverButton", view)
        self.assertNotIn("uninstalledCoverBlur", view)
        for store_view in (
            "iDeck/Presentation/Library/WindowsWorkspaceView+Steam.swift",
            "iDeck/Presentation/Library/WindowsWorkspaceView+Epic.swift",
            "iDeck/Presentation/Library/WindowsWorkspaceView+EA.swift",
            "iDeck/Presentation/Library/WindowsWorkspaceView+GOG.swift",
            "iDeck/Presentation/Library/WindowsWorkspaceView+Ubisoft.swift",
        ):
            text = source(store_view)
            self.assertNotIn("antiCheatCoverBadge", text)
            self.assertNotIn("uninstalledCoverBlur", text)


    def test_first_architecture_bootstrap_is_win64_wow64(self):
        view = source("iDeck/MainView.swift")
        # The setup installs the Madeira Wine x64/x86 runtime separately, prepares
        # the x64 + x86 prefix in the Visual C++ step, and installs launchers last.
        self.assertIn('func installVisualCpp()', view)
        self.assertIn('coordinator.installMadeiraDock()', view)
        setup = source("iDeck/Presentation/Setup/IDeckFirstRunSetupView.swift")
        self.assertIn('case welcome, localDevVPN, jit, wineRuntime, visualCpp, wineMono, launchers', setup)
        self.assertIn('func installWineRuntime()', setup)
        self.assertIn('MadeiraRuntime.packages where !MadeiraRuntime.installed(package.id)', setup)
        self.assertIn('coordinator.openMadeiraWorkspace()', view)
        self.assertNotIn('SteamVideoLibraries.fetch', view)
        self.assertNotIn('statusRow("Steam client", steamClientReady)', view)
        for component in ('VisualCRuntimeLegacy.installAll', 'wineMono.install()'):
            self.assertIn(component, view)
        windows = source("iDeck/WindowsEnvironment.swift")
        self.assertIn('setenv("WINEARCH", "win64", 1)', windows)

    def test_jit_defaults_to_624_and_hot_path_avoids_lock(self):
        settings = source("iDeck/SettingsView.swift")
        self.assertIn('var wineJITPoolMiB = 560', settings)
        coordinator = source("iDeck/SystemCoordinator.swift")
        self.assertIn('as? Int ?? 560', coordinator)
        core = source("iDeck/NativeRuntime/FEXRuntime.cpp")
        self.assertIn('std::atomic<bool> fex_initialized', core)
        self.assertIn('std::memory_order_acquire', core)

    def test_madeira_game_config_is_cached_and_invalidated(self):
        config = source("iDeck/NativeRuntime/MadeiraConfig.swift")
        self.assertIn('private static let gameCache', config)
        self.assertIn('invalidateGameCache()', config)
        self.assertIn('info.st_ino', config)


if __name__ == "__main__":
    unittest.main()
