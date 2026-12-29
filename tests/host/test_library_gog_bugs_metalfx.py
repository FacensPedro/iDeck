import split_sources  # noqa: F401  (iDeck 3.0 split files)
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class GOGIntegrationTests(unittest.TestCase):
    def test_sign_in_uses_gog_page_and_keychain(self):
        gog = read("iDeck/GOGLibrary.swift")
        self.assertIn('"https://auth.gog.com/auth"', gog)
        self.assertIn('static let redirectURI = "https://embed.gog.com/on_login_success?origin=client"', gog)
        # Sign-in happens in Safari outside iDeck: no web view inside the app.
        self.assertNotIn("WKWebView", gog)
        self.assertIn("UIApplication.shared.open(GOGAPI.loginURL)", gog)
        self.assertIn("kSecAttrAccessibleWhenUnlockedThisDeviceOnly", gog)
        self.assertIn('URLQueryItem(name: "grant_type", value: "refresh_token")', gog)
        # Tokens are refreshed before expiry and never logged.
        self.assertIn("guard stored.isExpired else { return stored }", gog)
        self.assertNotIn("accessToken)\")", gog)

    def test_library_installer_and_installed_detection(self):
        gog = read("iDeck/GOGLibrary.swift")
        self.assertIn('"https://galaxy-library.gog.com/users/\\(tokens.userID)/releases"', gog)
        self.assertIn('(item["platform_id"] as? String) == "gog"', gog)
        self.assertIn('"https://api.gog.com/products?ids="', gog)
        self.assertNotIn("getFilteredProducts", gog)
        self.assertNotIn("gameDetails", gog)
        self.assertNotIn("manualURL", gog)
        self.assertIn('file.hasPrefix("goggame-") && file.hasSuffix(".info")', gog)
        self.assertIn('!relative.contains("..")', gog)

    def test_new_sources_are_in_the_xcode_project(self):
        project = read("iDeck.xcodeproj/project.pbxproj")
        for name in ("GOGLibrary.swift", "BugReportView.swift"):
            self.assertEqual(project.count(f"path = {name};"), 1, name)
            self.assertEqual(project.count(f"/* {name} in Sources */,"), 1, name)


class LibraryPresentationTests(unittest.TestCase):
    def test_game_names_are_centered_without_store_badges(self):
        view = read("iDeck/MainView.swift")
        self.assertIn("func cardTitle(_ title: String)", view)
        self.assertIn("cardTitle(game.title)", view)
        self.assertIn('cardTitle(game.name.isEmpty ? tr("Untitled Steam app") : game.name)', view)
        self.assertIn(".multilineTextAlignment(.center)", view)
        self.assertIn(".frame(maxWidth: .infinity, alignment: .center)", view)
        self.assertNotIn("StoreBadge(store: store).fixedSize()", view)
        # Store artwork still appears in the store shelf and sign-in settings.
        navigation = read("iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift")
        self.assertIn("Image(storeAsset(store))", navigation)

    def test_console_shelf_lists_stores_then_games(self):
        view = read("iDeck/MainView.swift")
        self.assertIn("enum ShelfItem: Hashable", view)
        self.assertIn("ForEach([GameStore.steam, .gog, .epic, .ea, .ubisoft], id: \\.self)",
                      read("iDeck/Presentation/Library/WindowsWorkspaceView+Sidebar.swift"))
        self.assertNotIn("consoleShelf", view)  # the combined Stores page picks the store
        self.assertIn("shelfContent", view)
        # Collapsible per-store lists were replaced by the shelf.
        self.assertNotIn('@AppStorage("library.steamOwnedCollapsed")', view)

    def test_installing_cards_keep_installed_size(self):
        view = read("iDeck/MainView.swift")
        self.assertNotIn("private func downloadControls(", view)
        # Cards have no action row; every title reserves two lines instead.
        self.assertNotIn("cardActionHeight", view)
        self.assertNotIn("steamProgressAction(", view)
        self.assertIn(".lineLimit(2, reservesSpace: true)", view)


class SettingsAndDiagnosticsTests(unittest.TestCase):
    def test_settings_only_track_ideck_updates(self):
        updater = read("iDeck/UpdateChecker.swift")
        self.assertIn("static let projects: [TrackedProject] = [ideck]", updater)
        for project in ("StikDebug", "LiveContainer", "willfaust"):
            self.assertNotIn(f'owner: "{project}"', updater)

    def test_bug_screen_reads_both_logs_and_copies(self):
        settings = read("iDeck/SettingsView.swift")
        self.assertIn("NavigationLink(destination: BugReportView())", settings)
        bugs = read("iDeck/BugReportView.swift")
        self.assertIn('appendingPathComponent("iDeck-app-log.txt"', bugs)
        self.assertIn('appendingPathComponent("madeira-log.txt"', bugs)
        self.assertIn("UIPasteboard.general.string = PrivacyRedactor.redact(report(for: [issue]))", bugs)
        self.assertIn("static let maximumBytes: UInt64 = 512 * 1024", bugs)
        # Madeira's SteamLog writes to LogStore, which iDeck forwards to AppLog.
        self.assertIn("LogStore.shared.log(message)", read("iDeck/SwiftSteam/Helpers/SteamLog.swift"))
        self.assertIn("AppLog.record(", read("iDeck/MadeiraJIT/MadeiraLogStore.swift"))

    def test_ubuntu_runners_are_26_04(self):
        for workflow in (ROOT / ".github/workflows").glob("*.yml"):
            text = workflow.read_text(encoding="utf-8")
            self.assertNotIn("ubuntu-latest", text, workflow.name)
            self.assertNotIn("ubuntu-24.04", text, workflow.name)


class MetalFXTests(unittest.TestCase):
    def test_metalfx_reaches_dxmt_and_madeira_d3d12(self):
        env = read("iDeck/WindowsEnvironment.swift")
        self.assertIn('setenv("DXMT_METALFX_SPATIAL_SWAPCHAIN", "1", 1)', env)
        self.assertIn('"d3d11.metalSpatialUpscaleFactor = %.2f"', env)
        self.assertIn('"metalfx-upscale = %.2f"', env)
        self.assertNotIn("MVK_CONFIG_USE_METALFX", env)

    def test_metalfx_factor_matches_dxmt_range(self):
        env = read("iDeck/WindowsEnvironment.swift")
        self.assertIn("var factor = min(Double(screenLongSide) / max(width, height), 2.0)", env)
        self.assertIn("return factor >= 1.1 ?", env)


class GOGContentSystemTests(unittest.TestCase):
    """GOG games are installed from Galaxy's content system, not an installer."""

    def test_galaxy_v2_endpoints_and_chunk_checks(self):
        content = read("iDeck/GOGContentSystem.swift")
        self.assertIn("/os/windows/builds?generation=2", content)
        self.assertIn("https://gog-cdn-fastly.gog.com/content-system/v2/meta/", content)
        self.assertIn("/secure_link?generation=2&path=/&_version=2", content)
        self.assertIn("Insecure.MD5.hash(data: data)", content)
        self.assertIn("smallFilesContainer", content)
        self.assertIn('!parts.contains("..")', content)

    def test_install_goes_to_gog_games_with_installer_fallback(self):
        gog = read("iDeck/GOGLibrary.swift")
        self.assertIn('"drive_c/GOG Games"', gog)
        self.assertIn("catch GOGContentError.noBuild", gog)
        self.assertIn("try await installer.install(plan, into: staging)", gog)
        main = read("iDeck/MainView.swift")
        self.assertIn("StoreProviders.of(.gog).install(String(game.id), prefix: prefixPath)", main)

    def test_gog_installs_only_through_galaxy(self):
        gog = read("iDeck/GOGLibrary.swift")
        self.assertIn("throw GOGError.noGalaxyBuild", gog)
        for gone in ("downloadInstaller", "silentInstallArguments", "windowsInstaller", "case installer(", "fallback = true"):
            self.assertNotIn(gone, gog)
        main = read("iDeck/MainView.swift")
        self.assertNotIn("silentInstallArguments", main)
        self.assertNotIn(".installer(", main)

    def test_content_source_is_in_the_xcode_project(self):
        project = read("iDeck.xcodeproj/project.pbxproj")
        self.assertEqual(project.count("path = GOGContentSystem.swift;"), 1)
        self.assertEqual(project.count("/* GOGContentSystem.swift in Sources */,"), 1)

class LegacyVisualCRuntimeTests(unittest.TestCase):
    """Visual C++ 2005-2013 (x86/x64) and the 32-bit 2015-2022 runtime."""

    def test_official_packages_and_layout(self):
        swift = read("iDeck/VisualCRuntimeBootstrap.swift")
        for url in ("8B42259F-5D70-43F4-AC2E-4B208FD8D66A/vcredist_x86.EXE",
                    "5D8C65CB-C849-4025-8E95-C3966CAFD8AE/vcredist_x64.exe",
                    "165255E7-1014-4D0A-B094-B6A430A6BFFC/vcredist_x86.exe",
                    "VSU_4/vcredist_x64.exe", "https://aka.ms/highdpimfc2013x86enu",
                    "https://aka.ms/vc14/vc_redist.x86.exe"):
            self.assertIn(url, swift)
        self.assertIn('if machine == x86Machine { return "x86/" + name }', swift)
        self.assertIn("ideck_vcrt_extract_set(", swift)

    def test_extractor_handles_pe32_and_msi_names(self):
        c = read("iDeck/NativeRuntime/VCArchiveExtractor.c")
        self.assertIn('else if (machine == 0x014c && magic == 0x10b) directories = 96;', c)
        self.assertIn('{ "f_central_", "fl_", "nosxs_" }', c)

    def test_madeira_links_32bit_and_side_by_side(self):
        patch = read("patches/ideck-vcruntime-wow64.patch")
        self.assertIn("+                ideck_link_vcruntime_wow64(fm, prefix);", patch)
        self.assertIn('@"x86_", assembly', patch)
        self.assertIn("ideck-vcruntime-wow64.patch", read("scripts/fetch_madeira_sources.sh"))

if __name__ == "__main__":
    unittest.main()
