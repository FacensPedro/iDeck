## What's Changed
### Library
- The sidebar shows iDeck's symbol at its top instead of the name, with the minimize button under it at the same place whether the sidebar is minimized or not. The JIT dot left the sidebar.

### Settings
- Clear logs also deletes the benchmark reports.
- The Done button left Settings (swipe the sheet down to close it), and iDeck's logo replaces the generic controller symbol at its top.
- Stores & launchers is now Stores.
- A Consoles section holds BIOS (formerly Console BIOS under Windows). Xbox 360 reads Included.
- Beside JIT active at the top of Settings, a Memory+ badge says whether both of iOS's memory capabilities are on.

### Game details
- Launch and Uninstall are smaller.

### Consoles
- Xbox and Xbox 360 games, and BIOS files, can be picked as .zip or .7z files: iDeck unpacks the file inside (for a game, its console comes from that file). A .7z is unpacked straight to storage, so a disc image larger than the device's memory comes out too; .7z files using LZMA or LZMA2 (7-Zip's usual methods) are supported.
- iDeck tells Xbox and Xbox 360 games apart by itself: a disc image (.iso) is read for default.xbe (Xbox) or default.xex (Xbox 360), so no question pops up. It asks only for an image that holds neither.
- Xbox and Xbox 360 games show their box art: Xbox 360 games by the title ID on the disc, from Microsoft's own box art; Xbox games by the title name on the disc, from libretro's box art collection. Xbox games also show the title name from the disc.
- Xbox 360 games no longer stop on "Xenia Canary was downloaded, but its program is missing": iDeck looks for the emulator's program by name inside the download instead of one fixed file name.

### Windows Defender
- d3d9on12.dll, one of iDeck's own Windows libraries, now imports d3d9.dll the ordinary way. It used to find Windows functions by walking the loader's module list and export tables by hand, a technique malware uses, which antivirus heuristics such as Windows Defender can flag inside the IPA.

### Version
- Updated the application version to 3.3.1 (build 134).
