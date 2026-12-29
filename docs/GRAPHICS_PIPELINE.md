# iDeck graphics pipeline contract

This document describes the graphics paths assembled by the native Madeira build. API translation stays inside Madeira, DXMT, and Wine rather than adding a second renderer to the iDeck host app.

## API routing

| Windows API | Runtime path | Notes |
| --- | --- | --- |
| Direct3D 9 | WineD3D (d3d9.dll) | Wine's D3D9 frontend; required in both ARM64EC and i386/WoW64 farms. It is not a DXMT target in the pinned build configuration. |
| Direct3D 10 | DXMT (d3d10core.dll) | DXMT PE frontend with the native iOS Metal backend. |
| Direct3D 11 | DXMT (d3d11.dll, dxgi.dll, winemetal.dll) | DXMT PE frontends connect to its statically linked iPhoneOS ARM64 renderer. |
| Direct3D 12 | Madeira D3D12 or vkd3d-proton | Selected by the runtime's per-game D3D12 configuration. The Apple Metal shader converter is a separately licensed dependency where required. |
| OpenGL | Wine OpenGL bridge and Mesa OSMesa/Zink path | Separate from the Direct3D frontends; do not route it through DXMT. |

DXMT's current upstream build graph contains the d3d10 and d3d11 subdirectories, not a D3D9 target. The iDeck build must not invent a src/d3d9/d3d9.dll target or claim that DXMT implements D3D9. The D3D9 frontend is supplied by WineD3D and must be present in both 64-bit and WoW64 bundles.

## Graphics work carried by the native dependencies

- DXBC shader translation and Metal AIR shader compilation, including generated air_msad, air_samplepos, and air_tessellation shader headers.
- D3D11 render and compute pipeline creation, texture/resource state, render targets, and command encoding inside DXMT.
- D3D12 translation and resource handling inside Madeira D3D12/vkd3d-proton.
- Shader/pipeline cache integration, including the iDeck DXMT pipeline archive and cache write accounting.
- CPU/GPU ordering through DXMT command-queue fences and bounded waits. The iDeck event-poll patch parks rather than continuously spinning while waiting.
- Dynamic allocation retirement only after the GPU completion sequence allows it; memory pressure reduces retained completed allocations rather than freeing in-flight resources.

These are dependency responsibilities. A second iDeck-owned texture manager, render-target system, shader compiler, or GPU command queue would duplicate state and risk bypassing DXMT resource lifetime and synchronization rules.

## Apple unified-memory policy

Apple GPUs use unified system memory, but shared access does not remove synchronization requirements:

- CPU-written and CPU/GPU-shared staging data uses shared storage where supported.
- GPU-only textures, render targets, and transient intermediates should use private storage when the dependency can populate and consume them on the GPU.
- Memoryless storage is appropriate only for transient tile-local attachments whose contents do not need to survive the render pass.
- CPU access must wait for the relevant GPU work to complete; resource reuse must be keyed to DXMT/Madeira completion fences, not just CPU object lifetime.

See Apple's guidance on [storage modes](https://developer.apple.com/documentation/metal/choosing-a-resource-storage-mode-for-apple-gpus) and [resource synchronization](https://developer.apple.com/documentation/metal/resource-synchronization).

## Build and verification contract

The native build must verify:

1. The iPhoneOS ARM64 DXMT static archive and compiled AIR shader inputs.
2. ARM64 and ARM64EC DXMT frontends for D3D10/D3D11/DXGI/WineMetal.
3. The ARM64EC WineD3D d3d9.dll and the i386/WoW64 d3d9.dll.
4. Madeira D3D12 artifacts and converter prerequisites when the D3D12 profile is selected.
5. PE architecture and required runtime symbols before an IPA can be marked native.

A successful host build verifies artifacts and linkage, not correct rendering in a Windows guest. Final validation still requires on-device tests for D3D9/10/11/12 games, shader compilation, render-target correctness, compute workloads, CPU/GPU synchronization, memory pressure, and clean session shutdown.
