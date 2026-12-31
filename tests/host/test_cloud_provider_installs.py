import unittest

from support import repo_text


class CloudProviderInstallTests(unittest.TestCase):
    def test_files_provider_folders_use_security_scoped_bookmarks(self):
        external = repo_text("iDeck/ExternalDrives.swift")
        view = repo_text("iDeck/Presentation/Settings/ExternalDrivesSettingsView.swift")
        self.assertIn("bookmarkData(options:", external)
        self.assertIn("URL(resolvingBookmarkData:", external)
        self.assertIn("startAccessingSecurityScopedResource()", external)
        self.assertIn("prepareExternalInstall(local:", external)
        self.assertIn("fileImporter(isPresented: $isPickerPresented, allowedContentTypes: [.folder])", view)
        steamView = repo_text("iDeck/Presentation/Library/WindowsWorkspaceView+Steam.swift")
        self.assertIn("ExternalDrives.shared.mountAll(prefix: root)", steamView)
        self.assertIn("Add folder from Files", view)
        self.assertIn("Google Drive, OneDrive and Dropbox", view)

    def test_steam_does_not_silently_fall_back_when_selected_provider_is_missing(self):
        external = repo_text("iDeck/ExternalDrives.swift")
        manager = repo_text("iDeck/SteamManager.swift")
        self.assertIn("var hasInstallDestination: Bool", external)
        self.assertIn("var installFolderMissing: String?", external)
        self.assertIn("let cloudProvider = try CloudStorageManager.shared.prepareCloudInstallDestination(prefix: prefixPath)", manager)
        self.assertIn("if cloudProvider == nil, let missing = ExternalDrives.shared.installFolderMissing", manager)
        self.assertIn("ExternalDrives.shared.hasInstallDestination", manager)
        self.assertIn("guard ExternalDrives.shared.prepareExternalInstall", manager)

    def test_depot_random_offset_io_is_file_provider_coordinated(self):
        downloader = repo_text("iDeck/SwiftSteam/Content/DepotDownloader.swift")
        self.assertIn("enum SteamDepotFileCoordination", downloader)
        self.assertIn("coordinate(readingItemAt:", downloader)
        self.assertIn("coordinate(writingItemAt:", downloader)
        self.assertIn("options: .forMerging", downloader)
        self.assertIn("withAccess(at: path, access: .writing)", downloader)
        self.assertIn("withAccess(at: path, access: .reading)", downloader)
        self.assertIn("pwrite(fd", downloader)

    def test_ui_discloses_provider_controlled_cache_and_partial_read_limits(self):
        view = repo_text("iDeck/Presentation/Settings/ExternalDrivesSettingsView.swift")
        self.assertIn("remote-only storage and partial reads are not guaranteed", view)
        self.assertIn("Cloud storage and external drives", view)


if __name__ == "__main__":
    unittest.main()
