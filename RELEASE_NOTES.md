## What's Changed
### Windows Defender
- The JIT script bundled in the IPA (universal.jitscript) no longer carries two commands nothing sent: one read memory and wrote it at address zero through the debugger, the other answered a legacy protocol. The runtime never asked for them on iOS, and code that writes arbitrary memory through a debugger is what script heuristics such as Windows Defender's Wacatac.B!ml look for. Enabling JIT works as before: attach, prepare the JIT region, detach.

### PlayStation
- PlayStation, PlayStation 2 and PlayStation 3 games are supported. They are added from the same + tile as .exe files and Xbox games, and iDeck tells the console from the game itself (SYSTEM.CNF on a PS1 or PS2 disc, PS3_GAME on a PS3 one). Their emulators download from their projects on first use and run under Wine: DuckStation (PS1), PCSX2 (PS2) and RPCS3 (PS3).
- Files: .chd, .iso, .bin, .img, .pbp, .cue, .m3u and .cso, a .zip or .7z with them (a .cue keeps its tracks beside it), and a PS3 game folder (picked as a folder, or inside a .zip or .7z).
- Settings › Consoles › BIOS: the same Install BIOS button recognises a PS1 BIOS (512 KB) and a PS2 BIOS (4 MB). The PS3 system software downloads from Sony's update server with the download symbol on its row. The page shows no line after an install (the rows say what is installed), only a failure.
- PlayStation games show their box art (libretro's, by name) and open the same game page as other games, with the serial and the emulator.

### Controller
- The virtual controller matches the game: a DualShock with analog sticks for PS1 games (the emulator's pad starts in analog mode), a DualShock 2 for PS2 games and a DualShock 3 for PS3 games, with △ ○ ✕ □, L1/L2/R1/R2, SELECT, START and ANALOG or the PS button. Windows games (Steam, GOG, Epic Games, EA app, .exe) and Xbox games keep the Xbox controller.
- Settings and the in-game settings call it Virtual controller.

### Automatic saves
- Console games keep their saves by themselves: every emulator runs portable, and its memory cards, save states and game saves stay when it is downloaded again. PS1 and PS2 games save their state when they close and continue from there at the next start.

### Windows runtime
- Missing DLLs: a DLL whose component is not downloaded yet is now downloaded before the game starts (up to three minutes), instead of the game failing once and getting it at the next start. A dropped download is tried again, three times in all.
- On a jailbroken iPhone or iPad, iDeck needs neither StikDebug nor GetMoreRam: when the system already lets iDeck run generated code, Wine's JIT pool is made by iDeck itself, and Memory+ is read from the app's own signature (also on a TrollStore install). Settings shows Jailbreak detected.
- JIT: the pool iDeck makes on a jailbreak first releases the placeholder iDeck holds above the executable window from start, and hands that window to Wine, as the debugger's pool does; without it no address there was free and the pool could not be made. The JIT status check reuses the one debugger check instead of its own copy.
- Unused code removed (about 790 lines): the old remote JIT server client, which nothing called and every launch passed along, Steam beta branches, DLC switches and Workshop downloads that nothing reached, the old mixed library list, the unused controller API list, GetMoreRam's step list and their 19 unused translations.

### Steam
- The Steam account stays connected in the library:
  - A failed heartbeat now counts as a lost connection and the session connects again. Before, it only stopped the heartbeat, the session stayed "connected" on a dead socket, and everything after it failed until iDeck was reopened.
  - Back in front, iDeck checks the connection: iOS closes sockets in the background without always saying so, and the library then failed with "Disconnected from Steam". A connection quiet for a while is checked the same way before it is used.
  - Closing a connection no longer reaches the one a reconnect has opened since: that late close dropped fresh connections.
  - Loading the library tries three times, 2 s and 5 s apart, on any passing network problem (only a timeout, once, before). With games on screen, a failure keeps them and loads again in a minute; while a game runs (iDeck's connection is closed then for Valve's client) the library waits, and loads again when the game ends.

### EA and Ubisoft DRM
- Steam's copies of EA games start: Steam opens them with steam2ea:// (older ones link2ea://), which only the EA app answers, so the game closed at once. Before such a game starts through Steam, iDeck now finds its offer in the signed-in EA account by the content id in the game's own EA manifest, prepares its EA session as for the EA app library (the licence EA grants that account for this device, the EA app's registry keys and environment, and the local service the game talks to), and registers steam2ea:// and link2ea:// to start the game. SteamOS does this with the EA app; DroidDeck does it without, as iDeck now does. Sign in to the EA app in iDeck, with the EA account linked to Steam. Without a sign-in or an offer, Steam's own path runs as before.
- Ubisoft games find what their DRM asks for. Ubisoft's loaders (uplay_r1_loader, upc_r2_loader) get the game's ticket from Ubisoft Connect, signed in with your account, and iDeck keeps both as Ubisoft ships them. Before a Ubisoft game starts (from the Ubisoft library or through Steam), iDeck writes Ubisoft Connect's uninstall entry, which older games check first ("Uplay account is required" without it), and its InstallDir, and turns DirectComposition off for Ubisoft Connect's window, which Wine did not draw, so nobody could sign in. A game that needs Ubisoft Connect while it is not installed says so instead of failing.

### Consoles
- Settings › Consoles › BIOS installs the Xbox system files with one button, Install BIOS: pick the files together, or a .zip or .7z with them, and iDeck recognises each one (the boot ROM by its 512 bytes, the BIOS by its size, the hard disk by its .qcow2 image) and puts it in its place. The rows only say Installed or Missing, and the boot ROM is called Boot ROM. Before, each file had its own + button, and the picked file was dropped, so the row stayed on Missing.
- Downloading an emulator again no longer deletes the Xbox system files added in BIOS.
- Importing an Xbox or Xbox 360 game from a .7z or .zip no longer closes iDeck: the game was unpacked on the app's main thread, the screen froze and iOS ended the app. It now unpacks in the background, Installed games says "Importing <file>..." meanwhile, the unpacked image's pages are written to storage as it is decoded so it does not fill memory, and the unpacked file is moved into place instead of copied.
- An Xbox or Xbox 360 game in a non-solid .7z unpacks when it is not the archive's first file: the block's position was counted twice, and the unpacking failed.
- Console games, BIOS files and emulator downloads in a .zip unpack fully: the .zip reader was the IPA installer's, which kept only an app's files and refused archives over 4 GB.
- .7z and .zip files unpack faster. A .7z block coded with LZMA or LZMA2 (the usual case) is decoded in 4 MB pieces straight to its files, with each file's checksum taken as it is written: one pass, instead of a mapped image that was synced every half second and read again for the checksum. A .7z with several blocks decodes them in parallel, and a .zip inflates several of its files at once (up to 4 threads).
- A .zip or .7z is deleted once its game or system files are in place, so it no longer takes the space twice. An archive that held nothing iDeck could use stays.
- BIOS files inside a .7z install: each was unpacked into a folder that did not exist, and was dropped without a word.
- Xbox and Xbox 360 games show their box art again. Each game now has several sources, tried in order: for Xbox, MobCat's original Xbox list (covers found by the title ID on the disc), then libretro's box art by name; for Xbox 360, Microsoft's box art by title ID, then libretro's by name. Games already added look their covers up again; one with none found tries again a day later.
- Xbox and Xbox 360 games open a page like a store game's: cover, title, size, Launch, Game settings (the same settings as other games) and Remove, plus the console, the title ID and the file. Before, a tap started the game at once.

- When a console game's session ends, the emulator's own log (xenia.log and the others) goes into iDeck's log, so Bugs & logs says why an emulator stopped ("Unhandled Exception in Xenia" names no cause on screen).

- RPCS3 starts: its Qt 6 imports Windows' own ICU (icuuc.dll), which Wine lacks, and it stopped at once (c0000135). The first time a Qt 6 emulator (RPCS3, PCSX2, DuckStation) starts, iDeck downloads the Unicode project's ICU for Windows and writes icuuc.dll and icuin.dll beside it, which forward each function to that ICU. RPCS3's LDAP library (wldap32.dll), which Wine has but the 64-bit runtime did not carry, is built in.

- A PS3 game's cover is its own picture first, PS3_GAME/ICON0.PNG from the disc image or the game folder, as RPCS3 shows it (RPCS3 looks nothing up online); libretro's box art comes after it. Games added before read theirs once.
- Nothing is written on a console game's cover any more: no title over a picture that did not load, no console name on the plain tile; the name stays under the tile.

- .zip files: names from Windows' zips (DOS code page 437, accented letters) are read as such; two entries whose names came out alike no longer fail the whole archive; and a failure says which file and why (incomplete or split .zip, data that does not inflate, storage full, encryption or Deflate64) instead of "The .zip file is damaged" for all of them.

### Library
- iDeck runs in landscape only, in the library as in a game.
- Installed games shows larger game tiles and larger game names.

### Achievements
- A Steam game's achievements page lists every achievement of the game, with its description, and a trophy on the right of the ones you unlocked; the ones you have not unlocked have none and show their grey icon. The unlocks are read with your Steam sign-in, and the page says how many of them you have.

### Games
- Bully: Scholarship Edition no longer stays on its loading screen. Besides Direct3D 9, the game opens DirectDraw to read the graphics card's memory, and Wine then created an OpenGL context for it. The 32-bit OpenGL bridge handed Wine the game's context as a 32-bit address, without the base of the 32-bit program's memory on iOS, and the write faulted at start and again on the loading screen; the game then waited forever. The bridge now converts every 32-bit address it receives (contexts, sync objects, pbuffers, and buffer offsets kept as offsets) with Madeira's own patch, which replaces iDeck's partial conversion. Bully's recommended settings also give DirectDraw what it asks without OpenGL; the game still draws with Direct3D 9 through Metal.
- 32-bit OpenGL games and programs (wined3d, older engines) benefit from the same bridge fix.
- Sonic Adventure 2 no longer closes on start: its 32-bit launcher writes a debug message (OutputDebugString), and the raise behind it came back with no place to continue, so the launcher died on an illegal instruction (0xC000001D). A debug message from a 32-bit program now returns to it at once, as on Windows without a debugger.
- On iPad, iDeck asks for full screen so it can stay in landscape: in a resizable window iPadOS did not allow it.
- The Wine log of the last failed launch is kept inside iDeck, for Bugs & logs, instead of as madeira-log.failed.txt in the Files app; the file earlier versions left there is removed.

### Version
- Updated the application version to 3.3 (build 134).
