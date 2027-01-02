# Cloud provider accounts and download destinations

Cloud downloads are written to a folder chosen in Files, and a provider whose app does not offer folder selection (greyed out in the picker) cannot be used. The OAuth sign-in described below is optional and only appears in builds that carry a client ID.

## Storage & Downloads

The app offers mutually exclusive download modes:

- **Download on this device**: game files are installed in the local Wine prefix or to a physical external drive.
- **Download to cloud storage only**: game files are written to a folder selected from one cloud provider. The local game-install folder is not used as a fallback.

Only one cloud provider is selected at a time. The folder chosen in the iOS Files picker is stored as a security-scoped bookmark and linked into the game's Windows installation path. The managed installers covered by this change are Steam, Epic Games and GOG. A game already installed locally must be moved or reinstalled while cloud mode is active before it can be updated or receive DLC there.

Such a provider can still receive a copy of an installed game: Settings › Cloud storage › Copy a game to the cloud opens the Files export picker with the game folder, or a .zip of it. The game stays on the device.

## Account sign-in

Dropbox, Google Drive and OneDrive use OAuth authorization-code flow with PKCE. Access and refresh tokens are stored in the iOS Keychain; iDeck never collects provider passwords or embeds a client secret.

The account used for OAuth must match the account whose folder is selected through iOS Files.

## One-time provider registration

Each provider OAuth application is registered **once by the iDeck developer**, not by individual users. After that registration, users only select a provider and sign in. iDeck derives and embeds the callback settings during the build.

Create the provider applications with these settings:

| Provider | Public client identifier | Callback handled by iDeck | Registration requirement |
|---|---|---|---|
| Dropbox | App key | `ideck-dropbox://oauth2redirect` | Register that exact redirect URI and enable `account_info.read` and `files.content.write`. |
| Google Drive | iOS OAuth client ID for bundle ID `com.ideck.ideck` | Reversed client-ID scheme and `:/oauth2redirect`, generated automatically from the client ID | The build derives the Google URL scheme and redirect URI; no separate callback build setting is needed. |
| OneDrive | Microsoft Entra application (client) ID | `msauth.com.ideck.ideck://auth` | Register the iOS/macOS platform with bundle ID `com.ideck.ideck`, allow public-client authentication, and grant delegated `User.Read`, `Files.ReadWrite` and `offline_access`. |

### GitHub Actions configuration

Add these three **repository variables** under **Settings → Secrets and variables → Actions → Variables**:

- `IDECK_CLOUD_DROPBOX_APP_KEY`
- `IDECK_CLOUD_GOOGLE_CLIENT_ID`
- `IDECK_CLOUD_MICROSOFT_CLIENT_ID`

They are public OAuth client identifiers, so they do not need to be stored as secrets. The iOS build workflow passes them to `scripts/build_ipa.sh`. That script injects the identifiers into the app and derives Google's reversed-client-ID URL scheme and redirect URI automatically.

For a local build, export the same variables before running `scripts/build_ipa.sh`. No client secret should be added to the repository, build variables, or IPA.

When a provider ID is absent, iDeck leaves that provider's sign-in disabled rather than using an invented or shared credential. Once the developer has registered the provider and configured its public ID, no further OAuth setup is required from users.

## Uninstalling a cloud-installed game

When a managed Steam, Epic Games or GOG game is uninstalled, iDeck removes the game directory from its linked cloud folder under `iDeck Games/<store>/<game>` before clearing the local installed-game record. If the provider folder is disconnected, unavailable or refuses deletion, iDeck keeps the installed record and local link so the user can reconnect the provider and retry. Uninstalling a game does not delete the rest of the selected cloud folder.

## Provider folder selection

After signing into a provider, enable its File Provider in iOS Files (where required) and select a folder belonging to that same account. OAuth account and Files provider account must match. iDeck can write only to the folder for which iOS granted the security-scoped bookmark.

## Platform limitation

This mode writes to the cloud provider's Files folder; it is not a remote block device. Each File Provider controls caching, hydration, upload scheduling and range-read behavior. It may materialize game data locally while a download is in progress or when Wine/FEX opens an executable or maps a resource. iDeck cannot guarantee zero local cache or remote-only execution. A separate provider-specific virtual filesystem and Wine/FEX I/O integration would be needed for that.

## Wine runtime on iOS

Initial Setup installs the Madeira Wine x64/x86 Windows runtime components used by iDeck. These are not a desktop Linux Wine executable: iOS requires the native Darwin-hosted runtime bundled and integrated with Madeira. A generic Linux Wine build cannot run directly as an iOS app.
