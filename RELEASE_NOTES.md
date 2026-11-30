## What's Changed
### PlayStation 3
- RPCS3 starts: its Qt 6 imports Windows' own ICU (icuuc.dll), which Wine lacks, and it stopped at once (c0000135). The first time a Qt 6 emulator (RPCS3, PCSX2, DuckStation) starts, iDeck downloads the Unicode project's ICU for Windows and writes icuuc.dll and icuin.dll beside it, which forward each function to that ICU. ICU 79's download unpacks (every file of it was refused as "unsafe path: APIChangeReport.html": iOS writes the temporary folder's path two ways, and the check compared them as different). ICU comes from the newest Unicode release that has a Windows x64 build, and the start waits until icuuc.dll and icuin.dll are in place (before, a game could start without them and stop on c0000135). RPCS3's LDAP library (wldap32.dll), which Wine has but the 64-bit runtime did not carry, is built in.
- Encrypted PS3 disc images (as Redump dumps them) are decrypted the way PS3DEC does it: the disc key comes from the .dkey file beside the .iso (or imported on its own, or in the same .zip or .7z; Redump's 16-byte file or 32 hex digits), is checked on EBOOT.BIN, the first file in an encrypted region (PARAM.SFO is in a plain one, so encrypted images were taken as decrypted and RPCS3 got them as they were), and the encrypted sectors are decrypted in place with AES-128-CBC on every core, so no second copy of the image is needed; an interrupted run continues where it stopped. RPCS3 then reads the image. An image already decrypted with PS3DEC (Game.iso.dec or Game.dec) is taken as a PS3 game and kept as .iso, instead of "Choose a Windows .exe or .msi file".
- PlayStation covers load: libretro's box art is fetched straight by the game's name (as Redump names it, then without its language tag, then with its first tag only), following a multi-disc game's "(Disc 1)" link to its picture; it went only through GitHub's API, whose 60 requests an hour ran out, and PS1 games had no cover. Games added before are looked up again.
- A PS3 game's cover is its own picture first, PS3_GAME/ICON0.PNG from the disc image or the game folder, as RPCS3 shows it (RPCS3 looks nothing up online); libretro's box art comes after it. Games added before read theirs once.

### Consoles
- Xbox: covers come first from xemu's own list (the covers xemu.app shows), by the title ID in the game's default.xbe; Xbox games added before are looked up again. A cover that is the whole case scan (back, spine and front) shows its front on the tile, not the back and the spine.
- Xbox 360: covers from XboxUnity by the game's title ID (the source the Xbox 360's Aurora dashboard uses), then Microsoft's own box art, which iOS had blocked over http; games added before are looked up again.
- Xbox 360: Xenia places the console's memory only at a power-of-two address (4, 8, 16 GB and so on), and iOS keeps every one of those for itself; Wine on iOS also reported the last one as mapped when it was not, so Xenia stopped on "Nested Exception". That address is now refused as on Windows, and iDeck says why Xbox 360 games cannot run with this Xenia. Once that happened on a device, an Xbox 360 game says so at once instead of starting Xenia to fail again; Xenia is tried again after 30 days.
- Xbox: xemu starts with the x86 AVX translation on, as Xenia does: its Windows build uses AVX instructions from its first functions, and Halo stopped at once on an unsupported instruction (c000001d). xemu also draws with its Vulkan renderer (MoltenVK): its OpenGL renderer needs geometry shaders, which OpenGL on Metal does not have, and it stopped on its first shader.
- PlayStation: DuckStation (and the other Qt 6 emulators) start: Qt's window plugin asked Windows' colour-management library (mscms) for the screen's profile, and Wine's mscms on iOS called into an empty page (c000001d at once). It is turned off for those emulators; Qt uses it only when present.
- Xbox and Xbox 360 games show their name only: the file name's region, languages and dump tags ("(USA, Europe) (En,Fr,De,Es,It)") are left out.
- A .zip or .7z iDeck unpacks (a game or system files) is kept: 3.3 deleted it once its contents were in place.
- A game being imported is a tile on the Installed page with its name (without .zip or .7z) and the unpacking's percentage, read from the .7z and .zip unpackers as they write. If iDeck is closed during the import, the game is still there when it opens again and its import starts over. A .zip holding one disc image is unpacked once, not twice.
- Settings › Consoles › BIOS, Xbox: the boot ROM is called MCPX and the hard disk image HDD.
- Importing a game no longer turns off Settings › Consoles › BIOS › Install BIOS.
- Uninstalling a console game (a PS1 game with its tracks) no longer closes iDeck: the game leaves the list at once and its files are deleted in the background.
- Nothing is written on a console game's cover any more: no title over a picture that did not load, no console name on the plain tile; the name stays under the tile.
- Settings › Consoles › BIOS: no line after an install (the rows say what is installed), only a failure; the PS3 note says only where the system software comes from.
- When a console game's session ends, the emulator's own log (xenia.log and the others) goes into iDeck's log, so Bugs & logs says why an emulator stopped ("Unhandled Exception in Xenia" names no cause on screen).

### .zip files
- Names from Windows' zips (DOS code page 437, accented letters) are read as such; two entries whose names came out alike no longer fail the whole archive; and a failure says which file and why (incomplete or split .zip, data that does not inflate, storage full, encryption or Deflate64) instead of "The .zip file is damaged" for all of them. A file iCloud Drive (or another provider) has not finished downloading is downloaded first; a .zip unpacked in the temporary folder no longer fails on every file as an "unsafe path"; a .7z or RAR with a .zip name is recognised by its first bytes (a .7z is unpacked as one, a RAR says so); and a .zip without its central directory (a download cut short) is unpacked from its entries' own headers, as far as they go.

### Store games
- Games with Capcom's Enigma Protector DRM cannot be installed, as with Easy Anti-Cheat games: Resident Evil (1996), Resident Evil 2 (1998), Resident Evil 3: Nemesis, Resident Evil 5, Dino Crisis and Dino Crisis 2, Monster Hunter Rise, Monster Hunter Stories and Stories 2: Wings of Ruin, Ghost Trick: Phantom Detective, Dead Rising Deluxe Remaster, Onimusha: Warlords and Onimusha 2: Samurai's Destiny, Street Fighter 30th Anniversary Collection, the Mega Man Zero/ZX, Battle Network Vol. 1 and Vol. 2 and Star Force Legacy Collections, Apollo Justice: Ace Attorney Trilogy, Ace Attorney Investigations Collection, MARVEL vs. CAPCOM Fighting Collection: Arcade Classics, Capcom Arcade Stadium and Capcom Arcade 2nd Stadium, Capcom Fighting Collection 2, STRIDER and Breath of Fire IV. They are matched on their whole title, so other games of the same series stay installable; the plain names Resident Evil, Resident Evil 2 and Resident Evil 3 are blocked only on GOG, where the classics are sold, since Steam uses them for the 2002 remaster and the remakes. Steam games listed by Steam's "Enigma Protector" curator are blocked too: iDeck reads that list from Steam once a week, so a game added there is blocked without an iDeck update.

### Steam
- "Your Steam sign-in is no longer valid" no longer comes at Steam's first refusal: iDeck asks Steam for a renewed sign-in (as Valve's client does; its game sessions renew the account's token) and tries once more on another server, keeping the renewed token. The message stays only when Steam refuses the sign-in itself.

### Recommended settings
- A game started through Steam's own client (Madeira Dock) gets its recommended settings again: the launch passed only the game's folder, and the settings were looked up by folder only with an App ID, so every such game ran with the standard ones. Bully: Scholarship Edition stayed on its loading screen without its DirectDraw setting (no OpenGL); Assassin's Creed IV Black Flag and the others were affected too.

### Library
- The library has a plain black background on every page: the selected game's cover no longer sits behind it.

### Diagnostics
- The DLL check before a start no longer names AMD's Mantle (mantle64.dll, mantleaxl64.dll), which games load only when present, or wldap32.dll, which the runtime carries, as the cause of a crash.
- Bugs & logs: the bug report (copy, preview) comes first; each log has its own row with its size and time and its Copy and Preview buttons; Clear logs stands apart, says how much it frees, and now also deletes every game's session log (the logs folder in Files).
- When a Windows program dies in translated code, iDeck reads the program's bytes at that address from its file on disk and writes them to its log ([guest-code]): the Wine log said "x86 @rip UNREADABLE", and the instruction the 32-bit runtime did not handle (Ubisoft Connect's upc.exe, always at the same place) stayed unknown.
- A program of a session that dies in translated code while the game keeps going (Ubisoft Connect's upc.exe under Assassin's Creed IV Black Flag) gets its [guest-code] bytes too, not only a launch that failed; and the 32-bit runtime logs each exception it does not hand to the 32-bit program, and why ([wow-rtcs]). upc.exe stops on a breakpoint instruction (int3) that reaches the system as an illegal instruction instead of reaching the program, and these lines show where it is lost.
- When iOS closes iDeck while it is in the background with the game paused, the next start says so and does not count it as the game's crash (it said "iDeck stopped while the game ran").
- EA's activation log in iDeck's log leaves out the page's style rules, comments and table header, so only its rows show.

### Builds
- A pull request builds the same native IPA as main (FEX, Wine, DXMT and Direct3D 12 included, under the same approval), so the IPA can be tried before the merge.

### Version
- Updated the application version to 3.4 (build 136).
