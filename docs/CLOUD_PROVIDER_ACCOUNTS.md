# Cloud provider accounts and download destinations

## Storage & Downloads

The app offers mutually exclusive download modes:

- **Download on this device**: game files are installed in the local Wine prefix or to a physical external drive.
- **Download to cloud storage only**: game files are written to a folder selected from one cloud provider. The local game-install folder is not used as a fallback.

Only one cloud provider is selected at a time. The folder chosen in the iOS Files picker is stored as a security-scoped bookmark and linked into the game's Windows installation path. The managed installers covered by this change are Steam, Epic Games and GOG. A game already installed locally must be moved or reinstalled while cloud mode is active before it can be updated or receive DLC there.

## Account sign-in

Dropbox, Google Drive and OneDrive use OAuth authorization-code flow with PKCE. Access and refresh tokens are stored in the iOS Keychain; iDeck never collects provider passwords.

The account used for OAuth must match the account whose folder is selected through iOS Files.

## Uninstalling a cloud-installed game

When a managed Steam, Epic Games or GOG game is uninstalled, iDeck removes the game directory from its linked cloud folder under `iDeck Games/<store>/<game>` before clearing the local installed-game record. If the provider folder is disconnected, unavailable or refuses deletion, iDeck keeps the installed record and local link so the user can reconnect the provider and retry. Uninstalling a game does not delete the rest of the selected cloud folder.

## Provider app registrations

OAuth client identifiers belong to the iDeck app registration, not to an individual end-user account. These are public mobile-app client IDs; no client secret is embedded. The developer must register each provider application and configure the following Xcode build settings for Debug and Release:

| Build setting | Provider | Registration |
|---|---|---|
| `IDECKCloudDropboxAppKey` | Dropbox | App key; redirect URI `ideck-dropbox://oauth2redirect`; enable `account_info.read` and `files.content.write` |
| `IDECKCloudGoogleClientID` | Google | iOS OAuth client ID for bundle ID `com.ideck.ideck` |
| `IDECKCloudGoogleRedirectURI` | Google | Reversed-client-ID redirect URI, e.g. `com.googleusercontent.apps.<client-id>:/oauth2redirect` |
| `IDECKCloudGoogleCallbackScheme` | Google | Matching reversed-client-ID URL scheme |
| `IDECKCloudMicrosoftClientID` | Microsoft | Public-client app registration with redirect URI `msauth.com.ideck.ideck://auth` and delegated scopes `User.Read`, `Files.ReadWrite`, `offline_access` |

The corresponding URL schemes and Info.plist keys are present in the Xcode project. Empty app-registration values deliberately keep the sign-in controls disabled; invented or shared credentials are not safe or valid. After real registrations are configured, the account buttons start the OAuth flow inside iDeck.

## Provider folder selection

After signing into a provider, enable its File Provider in iOS Files (where required) and select a folder belonging to that same account. OAuth account and Files provider account must match. iDeck can write only to the folder for which iOS granted the security-scoped bookmark.

## Platform limitation

This mode writes to the cloud provider's Files folder; it is not a remote block device. Each File Provider controls caching, hydration, upload scheduling and range-read behavior. It may materialize game data locally while a download is in progress or when Wine/FEX opens an executable or maps a resource. iDeck cannot guarantee zero local cache or remote-only execution. A separate provider-specific virtual filesystem and Wine/FEX I/O integration would be needed for that.


## Wine runtime on iOS

Initial Setup installs the Madeira Wine x64/x86 Windows runtime components used by iDeck. These are not a desktop Linux Wine executable: iOS requires the native Darwin-hosted runtime bundled and integrated with Madeira. A generic Linux Wine build cannot run directly as an iOS app.
