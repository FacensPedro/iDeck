## What's Changed
- Windows engine updated to Madeira 0.3.6 (Wine 11.22), with its Madeira Dock program for starting Steam games.
- From Madeira 0.3.x: ready-made settings for many more games, a Pause button in the in-game menu, and touch controller layouts you can copy and paste to share.
- Steam game installs can target folders selected from iOS Files, including cloud-provider folders; File Provider reads and writes are coordinated, and a disconnected selected destination no longer silently falls back to local storage.
- Spyro Reignited Trilogy: black dots on the ground — the game's depth-only pass is turned off.

### Version
- Updated the application version to 0.1.1 (build 141).

- Added exclusive Device / Cloud download modes in Storage & Downloads, with Dropbox, Google Drive and OneDrive OAuth hooks and iCloud Drive through the Apple Account configured in iOS. Steam, Epic Games and GOG installs can target a selected Files-provider folder.
- Cloud mode does not fall back to the local game-install folder. File Provider implementations may still cache data locally; this is not a remote block-streaming filesystem.
