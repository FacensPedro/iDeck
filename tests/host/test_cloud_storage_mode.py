import unittest

from support import repo_text


class CloudStorageModeTests(unittest.TestCase):
    def test_storage_page_opens_a_dedicated_cloud_storage_page(self):
        settings = repo_text("iDeck/Presentation/Settings/SettingsView+System.swift")
        storage_page = settings.split("var storagePage: some View {", 1)[1].split("var cloudStoragePage: some View {", 1)[0]
        cloud_page = settings.split("var cloudStoragePage: some View {", 1)[1].split("@ViewBuilder", 1)[0]

        self.assertIn("cloudStoragePage", storage_page)
        self.assertIn("Open cloud storage", storage_page)
        self.assertNotIn("cloudProviderAccountSection", storage_page)
        self.assertIn("CloudDownloadMode.allCases", cloud_page)
        self.assertIn("cloudStorage.downloadMode", cloud_page)
        self.assertIn("cloudStorage.selectedProvider", cloud_page)
        self.assertIn("cloudProviderAccountSection", cloud_page)
        self.assertIn("fileImporter(isPresented: $isCloudFolderPickerPresented", cloud_page)
        self.assertIn("externalDrives.add(url, cloudProvider:", cloud_page)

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
                    "IDECKCloudGoogleCallbackScheme", "IDECKCloudMicrosoftClientID"):
            self.assertIn(key, info)
            self.assertIn(key, project)
        self.assertIn("ideck-dropbox", info)
        self.assertIn("msauth.com.ideck.ideck", info)
        self.assertNotIn("IDECKCloudGoogleRedirectURI", info)
        self.assertNotIn("IDECKCloudGoogleRedirectURI", project)

    def test_cloud_oauth_callbacks_are_derived_during_the_build(self):
        cloud = repo_text("iDeck/CloudStorage.swift")
        build = repo_text("scripts/build_ipa.sh")
        workflow = repo_text(".github/workflows/ios.yml")
        docs = repo_text("docs/CLOUD_PROVIDER_ACCOUNTS.md")
        self.assertIn('return scheme.isEmpty ? "" : "\\(scheme):/oauth2redirect"', cloud)
        self.assertIn('GOOGLE_CALLBACK_SCHEME="com.googleusercontent.apps.${BASH_REMATCH[1]}"', build)
        self.assertIn("IDECK_CLOUD_DROPBOX_APP_KEY", build)
        self.assertIn("IDECK_CLOUD_GOOGLE_CLIENT_ID", build)
        self.assertIn("IDECK_CLOUD_MICROSOFT_CLIENT_ID", build)
        self.assertIn("vars.IDECK_CLOUD_GOOGLE_CLIENT_ID", workflow)
        self.assertIn("ideck-dropbox://oauth2redirect", docs)
        self.assertIn("msauth.com.ideck.ideck://auth", docs)

    def test_cloud_folder_needs_no_ideck_sign_in(self):
        cloud = repo_text("iDeck/CloudStorage.swift")
        prepare = cloud.split("func prepareCloudInstallDestination", 1)[1].split("private static func", 1)[0]
        self.assertNotIn("isConnected", prepare)
        info = repo_text("iDeck/Info.plist")
        for scheme in ("dbapi-2", "googledrive", "ms-onedrive"):
            self.assertIn(scheme, cloud)
            self.assertIn(scheme, info)


if __name__ == "__main__":
    unittest.main()
