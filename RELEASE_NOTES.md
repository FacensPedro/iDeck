## What's Changed
### Windows Defender
- The JIT script bundled in the IPA (universal.jitscript) no longer carries two commands nothing sent: one read memory and wrote it at address zero through the debugger, the other answered a legacy protocol. The runtime never asked for them on iOS, and code that writes arbitrary memory through a debugger is what script heuristics such as Windows Defender's Wacatac.B!ml look for. Enabling JIT works as before: attach, prepare the JIT region, detach.

### Consoles
- Settings › Consoles › BIOS keeps the file you pick: the picker closed before handing over its result, and the file was dropped, so the row stayed on Missing.
- Downloading an emulator again no longer deletes the Xbox system files added in BIOS.

- Importing an Xbox or Xbox 360 game from a .7z or .zip no longer closes iDeck: the game was unpacked on the app's main thread, the screen froze and iOS ended the app. It now unpacks in the background, Installed games says "Importing <file>..." meanwhile, the unpacked image's pages are written to storage as it is decoded so it does not fill memory, and the unpacked file is moved into place instead of copied.

### Version
- Updated the application version to 3.3.1 (build 134).
