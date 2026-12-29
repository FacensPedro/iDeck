# WineMetalGL evaluation for iDeck

## Decision

WineMetalGL is a separate OpenGL-to-Metal implementation. It is not a replacement
for DXMT, WineD3D, or Madeira's Direct3D 12 frontend. The appropriate integration
boundary is an optional OpenGL backend selected only for games that use
`opengl32.dll`.

Do not enable the WineMetalGL DLL override or bundle a renamed `winemetal.dll`.
The current iDeck payload's `winemetal.dll` is part of the existing DXMT/WineMetal
integration and is not WineMetalGL's Wine module.

## Architecture comparison

| Area | Current iDeck runtime | WineMetalGL |
|---|---|---|
| Direct3D 9 | WineD3D | Not provided |
| Direct3D 10/11 | DXMT -> Metal | Not provided |
| Direct3D 12 | Madeira D3D12 / VKD3D-Proton path | Not provided |
| OpenGL | Existing Wine OpenGL bridge, Mesa OSMesa/Zink and MoltenVK paths | Dedicated OpenGL 1.0-4.6 and GLES 2-3.2 implementation translated to Metal |
| Shader path | DXBC/DXIL and backend-specific shader compilation | GLSL -> glslang/SPIR-V -> SPIRV-Cross -> MSL |
| Wine integration | Existing iDeck/Madeira Wine bridge and prefix configuration | Wine PE module plus Unix-side module and a Metal core behind a driver ABI |
| GPU resource model | DXMT/Madeira owns Direct3D resources and synchronization | WineMetalGL core owns GL state, resources and draws on Metal |

WineMetalGL's documented core is `libwinemetalgl.dylib`; its Wine-facing components
include `winemetalgl.dll`, `winemetalgl.so`, and a forwarding `opengl32.dll`.
The core and the Wine module are distinct deliverables and must be staged for the
correct guest and host ABIs.

## iOS and iDeck compatibility gates

The upstream project documents an iOS staging script for the ARM64 core. That
alone does not provide the Wine modules required by iDeck. The Wine module build
documentation has historically described an x86_64 Wine target; upstream README
material also describes newer ARM64 Wine support. These statements are not enough
to establish that the exact current release provides all of the following iDeck
artifacts:

- ARM64 Unix core linked for iOS (not macOS).
- Wine ARM64EC PE module for x64 guests.
- Wine i386 PE module for WoW64 guests.
- Correct Wine Unix-side ARM64 and WoW64 entry points.
- Driver ABI compatibility with the pinned Madeira Wine fork.
- A safe per-prefix `opengl32.dll` forwarding override.
- A build and licence manifest for all vendored shader dependencies.

Until those artifacts are built and validated, the existing OpenGL path must remain
the fallback. Do not replace the existing `opengl32.dll`, Wine OpenGL bridge, or
Zink configuration based only on the presence of a Metal core library.

## Proposed integration sequence

1. Pin an upstream WineMetalGL commit and record the LGPL-3.0-or-later and vendored
   dependency notices in the IPA's licence manifest.
2. Build and test the iOS ARM64 core with the upstream iOS staging script.
3. Port/build the Wine-facing module for the exact Wine 11.4 Madeira fork and all
   three guest lanes (ARM64EC, i386 WoW64, and native ARM64 where applicable).
4. Add a dedicated `opengl = winemetalgl` per-game runtime option. It must not
   affect DXMT or D3D12 DLL routing.
5. Install the forwarding `opengl32.dll` into a game-specific Wine prefix only
   after the correct module is present and verified.
6. Add host ABI audits, OpenGL conformance tests, shader correctness tests, GPU
   synchronization tests, and on-device tests on supported iOS devices.
7. Keep Wine OpenGL/Zink as a reversible fallback when WineMetalGL cannot start
   or a game depends on an unsupported OpenGL feature.

## Current iDeck status

This document is an architecture evaluation, not a claim that WineMetalGL has been
integrated. iDeck currently has a separate Wine OpenGL bridge patch and Mesa
OSMesa/MoltenVK assets; its existing `winemetal.dll` must not be mistaken for
WineMetalGL. The integration is blocked on producing and validating the matching
Wine modules and their iOS/ARM64EC/WoW64 ABI.
