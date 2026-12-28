import unittest

from support import repo_text


class CloudStorageModeTests(unittest.TestCase):
    def test_storage_page_has_exclusive_device_and_cloud_modes(self):
        settings = repo_text("iDeck/Presentation/Settings/SettingsView+System.swift")
        self.assertIn("CloudDownloadMode.allCases", settings)
        self.assertIn("cloudStorage.downloadMode", settings)
        self.assertIn("cloudStorage.selectedProvider", settings)
        self.assertIn("fileImporter(isPresented: $isCloudFolderPickerPresented", settings)
        self.assertIn("externalDrives.add(url, cloudProvider:", settings)

    def test_cloud_accounts_use_pkce_and_keychain_without_password_fields(self):
        cloud = repo_text("iDeck/CloudStorage.swift")
        self.assertIn("code_challenge_method", cloud)
        self.assertIn("CloudTokenStore", cloud)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", cloud)
        self.assertIn("ASWebAuthenticationSession", cloud)
        self.assertNotIn("client_secret", cloud)

    def test_cloud_provider_folder_metadata_is_validated_and_unique(self):
        external = repo_text("iDeck/ExternalDrives.swift")
        self.assertIn("var cloudProvider: String?", external)
        self.assertIn("for index in next.indices { next[index].receivesInstalls = false }", external)
        self.assertIn("CloudStorageProvider(rawValue: $0) != nil", external)

    def test_cloud_destination_configuration_is_in_the_bundle(self):
        info = repo_text("iDeck/Info.plist")
        project = repo_text("iDeck.xcodeproj/project.pbxproj")
        for key in ("IDECKCloudDropboxAppKey", "IDECKCloudGoogleClientID",
                    "IDECKCloudGoogleRedirectURI", "IDECKCloudGoogleCallbackScheme",
                    "IDECKCloudMicrosoftClientID"):
            self.assertIn(key, info)
            self.assertIn(key, project)
        self.assertIn("ideck-dropbox", info)
        self.assertIn("msauth.com.ideck.ideck", info)


if __name__ == "__main__":
    unittest.main()
