# iDeck

**iDeck** is an experimental Windows game compatibility app for iPhone and iPad, built around the [Madeira](https://github.com/willfaust/madeira) runtime. It brings game libraries, downloads, and Windows game launching together in a native iOS/iPadOS interface.

> **Status:** Under active development. A successful build does not guarantee that a Windows game will launch or run correctly. Windows execution requires a Madeira-native build; interface-only builds cannot run Windows applications.

## Features

- **Game libraries:** Steam, GOG, Epic Games and EA integration, with game management and downloads.
- **Windows compatibility:** Madeira Core with FEX, Wine ARM64EC, WineServer and optional WoW64 support for 32-bit applications.
- **Graphics:** DXMT, WineMetal and Direct3D 12 integration, with graphics options including MetalFX and experimental alternative renderers.
- **Game controls:** Game controller and touch-input support.
- **Runtime setup:** Wine prefixes, Madeira Dock, Wine Mono, Wine Gecko and Visual C++ dependency preparation.
- **JIT:** Hedgehog, StikDebug or the built-in StikJIT (with on-device pairing on iOS 27), for devices and configurations that support it.
- **Diagnostics:** Wine logs, runtime status and troubleshooting information.

Feature availability depends on the build configuration, installed runtime components and device compatibility.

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

## Compatibility and limitations

iDeck uses Madeira's FEX and Wine components to provide Windows compatibility on Apple hardware. DXMT and the Direct3D 12 integration translate supported graphics workloads for Metal. WoW64 supports 32-bit Windows applications when its required components are included in the IPA.

Game compatibility varies. JIT availability, Wine dependencies, DRM, launchers, graphics features, memory limits and iOS restrictions can prevent a game from starting or rendering correctly. iDeck does not bypass iOS security restrictions or guarantee compatibility with individual games.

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
