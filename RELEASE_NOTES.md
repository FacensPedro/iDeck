## What's Changed
### Game details
- A game's details now keep only: Game settings, Achievements, its cloud saves and its DLC, below the game's title and actions.
- Game settings opens its own page inside the details, with a Back button at the top left: compatibility, performance, launch arguments, controls, graphics and display, then the game's language and what its store adds (version, update, repair, optional content).
- Achievements opens its own page: Steam games show their achievements; the other stores do not share theirs with iDeck yet, and the page says so While Steam answers, the page says it is loading; it used to stay blank with a black stripe down its middle.
- Tapping a game beside the stores opens its details at the first tap. Before, the first tap only selected it: the page under the shelf changed in the same moment and the details were dropped.

### Controllers
- The controller type is always chosen automatically, from the controller itself: the choice is gone from Settings and from each game. Settings and each game's settings keep only the controller's own settings (stick sensitivity and dead zone).

### Downloads
- Faster downloads on devices with 8 GB of RAM or more, from Epic Games, GOG, Steam and the EA app: more files and chunks in parallel (about half as many again as the first 3.2 builds: Steam 160 chunks at once, Epic 144, EA 32 files and 48 parts of a large file, GOG 16 files with 12 chunks each). Devices with less RAM download fewer at once, so installs take longer but stay within their memory.

### Playing
- While a game runs the screen stays in landscape; the library turns freely again when it ends.
- The X (close) saves battery at once while the game is still exiting: the display is no longer held at its maximum rate, the game draws at most 30 frames a second and the screen may dim again.
- Every game has a black bar at the top, which the picture never covers: it holds the FPS, CPU, RAM, GPU memory and frame time (now shown by default; Show FPS in the game's settings sheet hides them) and the close and settings buttons. The picture is laid out below it in every scaling mode, and touch follows.
- No more bars at the sides of the game, in every game: the picture spans the screen's whole width. A picture shorter than the screen leaves its spare space only at the top, and one taller than the screen fits its height. Touch follows the same picture. Fill and Stretch keep working as before.
- Hold Display at Maximum Rate is always listed: on iPads and iPhones with a 120 Hz (ProMotion) screen it can be chosen; on the others it stays off and locked.

### Games
- Bethesda's launcher no longer shows: Fallout: New Vegas, Fallout 3, Fallout 4 (and VR), Skyrim (original, Special Edition and VR), Oblivion, Morrowind and Starfield start the game itself in every store. Epic's launch points at the game's executable, and a Steam copy gets steam_appid.txt beside the game, so Steam does not reopen the launcher.
- Hollow Knight: the language stays Automatic and is not offered on its page; the game asks for it on its first start.

### Fixes
- iDeck no longer crashes when it closes itself to reopen with the memory free after a game crashed: the benchmark recorder's thread made the exit abort.
- Sonic Adventure 2, Tiny Tina's Assault on Dragon Keep, Borderlands 2 and The Pre-Sequel skip their Launcher.exe, which crashed under Wine before the game started, and start the game itself.
- A program an installer opens as it finishes keeps running: Tor Browser's setup starts the browser at the end, and the session used to end with the installer and close the browser while it loaded.
- Firefox and Tor Browser: JavaScript now runs in the browser's interpreters, and its sandbox is off. Its JavaScript compilers and sandbox stopped it while it loaded under Wine; iDeck sets this up for the browser and its installer, and leaves defaults beside firefox.exe that its own settings can still change.
- iDeck no longer crashes when a launch fails and its Wine log is kept: the date at the top of madeira-log.failed.txt was written through a formatter that crashed inside the system's ICU library (MinecraftInstaller). The log is now copied off the main thread, with a plain date.
- iDeck no longer crashes a moment after a session ends: the runtime's JIT pool warmer kept reading the freed pool, because iDeck could not find the function that stops it.

### Direct3D
- d3d9on12.dll now hands out the ordinary Direct3D 9 object from d3d9.dll (rendered on Metal) instead of answering "not available": a game that creates Direct3D 9 only through the 9-on-12 path now gets it.

### Initial setup
- The Madeira Dock is now installed in the Launchers step, with the EA app and Ubisoft Connect: one Install button sets up the Dock (Steam) first, then the two launchers. Its own step is gone, so setup has one step fewer.

### Library
- The stores and the installed games beside them look cleaner: one card style for every tile (rounded corners, a soft shadow, a clear selected state, a press effect), store icons on a soft gradient, and a quiet divider between the stores and the games.

### Version
- Updated the application version to 3.2 (build 132).
