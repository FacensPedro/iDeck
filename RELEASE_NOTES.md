## What's Changed
### Windows Defender
- The JIT script bundled in the IPA (universal.jitscript) no longer carries two commands nothing sent: one read memory and wrote it at address zero through the debugger, the other answered a legacy protocol. The runtime never asked for them on iOS, and code that writes arbitrary memory through a debugger is what script heuristics such as Windows Defender's Wacatac.B!ml look for. Enabling JIT works as before: attach, prepare the JIT region, detach.

### Version
- Updated the application version to 3.3.1 (build 134).
