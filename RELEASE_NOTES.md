## What's Changed
### Windows Defender
- d3d9on12.dll, one of iDeck's own Windows libraries, now imports d3d9.dll the ordinary way. It used to find Windows functions by walking the loader's module list and export tables by hand, a technique malware uses, which antivirus heuristics such as Windows Defender can flag inside the IPA.

### Version
- Updated the application version to 3.3.2 (build 135).
