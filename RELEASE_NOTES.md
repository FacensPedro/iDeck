## What's Changed

### Windows runtime
- Updated to Madeira 0.3.31, with its matching FEX, Wine 11.22, DXMT and Madeira Dock revisions. iDeck's iOS integration and compatibility patches are kept.
- Madeira 0.3.31 fixes: sound crashes in Resident Evil 4 and Saints Row 2, LEGO City Undercover's start, Forza Horizon 4, an old 32-bit built-in browser, frozen movie skips and Spelunky.
- Updated game settings catalog; games iDeck already had settings for keep iDeck's own.
- Optional NVIDIA PhysX installation in Settings, downloaded from NVIDIA and verified.
- Settings can download Wine Gecko on any network.
- Installers that look for Visual C++ 2010, 2012 or 2013 now see them as installed.

### Games and graphics
- New per-game settings: Wine/FEX options, DLL overrides, graphics backend, memory budget and profile reset.
- Experimental WineMetalGL choice for OpenGL, and Microsoft DirectX libraries that can be added to a game.
- iDeck detects each program's architecture and graphics APIs, and records missing dependencies.
- iDeck finds the program Steam starts for a game and uses it for DLL checks and Direct3D choices.
- Godot 4 games use OpenGL when Vulkan is off or unavailable.
- Per-game option to save memory in Unreal Engine games.
- A failure that happens twice gets a matching fix, reverted if it does not help. A history page shows tracked games.
- Fixed black dots in Spyro Reignited Trilogy.
- Fixed per-game profiles being lost on app updates, the DXMT override and the override fields.

### Stores
- New Xbox tab with Microsoft sign-in, the account's played PC games and the PC Game Pass catalog. Games are listed only; iDeck cannot download or start them.
- Larger store icons.

### Interface and controls
- Settings is now a page with a new design.
- The sidebar was replaced by a bottom navigation bar.
- Bugs & logs now copies or deletes all logs without showing them.
- Pause button in the in-game menu.
- Touch controller layouts can be copied and pasted.
- Initial Setup includes installing and checking the Wine runtime.

### Cloud storage
- Cloud storage page with Dropbox, Google Drive and OneDrive accounts, folders from the Files app and a choice of download destination.
- Cloud game installation and uninstall use the selected provider folder; a failed cloud deletion keeps the installed-game record.
- Account sign-in needs the provider's app registration to be configured in the build.

### Removed
- The in-app Updates page and its update button.
- The Unreal Engine "Performance mode" switch.
- The install block and cover badge for games that need anti-cheat or unsupported DRM. These games may still not run.

### Version
- Updated the application version to 0.2.0 (build 200).

### Not included from Madeira
- The new Library/game-page artwork redesign, fireworks spinner, remote game-log uploads, Madeira VPN, frosted-glass app icon, additional Library translations, Credits shake gesture, Madeira 0.3.23 app-level changes, game-message OK/X touch-through, controller rumble, Report button, shared auto-run settings and sliding between touch buttons.
