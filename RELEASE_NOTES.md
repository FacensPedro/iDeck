## What's Changed
### Library
- A sidebar beside the library, with iDeck at its top and a symbol for each tab: Installed games (installed and installing, from every store), Install .exe (choose an installer or a Windows program, and the programs already added), Stores (Steam, GOG, Epic Games and EA app with their libraries) and Settings at the bottom. Its button minimizes it, leaving only that button on screen.
- The store icons are centred above their library.

### Games
- Fallout: New Vegas, Fallout 3, Oblivion, Skyrim and Fallout 4 started without their launcher get the INI files the launcher writes on the first start (Documents\My Games\<game>), only when they are missing. Without them, Fallout: New Vegas closed at once from Steam with no window and no error.
- Sonic Adventure 2 from Steam skips its Launcher.exe and starts the game itself, as from the other stores: Steam's launch went through that Launcher.exe, which crashed under Wine.

### Rockstar Games Launcher
- Rockstar games that need the Rockstar Games Launcher no longer stay on "Installing Visual C++ 2015-2019 Redistributables". iDeck now writes the registry entries Microsoft's Visual C++ 2015-2022 installer leaves (iDeck installs the runtime's files without that installer), so installers that check them go on; and the Visual C++ installers games and launchers bring (vc_redist, vcredist), which never finished under Wine, are not started.

### Windows libraries
- GameInput (gameinput.dll), DirectStorage (dstorage.dll) and DirectML (directml.dll) are now present as stand-ins that refuse their factories, as on a PC without them: a game that only loads them starts and uses its ordinary path (XInput for controllers, plain file reads, no machine-learning effects). Before, the missing DLL stopped it at once. A game that requires one still stops, now with its own error.

### Playing
- Every game has a black bar at the top, which the picture never covers: it holds the FPS, CPU, RAM, GPU memory and frame time (now shown by default; Show FPS in the game's settings sheet hides them) and the close and settings buttons. The picture is laid out below it in every scaling mode, and touch follows.

### Downloads
- Faster downloads on devices with 8 GB of RAM or more: Steam fetches 160 chunks at once, Epic 144, the EA app 32 files and 48 parts of a large file, GOG 16 files with 12 chunks each, about half as many again as 3.2. Devices with less RAM are unchanged.

### Game details
- Achievements: while Steam answers, the page says it is loading; it used to stay blank with a black stripe down its middle. The Game settings page also spans the whole width.

### Version
- Updated the application version to 3.3 (build 133).
