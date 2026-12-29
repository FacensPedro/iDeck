# iDeck

**iDeck** is an experimental Windows game compatibility app for iPhone and iPad, built around the [Madeira](https://github.com/willfaust/madeira) runtime. It brings game libraries, downloads, and Windows game launching together in a native iOS/iPadOS interface.

> **Status:** Under active development. A successful build does not guarantee that a Windows game will launch or run correctly. Windows execution requires a Madeira-native build; interface-only builds cannot run Windows applications.

## How it works

iDeck runs Windows programs on the device itself: there is no streaming and no remote PC. It is not a virtual machine running a full copy of Windows; it translates what a game asks for.

| Layer | What it does |
| --- | --- |
| **FEX** | Translates the game's x86 / x64 processor code to ARM. |
| **Wine (ARM64EC) and WineServer** | Provide the Windows APIs and DLLs the game calls. |
| **WoW64** | Runs 32-bit Windows programs. |
| **DXMT, Madeira D3D12, vkd3d-proton** | Translate Direct3D to Apple's Metal. |
| **Madeira Dock** | Runs the Steam client for Steam games that need it. |
| **JIT (StikDebug or built-in StikJIT)** | Lets iOS run the translated code. |

A session goes like this:

1. You sign in to a store and install a game into iDeck's Windows folder (drive `C:`), or onto an external drive.
2. Before the game starts, iDeck prepares what it needs: the Wine environment, Visual C++ and DirectX files, and settings for known games.
3. JIT is enabled, Wine starts and the game draws through Metal.
4. You play with a game controller, the on-screen controller, touch, or keyboard keys.

After a Windows session, iDeck may have to reopen before it can start the next one.

## Compatibility

### Stores

| Store | In iDeck |
| --- | --- |
| Steam | Sign-in, library, download, play and Steam Cloud saves |
| GOG | Sign-in, library, download and play |
| Epic Games | Sign-in, library, download, play and cloud saves |
| EA app | Sign-in, library, download and play |
| Ubisoft Connect | Sign-in, library, download and play without opening the Ubisoft launcher |
| Rockstar Games | The Rockstar Games Launcher, for Rockstar games; it is not a store page with a library |

Installing your own `.exe` or `.msi` programs is not offered.

### Programs and graphics

| Area | Support |
| --- | --- |
| 64-bit games | Yes |
| 32-bit games | Yes, in builds with WoW64 |
| DirectX 9 | Through WineD3D (`d3d9.dll`) |\n| DirectX 10 and 11 | Through DXMT and Metal |
| DirectX 12 | Through Madeira D3D12, or vkd3d-proton per game when included; more limited than DirectX 11 |
| Vulkan and OpenGL | Per-game options; limited |
| Unreal Engine 4 / 5 | Starts games directly and has an optional performance mode; demanding UE5 games may not run |
| Audio and video | XAudio, XACT, DirectShow and Media Foundation modules |
| Controls | Game controllers, on-screen controller, touch and keyboard keys |

### What does not work

- Games that need Easy Anti-Cheat, another kernel anti-cheat or the Enigma Protector DRM.
- Any game is experimental: it may not start, may show graphics errors or may run slowly. Listing a feature here does not mean every game that uses it works.
- Performance depends on the device's chip and memory, and on heat.

iDeck does not bypass iOS security restrictions or game protections.

## Requirements

- An iPhone or iPad running **iOS/iPadOS 26.0 or later**.
- A correctly signed iDeck IPA.
- A complete **Madeira-native** build to run Windows software.
- Working JIT permissions and a compatible Wine environment when required.

Building from source requires macOS, Xcode with the iOS 27 SDK and the appropriate native toolchains. Some optional graphics components have separate licensing requirements. The on-device pairing library needs Rust ([rustup](https://rustup.rs)): `scripts/build_ipa.sh` builds it; run `rust/ideck-rppairing/build.sh` once before building in Xcode.

## Installation

Download a build from [Releases](https://github.com/FacensPedro/iDeck/releases) and install the IPA with **[Sideloadly](https://sideloadly.io/)**. Complete the initial runtime setup in iDeck before launching Windows games.

### Memory+ (required for Windows games)

Windows games need two memory capabilities from iOS: **Increased Memory Limit** and **Extended Virtual Addressing**. Sideloadly signs iDeck with the capabilities of your Apple ID's App ID, which by default includes only the first one, so you must add them with **[GetMoreRam](https://github.com/hugeBlack/GetMoreRam)**:

1. Install GetMoreRam the same way you installed iDeck (with Sideloadly).
2. In GetMoreRam, sign in with the Apple Account you used in Sideloadly.
3. Open **App IDs**, tap **Refresh** and choose iDeck's App ID.
4. Add the Increased Memory Limit (and Extended Virtual Addressing, if offered).
5. Install iDeck again with Sideloadly, open it and check **Settings › Memory+**. Both entries should show **Active**.

Without these capabilities iDeck cannot start Windows games and shows an "extended memory address space" error.

**Important:** Not every release or CI artifact contains the native Madeira runtime. An interface-only IPA provides the interface but cannot execute Windows games.

## Building

Use [GitHub Actions — iOS Build](https://github.com/FacensPedro/iDeck/actions/workflows/ios.yml) for automated builds. Select a Madeira-native build when Windows game execution is required, and enable WoW64 if you need 32-bit Windows compatibility.

For a local interface-only build on macOS:

```bash
bash scripts/build_ipa.sh
```

Native builds require the Madeira dependencies and supported build configuration. See [Native build documentation](docs/IDECK_MADEIRA_NATIVE_BUILD.md) and [Precompiled runtime](docs/MADEIRA_PREBUILT_RUNTIME.md).

## Troubleshooting

If a game does not start, verify that the installed IPA includes the native runtime, that the Wine environment is prepared and that JIT is active when needed. Review the Wine and iDeck diagnostic logs for the actual error rather than relying on the loading screen alone.

See [Game startup diagnostics](docs/IDECK_GAME_STARTUP_DIAGNOSTICS.md) and [Architecture](docs/ARCHITECTURE.md).

## Credits and licenses

iDeck integrates and adapts work from [Madeira](https://github.com/willfaust/madeira), [FEX](https://github.com/FEX-Emu/FEX), [Wine](https://www.winehq.org/), [DXMT](https://github.com/3Shain/dxmt) and [StikDebug](https://github.com/StikDebug/StikDebug).

See [LICENSES](LICENSES) for applicable licenses and attribution. Proprietary components must only be used or redistributed when permitted by their respective licenses.

## Contributing

Issues and pull requests are welcome. Bug reports should include the device model, iOS/iPadOS version, iDeck build, affected game and relevant diagnostic logs. Remove personal information and account credentials before sharing logs.

---

*iDeck is an independent experimental project and is not affiliated with Valve, Epic Games, GOG, EA, Microsoft or Apple.*
