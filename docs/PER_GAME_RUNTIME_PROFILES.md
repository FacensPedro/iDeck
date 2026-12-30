# Per-game runtime profiles

## Ownership and identity

The profile store remains `WindowsLibraryStore` and its existing
`iDeck-game-profiles.json` persistence. Runtime options are nested under
`WindowsGameProfile.runtime`, so existing game settings remain backward compatible.
Profiles for standalone Windows executables use a canonical, symlink-resolved path
identity rather than only the executable basename. This prevents two games that both
ship `Game.exe` from sharing the same overrides. A legacy filename-keyed profile is
read as a migration fallback and is rewritten under the new identity when saved.

## Per-game fields

- Wine build identifier (the current iDeck IPA only ships the bundled Wine build).
- Allow-listed FEX/Madeira environment overrides.
- Wine DLL overrides, validated before being emitted as `WINEDLLOVERRIDES`.
- Additional library packages (D3DX9, D3DX10, D3DX11, HLSL compiler, X3DAudio,
  XAPOFX), taken from Microsoft's DirectX End-User Runtime (June 2010), downloaded
  from Microsoft and copied next to the game's program.
- Missing DLLs and wrong-architecture dependencies reported by the existing PE
  dependency scanner, persisted against the active game profile.
- Soft memory planning budget in MiB.
- Last detected PE architecture, graphics API imports, DirectX family and backend.
- Graphics backend preference (Automatic, DXMT, WineD3D, Madeira D3D12, or VKD3D-Proton).

The existing profile already stores launch arguments, resolution, scaling, JIT pool,
CPU count, FEX code-check mode, D3D12 renderer and MetalFX/frame settings.

## Launch behavior

Before launching a direct game executable, iDeck reads its PE machine type and
graphics imports. It records x86/x64/ARM64EC, Direct3D/OpenGL imports and the
corresponding backend classification. The standalone library path also writes the
detected values into the profile JSON; direct store launch paths persist them in
profile-keyed metadata that is overlaid when the profile is reopened. Madeira Dock's
Steam path starts `DockHost.exe` or `cmd.exe`, not the final game executable. iDeck
reads the child processes Wine logs (`NtCreateUserProcess`), takes the one in the
game's install folder (Unreal's `-Shipping` program first, crash reporters and setup
helpers left out) and records its architecture and APIs. From the next start on, the
library packages, the DLL check and the Direct3D routing use that program; the first
start of a game does not know it yet. The actual backend remains governed by the
installed runtime and Wine DLL loading:

- D3D9: WineD3D.
- D3D10/11: DXMT.
- D3D12: Madeira D3D12 or the configured VKD3D-Proton route.
- OpenGL: the current Wine OpenGL/Mesa route.

A profile's backend preference can route D3D10/11 through DXMT or WineD3D and can
prefer one of the available D3D12 renderers when the game's engine exposes a known
API-selection argument. With no engine switch, a game that uses both Direct3D 11 and 12
and should run on 11 gets `d3d12.dll` turned off for the session, but only when neither
its program nor a library next to it imports `d3d12.dll` directly. Games with no switch
that import it, and preferences for Direct3D 12, are left as the game chooses. Explicit
per-DLL overrides take precedence.

A profile's FEX overrides are restricted to known iDeck/FEX variables. DLL names and
override modes are validated to prevent arbitrary environment injection. The previous
game's custom switches are cleared before the next profile is applied, while the
existing per-game CPU and x87 settings remain owned by
`applyMadeiraLaunchEnvironment`.

The memory budget is deliberately soft. iOS controls the actual process memory limit;
iDeck uses the configured budget as a conservative input to its Resource Governor
plan. It does not pretend to impose a hard memory cap on the Wine process.

## Explicit limitations

- Multiple Wine builds are not shipped or selectable yet. A non-bundled Wine build ID
  is logged and safely falls back to the bundled Wine.
- Only the listed library packages can be installed; no arbitrary DLL or framework is
  downloaded. XInput, XAudio2 and XACT stay Wine's own.
- A detected API import is a heuristic, not proof of every runtime API a game may
  dynamically load. The runtime must retain its safe automatic fallback.
- Steam's child process is read from the log while the session runs; a game started by
  Steam gets no engine command-line switch from iDeck.
- Per-game runtime settings are not a substitute for per-game Wine prefixes. The
  current Wine prefix lifecycle remains owned by the existing runtime.

## Reset behavior

The game's settings screen exposes both the existing recommended-settings action and
a full default-profile reset. Reset preserves the profile identity, title and artwork;
it does not delete saves, installed game files or the Wine prefix.