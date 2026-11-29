## What's Changed
### Windows Defender
- The JIT script bundled in the IPA (universal.jitscript) no longer carries two commands nothing sent: one read memory and wrote it at address zero through the debugger, the other answered a legacy protocol. The runtime never asked for them on iOS, and code that writes arbitrary memory through a debugger is what script heuristics such as Windows Defender's Wacatac.B!ml look for. Enabling JIT works as before: attach, prepare the JIT region, detach.

### Consoles
- Settings › Consoles › BIOS keeps the file you pick: the picker closed before handing over its result, and the file was dropped, so the row stayed on Missing.
- Downloading an emulator again no longer deletes the Xbox system files added in BIOS.
- Importing an Xbox or Xbox 360 game from a .7z or .zip no longer closes iDeck: the game was unpacked on the app's main thread, the screen froze and iOS ended the app. It now unpacks in the background, Installed games says "Importing <file>..." meanwhile, the unpacked image's pages are written to storage as it is decoded so it does not fill memory, and the unpacked file is moved into place instead of copied.

- Xbox and Xbox 360 games show their box art again. Each game now has several sources, tried in order: for Xbox, MobCat's original Xbox list (covers found by the title ID on the disc), then libretro's box art by name; for Xbox 360, Microsoft's box art by title ID, then libretro's by name. Games already added look their covers up again; one with none found tries again a day later.
- Xbox and Xbox 360 games open a page like a store game's: cover, title, size, Launch, Game settings (the same settings as other games) and Remove, plus the console, the title ID and the file. Before, a tap started the game at once.

### Library
- iDeck runs in landscape only, in the library as in a game.
- Installed games shows larger game tiles and larger game names.

### Achievements
- A Steam game's achievements page lists every achievement of the game, with its description, and a trophy on the right of the ones you unlocked; the ones you have not unlocked have none and show their grey icon. The unlocks are read with your Steam sign-in, and the page says how many of them you have.

### Games
- Bully: Scholarship Edition no longer stays on its loading screen. Besides Direct3D 9, the game opens DirectDraw to read the graphics card's memory, and Wine then created an OpenGL context for it; that failed in the 32-bit OpenGL bridge, at start and again on the loading screen, and the game waited forever. Its recommended settings now give DirectDraw what it asks without OpenGL; the game still draws with Direct3D 9 through Metal.

### Version
- Updated the application version to 3.3.1 (build 134).
