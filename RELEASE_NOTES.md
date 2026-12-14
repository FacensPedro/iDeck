## What's Changed
### 32-bit games
- A 32-bit program gets its own exceptions again. In a 32-bit process the ARM64EC ntdll handed an exception to WoW64 only through an x64 thunk, which needs the x64 emulator that such a process does not load, so the step was skipped: the 32-bit translator never turned the fault into the program's exception, and a program that handles its own faults died instead (Sonic Adventure 2 on a null read, c0000005; Ubisoft Connect, needed by Assassin's Creed IV Black Flag, on its own breakpoint, c000001d). ntdll now calls WoW64 directly with the ARM64 context, as Wine does on an ARM64 host, and passes the program's exception to its 32-bit dispatcher. MADEIRA_WOW_DIRECT_EXCEPTIONS=0 turns it off; the Wine log shows [wow-direct] for each exception passed.

### Consoles
- Xbox 360: covers are the ones XeniOS shows (x360db's box art, by the game's title ID, or by name without one); games added before are looked up again.
- Xbox 360: games run exclusively through Xenia (XeniaCore.framework, built from the XeniOS fork for iOS), embedded in iDeck and using its native Metal renderer and ARM64 translator. Windows Xenia under Wine is no longer used as a fallback. Xenia shares iDeck's process-level JIT permission: if JIT is already active, it starts directly; otherwise iDeck requests JIT with the method chosen in Settings before launching. When the game exits, iDeck returns to the library.
- JIT menu, as Madeira's: Settings › JIT & Debugging picks Automatic, StikDebug or Built-in StikJIT, and JIT setup holds the pairing, LocalDevVPN and each method's checks. The initial setup offers each way in with its steps. iDeck does not change methods by itself after a failure; Hedgehog returns to iDeck once its debugger is attached.
- On iOS 27, Built-in StikJIT can pair the device from iDeck itself, without a computer (Settings › Privacy & Security › Developer Mode › Pair with iDeck), using the pairing library ported from Madeira (Rust, idevice).
- Xbox and Xbox 360 games show their name only: the file name's region, languages and dump tags ("(USA, Europe) (En,Fr,De,Es,It)") are left out.
- A .zip or .7z iDeck unpacks (a game or system files) is kept: 3.3 deleted it once its contents were in place.
- A game being imported is a tile on the Installed page with its name (without .zip or .7z) and the unpacking's percentage, read from the .7z and .zip unpackers as they write. If iDeck is closed during the import, the game is still there when it opens again and its import starts over. A .zip holding one disc image is unpacked once, not twice.
- Uninstalling a console game no longer closes iDeck: the game leaves the list at once and its files are deleted in the background.
- Nothing is written on a console game's cover any more: no title over a picture that did not load, no console name on the plain tile; the name stays under the tile.
- When a console game's session ends, the emulator's own log (xenia.log and the others) goes into iDeck's log, so Bugs & logs says why an emulator stopped ("Unhandled Exception in Xenia" names no cause on screen).

### .zip files
- Names from Windows' zips (DOS code page 437, accented letters) are read as such; two entries whose names came out alike no longer fail the whole archive; and a failure says which file and why (incomplete or split .zip, data that does not inflate, storage full, encryption or Deflate64) instead of "The .zip file is damaged" for all of them. A file iCloud Drive (or another provider) has not finished downloading is downloaded first; a .zip unpacked in the temporary folder no longer fails on every file as an "unsafe path"; a .7z or RAR with a .zip name is recognised by its first bytes (a .7z is unpacked as one, a RAR says so); and a .zip without its central directory (a download cut short) is unpacked from its entries' own headers, as far as they go.

### Store games
- Games with Capcom's Enigma Protector DRM cannot be installed, as with Easy Anti-Cheat games: Resident Evil (1996), Resident Evil 2 (1998), Resident Evil 3: Nemesis, Resident Evil 5, Dino Crisis and Dino Crisis 2, Monster Hunter Rise, Monster Hunter Stories and Stories 2: Wings of Ruin, Ghost Trick: Phantom Detective, Dead Rising Deluxe Remaster, Onimusha: Warlords and Onimusha 2: Samurai's Destiny, Street Fighter 30th Anniversary Collection, the Mega Man Zero/ZX, Battle Network Vol. 1 and Vol. 2 and Star Force Legacy Collections, Apollo Justice: Ace Attorney Trilogy, Ace Attorney Investigations Collection, MARVEL vs. CAPCOM Fighting Collection: Arcade Classics, Capcom Arcade Stadium and Capcom Arcade 2nd Stadium, Capcom Fighting Collection 2, STRIDER and Breath of Fire IV. They are matched on their whole title, so other games of the same series stay installable; the plain names Resident Evil, Resident Evil 2 and Resident Evil 3 are blocked only on GOG, where the classics are sold, since Steam uses them for the 2002 remaster and the remakes. Steam games listed by Steam's "Enigma Protector" curator are blocked too: iDeck reads that list from Steam once a week, so a game added there is blocked without an iDeck update.

### Steam
- Steam's copy of an EA game that iDeck cannot give its EA session (not signed in to EA in iDeck, or the EA account does not have the game because it is not linked to Steam) says so and how to fix it before starting, instead of Windows' "There is no Windows program configured to open this type of file" (Burnout Paradise Remastered). A Steam copy linked to the EA account is now found: iDeck looked for it only among the games bought in EA's own store, while EA lists a Steam purchase under its Steam storefront (with its own offer per edition), so a linked Burnout Paradise Remastered was still reported as missing from the EA account.
- "Your Steam sign-in is no longer valid" no longer comes at Steam's first refusal: iDeck asks Steam for a renewed sign-in (as Valve's client does; its game sessions renew the account's token) and tries once more on another server, keeping the renewed token. The message stays only when Steam refuses the sign-in itself.

### Recommended settings
- A game built for AVX/AVX2 gets AVX translation from its first start: iDeck reads the game's program once (a compiler that targets AVX leaves VZEROUPPER after every function using the 256-bit registers) instead of waiting for the game to stop on an illegal instruction and turning it on at the next start. Steam games started through Valve's client are read by the largest program in their folder.
- A game started through Steam's own client (Madeira Dock) gets its recommended settings again: the launch passed only the game's folder, and the settings were looked up by folder only with an App ID, so every such game ran with the standard ones. Bully: Scholarship Edition stayed on its loading screen without its DirectDraw setting (no OpenGL); Assassin's Creed IV Black Flag and the others were affected too.
- Bully: Scholarship Edition has sound: it plays everything through XACT 3.1, and Wine's own XACT gave it only silence. Its recommended settings now put Microsoft's XACT 3.1 and XAudio2 2.1, from the DirectX runtime iDeck already downloads from Microsoft, in the prefix and have Wine use them for Bully.exe only. The DirectX runtime's DLLs are unpacked again (the unpacker refused a list of more than 64 names, and the runtime's is 91, so none were unpacked and every game that needed one went without it).

### Library
- Every game starts with its helper processes kept running (a launcher, the game it starts, a program it waits for), as installers already did; the game's "Keep helper processes running" switch is gone.
- The library has a plain black background on every page: the selected game's cover no longer sits behind it.
- The library is one tab, with Home (the installed games) and Library (the stores) chosen at the middle of its top; it opens on Home. Home groups games by Windows, Xbox and Xbox 360: a category shows once it has a game (the first Xbox game adds Xbox), and each can be minimized.
- Updates is a tab of the sidebar instead of a page in Settings.

### Consoles (0.4.1)
- Xbox 360: Xenia uses iDeck's own on-screen controller (the same one Windows games get) instead of XeniOS's overlay, when the core carries the hook (patches/xenia/xenia-ideck-pad.patch; the core must be republished) and no hardware controller is connected.
- Xbox 360 covers load for games imported from an archive.
- The quit button of Xenia closes iDeck, since these cores own the process and cannot hand it back.
- Xbox 360: iDeck keeps a 512 MB run below 8 GB free for the core from launch (Xenia refused to start once downloads and store setup had fragmented it); a Windows session or a console core takes it back.

### Setup (0.4.1)
- First-run setup, closer to Madeira's: a welcome page that lists the steps ("Get started" or "Skip setup"), LocalDevVPN and JIT first, "Step N of M" instead of the step bar, and the system's light or dark colours. The JIT page shows whether StikDebug and LocalDevVPN are installed and no longer repeats the pairing-file, "opens StikDebug when you play" and "JIT lets iDeck run Windows code" messages. Opening the StikDebug page chooses it, so there is no "Use StikDebug" button.

### Removed: Xbox 360 (0.4.1)
- Xbox 360 emulation is removed: XeniaCore, the Xenia build and its patches, the + tile and the console import (and its .zip/.7z/.rar unpacker), the Xbox 360 category, the 512 MB core-room reservation and the native-core JIT path. The IPA no longer embeds XeniaCore.framework. Games already imported stay in iDeck's folder and can be deleted from Files.

### Library (0.4.1)
- The Home tab no longer has the Home and Library buttons at its top. The store symbols (Steam, GOG, Epic, EA) sit under Home in the sidebar and open each store's page.
- Windows programs are no longer installed from a .exe or .msi file; the + tile is gone with the Xbox 360 removal.

### Sound (0.4.1)
- More audio modules in the x64 runtime: the MP3 ACM codec (l3codeca), CD-audio and AVI MCI drivers, the ACM and WDM audio drivers, kernel-streaming proxies (ksuser, ksproxy), DirectPlay Voice, and Windows Media / Media Foundation readers (wmasf, wmvcore, wmp, mfreadwrite, mfsrcsnk). A module that does not build is left out and reported by the build.
- XACT: iDeck creates the folder it copies Microsoft's XACT into and logs why a module could not be placed (not cached, invalid file, copy error).
- More Windows sound DLLs in the x64 runtime: DirectMusic (dmusic, dmime, dmband, dmcompos, dmloader, dmscript, dmstyle, dmsynth, dswave, dsdmo), msdmo, the MP3 and WMA decoders (mp3dmod, wmadmod), the WAV codecs (msadp32, imaadp32, msg711, msgsm32.acm), midimap and the MCI sound drivers (mciwave, mciseq). A module that does not build is reported and left out; the rest still ship.

### Archives (0.4.1)
- .rar archives are unpacked with UnRAR (in parallel when the archive is not solid), like .zip and .7z.
- Big .zip entries (16 MB and over) are inflated while the previous block is being written, which makes unpacking faster.

### In-game menu (0.4.1)
- The in-game menu is a card like XeniOS's pause menu.
- Edit Controls: each on-screen control can be moved, resized and given its own opacity.
- A Steam game's achievements are shown in the menu.
- Performance overlay (Settings › Graphics & Performance): FPS, GPU time and memory over the game, using Metal's HUD, for Windows games and the cores.

### Fallout: New Vegas (0.4.1)
- xNVSE is installed after the game is installed from Steam, and the game starts with it through nvse_steam_loader.dll.

### Diagnostics
- The DLL check before a start no longer names AMD's Mantle (mantle64.dll, mantleaxl64.dll), which games load only when present, or wldap32.dll, which the runtime carries, as the cause of a crash.
- Bugs & logs: the bug report comes first, in one row with its preview button; each log has its own row with round Preview and Copy buttons; Clear logs stands apart and now also deletes the emulators' logs (Xenia and the others) and every game's session log (the logs folder in Files).
- When a Windows program dies in translated code, iDeck reads the program's bytes at that address from its file on disk and writes them to its log ([guest-code]): the Wine log said "x86 @rip UNREADABLE", and the instruction the 32-bit runtime did not handle (Ubisoft Connect's upc.exe, always at the same place) stayed unknown.
- A program of a session that dies in translated code while the game keeps going (Ubisoft Connect's upc.exe under Assassin's Creed IV Black Flag) gets its [guest-code] bytes too, not only a launch that failed; and the 32-bit runtime logs each exception it does not hand to the 32-bit program, and why ([wow-rtcs]). upc.exe stops on a breakpoint instruction (int3) that reaches the system as an illegal instruction instead of reaching the program, and these lines show where it is lost.
- When iOS closes iDeck while it is in the background with the game paused, the next start says so and does not count it as the game's crash (it said "iDeck stopped while the game ran").
- EA's activation log in iDeck's log leaves out the page's style rules, comments and table header, so only its rows show.

### Builds
- A pull request builds the same native IPA as main (FEX, Wine, DXMT and Direct3D 12 included, under the same approval), so the IPA can be tried before the merge.

### WoW64 and JIT
- WoW64 is part of every native build; x64-only packages are no longer supported.
- The default JIT method is Automatic: StikDebug when it is installed, otherwise the built-in StikJIT.
- The diagnostic report shows the state of the native runtime.

### Removed
- Original Xbox support (DukeX's core, the Settings › Consoles › BIOS page and the xiso/xbe formats) was removed. Game files already under ROMs/Xbox stay where they are but are no longer listed.
- PlayStation, PlayStation 2 and PlayStation 3 support was removed.
- Hedgehog support was removed: JIT is enabled through StikDebug or the built-in StikJIT, and a saved Hedgehog choice becomes Automatic.

### Version
- Updated the application version to 0.4.1 (build 139).


### Steam, Wine and launch lifecycle
- Steam now uses a stable, installation-local machine identity instead of deriving its client identity from the device's changeable display name. This keeps the same iDeck installation recognizable across launches.
- Each Wine prefix now stores a persistent iDeck identity in `.ideck-prefix-id`; the normalized prefix path and identity are recorded in the runtime log for diagnostics.
- Session cleanup now waits for the Wine worker, wineserver and native runtime cleanup to finish before discarding the active session identity. A launcher process exiting by itself no longer causes an active guest session to be treated as finished.
- EA's `DisplayName field missing from registry` activation dialog is reported as an EA product activation/registry-metadata problem. iDeck does not fabricate product ownership, entitlement or licence registry values.
- The no-first-frame diagnostic now distinguishes a running Wine worker from graphics presentation readiness and records whether the native display is linked and the frame-present counter is available.

### Dependency scanning
- PE import parsing now deduplicates imported DLL names with a set, avoiding repeated linear searches while parsing x86 and x64/ARM64EC executables.
- Dependency traversal uses an indexed queue instead of repeatedly removing the first array element.
- Game-folder DLL resolution caches case-insensitive directory indexes during each scan, and system DLL names are indexed once rather than checking every system folder for every import.
- Host regression tests cover the indexed dependency scanner, persistent Steam/prefix identities, session cleanup ordering and EA activation diagnostics.
