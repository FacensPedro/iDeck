# Cloud-provider folders for Steam game installs

## What this change provides

iDeck can use a folder selected from the iOS Files document picker as the destination for new Steam game data. When a provider exposes its storage in Files, the user can select a folder from iCloud Drive, Google Drive, OneDrive or Dropbox and mark it as the destination for new installs.

The selected folder is granted through a security-scoped bookmark. Before Wine starts, iDeck reopens the bookmark and links the provider folder into the Windows prefix. New Steam game data is placed under:

```text
<selected folder>/iDeck Games/Steam/<game install directory>
```

Steam app manifests, depot manifests, resume journals and the Wine prefix remain in iDeck's local container. The game directory itself is placed in the selected provider folder.

## Install and I/O path

1. The user enables the provider in the iOS Files app, if required.
2. In iDeck, open Settings > Storage & Downloads > Cloud storage and external drives.
3. Add a folder from Files and enable **Install new games here**. iDeck mounts the selected provider folder again as part of the Steam install action, so the initial download does not depend on having started Wine first.
4. iDeck prepares the per-game directory under `iDeck Games/Steam` and links it into the existing Steam library path.
5. The Steam depot downloader downloads, decrypts and verifies chunks, then writes them at their manifest offsets.
6. Depot file resize, verification reads and random-offset writes run through `NSFileCoordinator`, allowing the File Provider implementation to coordinate access and publish changes.
7. The Steam install manifest is committed only after the depot installation completes.

If a selected install destination is not mounted, iDeck fails the install with an error instead of silently downloading the game into the device's local prefix.

## Important platform limits

This is provider-backed folder storage, not a kernel-mounted remote block device. iOS does not expose a general-purpose remote POSIX disk interface to third-party apps. Each File Provider extension controls its own materialization, caching, synchronization and upload behavior.

Consequently:

- iDeck does not guarantee that a provider will keep every byte exclusively remote.
- A provider may stage or cache large files locally while a game is installed, updated or read.
- The Files interface does not guarantee HTTP Range access or partial reads for every provider.
- Runtime reads made by Wine/FEX go through the provider's filesystem implementation. A provider may materialize an entire file when Wine opens or maps it.
- The iCloud, Google Drive, OneDrive and Dropbox integrations are available only when the corresponding provider exposes the selected folder in Files and grants iDeck access.
- A cloud folder can be slower or less reliable than local APFS or a directly attached external SSD. Downloads and gameplay require the provider to be reachable for data that is not cached.

A true remote-only streaming filesystem with explicit block cache, HTTP range reads and remote write sessions needs provider-specific APIs and authentication, plus changes to Wine's native file-I/O and memory-mapping paths. That is not claimed by this change.

## Verification status

Host regression tests check the Files bookmark path, Steam destination selection, coordinated depot I/O and the user-visible limitations. Real provider behavior still requires device testing with each provider app installed and its Files integration enabled.
