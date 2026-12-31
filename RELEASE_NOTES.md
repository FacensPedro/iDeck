## What's Changed

- Updated the pinned Windows runtime source tree to Madeira 0.3.31, including its matching FEX, Wine, DXMT and Madeira Dock submodule revisions. Wine remains on the upstream iOS/ARM64EC 11.22 fork.
- Updated the vendored game-compatibility catalog to Madeira 0.3.31, adding its newer per-game profiles and corrected-setting migration metadata. Games that iDeck already had settings for keep iDeck's own.
- Retained iDeck's iOS-native runtime integration, mandatory WoW64 layout, device-specific JIT and memory policies, and iDeck-owned compatibility patches on top of the updated source tree.
- Kept the existing per-game compatibility profiles, automatic crash diagnostics, Steam/Epic/GOG/EA/Ubisoft integrations, and game-specific fixes.
- Cloud game installation and uninstall use the selected provider folder with guarded deletion; a failed cloud deletion preserves the installed-game record.
- Initial Setup includes the Wine runtime installation and validation step.
- Settings can download Wine Gecko on any network.
- Installers that look for Visual C++ 2010, 2012 or 2013 now see them as installed.
- A game's page can use WineMetalGL for OpenGL (experimental) and add Microsoft DirectX libraries.
- Madeira 0.3.31 fixes: sound crashes in Resident Evil 4 and Saints Row 2, LEGO City Undercover's start, Forza Horizon 4, an old 32-bit built-in browser, frozen movie skips and Spelunky.
- iDeck now finds the program Steam starts for a game, and uses it for DLL checks and Direct3D choices.
- Settings is now a page with a new design.
- Bugs & logs now copies or deletes all logs without showing them.
- New per-game option to save memory in Unreal Engine games.

### Version
- Updated the application version to 0.2.0 (build 200).

### Compatibility exclusions
- The new Madeira Library/game-page artwork redesign, fireworks spinner, remote game-log uploads, Madeira VPN, frosted-glass app icon, additional Library translations, Credits shake gesture, Madeira 0.3.23 app-level changes, game-message OK/X touch-through, controller rumble, Report button, and shared auto-run settings are not included.
