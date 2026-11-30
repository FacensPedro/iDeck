// UbisoftConnectSetup.swift
// 3.3: what Ubisoft's DRM needs to find in the prefix, as SteamOS/Proton and DroidDeck
// give it. A Ubisoft game's loader (uplay_r1_loader for older games, upc_r2_loader for
// newer ones) does not check a licence itself: it finds Ubisoft Connect, starts it and
// asks it, signed in with the player's own account, for the game's ticket. iDeck keeps
// Ubisoft's DLLs and Ubisoft Connect as Ubisoft ships them, and fixes what Wine on iOS
// lacked:
// - Older (R1) games look for Ubisoft Connect's uninstall entry,
//   HKLM\Software\[Wow6432Node\]Microsoft\Windows\CurrentVersion\Uninstall\Uplay, before
//   anything else, and said "Uplay account is required" without it (DroidDeck #3236).
// - Ubisoft Connect's window is a Chromium page (UplayWebCore.exe) that draws through
//   DirectComposition, which Wine's dcomp does not present: the window stayed blank, so
//   nobody could sign in. With dcomp off for those programs Chromium draws without it
//   (DroidDeck #2090).
// - The launcher's own InstallDir, which the loader reads to start it.

import Foundation

enum UbisoftConnectSetup {
    /// Ubisoft Connect's programs that draw its window.
    static let webPrograms = ["upc.exe", "UbisoftConnect.exe", "UplayWebCore.exe"]
    /// The DLLs a game ships when it asks Ubisoft Connect for its ticket.
    static let loaderPrefixes = ["uplay_r1_loader", "upc_r2_loader", "uplay_r2_loader"]

    /// Writes the values when Ubisoft Connect is installed and no session runs. Returns
    /// whether the launcher is there.
    @discardableResult
    static func apply(prefix: URL = MadeiraDock.prefix) -> Bool {
        guard let exe = SystemCoordinator.StoreClient.ubisoft.installedURL(prefix: prefix) else { return false }
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else { return true }
        let drive = prefix.appendingPathComponent("drive_c").standardizedFileURL.path
        let folderPath = exe.deletingLastPathComponent().standardizedFileURL.path
        guard folderPath.hasPrefix(drive + "/") else { return true }
        let folder = "C:\\" + folderPath.dropFirst(drive.count + 1).replacingOccurrences(of: "/", with: "\\") + "\\"
        let uninstall = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Uplay"
        var values = [
            SteamInstallValue(hive: .machine, key: uninstall, name: "DisplayName", data: .string("Ubisoft Connect"), followsInstall: false),
            SteamInstallValue(hive: .machine, key: uninstall, name: "DisplayVersion", data: .string("160.0"), followsInstall: false),
            SteamInstallValue(hive: .machine, key: uninstall, name: "InstallLocation", data: .string(folder), followsInstall: true),
            SteamInstallValue(hive: .machine, key: uninstall, name: "UninstallString", data: .string(folder + "Uninstall.exe"), followsInstall: true),
            SteamInstallValue(hive: .machine, key: "Software\\Ubisoft\\Launcher", name: "InstallDir", data: .string(folder), followsInstall: false),
        ]
        values += webPrograms.map {
            SteamInstallValue(hive: .user, key: "Software\\Wine\\AppDefaults\\" + $0 + "\\DllOverrides",
                              name: "dcomp", data: .string(""), followsInstall: true)
        }
        do {
            let changed = try EARegistry.write(values, prefix: prefix)
            if changed > 0 { AppLog.record("[ubisoft-setup] Ubisoft Connect's entries for its games' DRM written (\(changed) line(s))") }
        } catch {
            AppLog.record("[ubisoft-setup] not written: \(error.localizedDescription)")
        }
        return true
    }

    /// Whether the game in `folder` asks Ubisoft Connect for its ticket (it ships one of
    /// Ubisoft's loaders), looked up a few folders deep.
    static func needsConnect(gameFolder folder: URL) -> Bool {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return false }
        for case let url as URL in walker {
            if walker.level > 3 { walker.skipDescendants(); continue }
            let name = url.lastPathComponent.lowercased()
            if name.hasSuffix(".dll"), loaderPrefixes.contains(where: { name.hasPrefix($0) }) { return true }
        }
        return false
    }
}
