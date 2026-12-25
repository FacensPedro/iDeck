# PowerShell 7 for iDeck

iDeck can install the official Windows x64 PowerShell 7 distribution into its Madeira/Wine prefix. The integration is optional and does not replace Windows PowerShell 5.1 or Wine Mono.

## Distribution

- Version: PowerShell 7.6.6 (LTS).
- Asset: \`PowerShell-7.6.6-win-x64.zip\`, published by the PowerShell project.
- SHA-256: \`02fe458be20493fbdf43f61ea20610b811ee6c738ab1676c61b9cfcd1a33c860\`.
- Architecture: Windows x64, executed through iDeck's FEX/Wine x64 translation.
- PowerShell 7 uses the modern .NET/CoreCLR runtime. It is independent of Wine Mono, which provides .NET Framework compatibility.

## Installation

The user installs it from Settings > Windows runtime > PowerShell 7. iDeck downloads the official archive, verifies its SHA-256, extracts it with path and size checks, validates the x64 PE files, and atomically places it at:

\`C:\\Program Files\\PowerShell\\7\`

Wine receives \`C:\\Program Files\\PowerShell\\7\` through \`WINEPATH\`, allowing Windows applications and scripts to resolve \`pwsh.exe\`.

PowerShell is installed inside the Wine prefix, not bundled into the IPA. It can be removed from the same Settings section. Installation and removal are disabled while a Wine process or wineserver is active.

## Scope

This provides PowerShell 7 for x64 Windows programs and scripts under Wine. It does not provide a native iOS shell, a Windows PowerShell 5.1 replacement, or an ARM64 Windows PowerShell build. PowerShell 7 and Wine Mono remain separate runtimes.
