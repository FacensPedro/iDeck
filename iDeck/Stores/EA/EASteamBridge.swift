// EASteamBridge.swift
// 3.3: Steam's copies of EA games, started through Madeira Dock (Valve's client).
// Steam starts such a game with steam2ea://launchgame/<appid> (older ones link2ea://),
// which only the EA app handles; iDeck does not run the EA app, so the link went
// nowhere and the game closed. This follows SteamOS/Proton, where the EA app answers
// the link, and DroidDeck (PR #3021), where the link is answered without it:
// - the game's own EA manifest (__Installer/installerdata.xml) gives its content id,
//   program and arguments, and the signed-in EA account's library gives the offer
//   with that content id (a Steam purchase shows there once the EA account is linked
//   to Steam, as the EA app requires too);
// - iDeck prepares that game's EA session exactly as for its EA app library: the
//   licence EA's activation service grants this account for this machine, the
//   registry keys, the EA app's environment and the local service (LSX, 3216);
// - steam2ea:// and link2ea:// are registered in the prefix to start the game's own
//   program, so Steam's link reaches the game.
// Ownership stays EA's decision: a game the account does not own gets no licence and
// its own activation refuses it. Without an EA sign-in, or for a game whose offer is
// not in the account, nothing is changed and Steam's own path runs.

import Foundation

@MainActor
enum EASteamBridge {
    static let schemes = ["steam2ea", "link2ea"]
    /// 3.4: why Steam's copy of an EA game cannot start here, set by prepare(). Without its
    /// EA session, Steam's steam2ea:// link reached no program and Wine said "There is no
    /// Windows program configured to open this type of file" (Burnout Paradise Remastered).
    static var blocker: String?

    /// Prepares the EA session for a Steam game whose folder holds EA's manifest.
    /// Returns a line for the log, or nil when the game is not an EA one.
    @discardableResult
    static func prepare(steamAppID: UInt32, gameFolder: URL) async -> String? {
        removeHandlers()
        blocker = nil
        guard EALibrary.enabled, EALicense.child(of: gameFolder, named: "__Installer") != nil else { return nil }
        let launch: EALibrary.Launch
        do { launch = try EALibrary.launch(folder: gameFolder, catalogPath: nil) } catch {
            return note(steamAppID, "EA manifest without a launcher; Steam's own path")
        }
        let library = EALibrary.shared
        guard library.signedIn else {
            blocker = tr("This Steam game needs the EA app. Sign in to EA in iDeck (Settings › Stores), with the EA account linked to your Steam account, and start it again.")
            return note(steamAppID, "not signed in to the EA app in iDeck; Steam's own path")
        }
        if library.owned.isEmpty, let games = try? await EAAPI.shared.ownedGames() { library.owned = games }
        let contentIDs = Set(EAInstallerData.contentIDs(folder: gameFolder) + [launch.contentID].compactMap { $0 })
        var offer = library.owned.first(where: { $0.contentID.map(contentIDs.contains) == true })
        // 3.4: a Steam purchase linked to the EA account is listed under EA's STEAM storefront,
        // not under EA (the library above), with its own offer per edition; look there too.
        var linkedRead = false
        if offer == nil, let linked = try? await EAAPI.shared.ownedGames(storefronts: ["EA", "STEAM", "EPIC"], everyOffer: true) {
            linkedRead = true
            offer = linked.first(where: { $0.contentID.map(contentIDs.contains) == true })
        }
        guard let offer else {
            // Only when the account's library was read: a failed read is not "not owned".
            if !library.owned.isEmpty || linkedRead { blocker = tr("This Steam game needs the EA app, and the EA account signed in to iDeck does not have it. Link that EA account to your Steam account (EA app › Settings › Connections, or ea.com › Account › Connections), then start the game again.") }
            return note(steamAppID, "no offer with content id \(contentIDs.sorted().joined(separator: ",")) in the EA account "
                        + "(link the EA account to Steam); Steam's own path")
        }
        let drive = EALibrary.drive.standardizedFileURL.path
        let path = gameFolder.standardizedFileURL.path
        guard path.hasPrefix(drive + "/") else { return note(steamAppID, "game folder outside drive_c") }
        let relative = String(path.dropFirst(drive.count + 1))
        let record = EAInstalledGame(
            offerID: offer.id, title: offer.title, folder: relative, buildID: "", version: launch.version ?? "",
            contentID: launch.contentID ?? offer.contentID ?? "", multiplayerID: offer.multiplayerID ?? "",
            launchExe: launch.exe, arguments: launch.arguments, installBytes: 0,
            registryKey: launch.registryKey, registryValue: launch.registryValue)
        do {
            try await library.prepareLaunch(record: record)
        } catch {
            return note(steamAppID, "EA session not prepared (\(error.localizedDescription)); Steam's own path")
        }
        writeHandlers(program: record.windowsInstallPath + "\\" + record.launchExe.replacingOccurrences(of: "/", with: "\\"),
                      arguments: record.arguments)
        return note(steamAppID, "EA session prepared for offer \(offer.id) (content \(record.contentID)); "
                    + "steam2ea:// and link2ea:// start \(record.launchExe)")
    }

    private static func note(_ appID: UInt32, _ text: String) -> String {
        let line = "app=\(appID): " + text
        EALog.event("[ea-steam] " + line)
        return line
    }

    /// HKCR\steam2ea and HKCR\link2ea open the game's program (Software\Classes in
    /// system.reg is HKEY_CLASSES_ROOT for every user).
    static func writeHandlers(program: String, arguments: String) {
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else { return }
        let command = "\"" + program + "\"" + (arguments.isEmpty ? "" : " " + arguments)
        var values: [SteamInstallValue] = []
        for scheme in schemes {
            let key = "Software\\Classes\\" + scheme
            values += [
                SteamInstallValue(hive: .machine, key: key, name: "", data: .string("URL:" + scheme), followsInstall: true),
                SteamInstallValue(hive: .machine, key: key, name: "URL Protocol", data: .string(""), followsInstall: true),
                SteamInstallValue(hive: .machine, key: key + "\\shell\\open\\command", name: "", data: .string(command), followsInstall: true),
            ]
        }
        do {
            try EARegistry.write(values, prefix: MadeiraDock.prefix)
        } catch {
            EALog.event("[ea-steam] link handlers not written: \(error.localizedDescription)")
        }
    }

    /// Takes the handlers away again, so another game's link never starts this one.
    static func removeHandlers() {
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else { return }
        let removed = (try? EARegistry.removeKeys(schemes.map { "Software\\Classes\\" + $0 }, hive: .machine, prefix: MadeiraDock.prefix)) ?? 0
        if removed > 0 { EALog.event("[ea-steam] previous link handlers removed (\(removed) key(s))") }
    }
}

extension EAInstallerData {
    /// Every content id the game's manifest lists (a game may list several editions).
    nonisolated static func contentIDs(folder: URL) -> [String] {
        guard let installer = EALicense.child(of: folder, named: "__Installer"),
              let file = EALicense.child(of: installer, named: "installerdata.xml"),
              let bytes = try? Data(contentsOf: file), let data = parse(bytes) else { return [] }
        return data.contentIDs
    }
}

extension EARegistry {
    /// Removes the keys (and every key under them) from the prefix's registry file.
    /// Returns how many key sections went. Only while no session runs.
    @discardableResult
    static func removeKeys(_ keys: [String], hive: SteamInstallRun.Hive, prefix: URL) throws -> Int {
        let file = prefix.appendingPathComponent(hive == .machine ? "system.reg" : "user.reg")
        let original = try String(contentsOf: file, encoding: .utf8)
        let headers = keys.flatMap { Self.keys(hive, $0) }.map { "[" + text($0, quote: "[]").lowercased() }
        var lines = original.components(separatedBy: "\n")
        var removed = 0
        var index = 0
        while index < lines.count {
            let lower = lines[index].lowercased()
            let matches = headers.contains { lower.hasPrefix($0 + "]") || lower.hasPrefix($0 + "\\\\") }
            guard matches else { index += 1; continue }
            var end = index + 1
            while end < lines.count, !lines[end].hasPrefix("[") { end += 1 }
            lines.removeSubrange(index..<end)
            removed += 1
        }
        guard removed > 0 else { return 0 }
        try Data(lines.joined(separator: "\n").utf8).write(to: file, options: .atomic)
        return removed
    }
}
