// BethesdaINI.swift
// The INI files Bethesda's launchers write before the first start.

import Foundation

/// Bethesda's launchers copy the game's default INI into Documents\My Games\<game>
/// on the first start; the older games (Fallout: New Vegas, Fallout 3, Oblivion,
/// Skyrim) close at once, with no window and exit code 0, when it is missing. With
/// the launcher skipped, iDeck writes them instead (only when they are missing).
enum BethesdaINI {
    struct Game {
        let folder: String        // under Documents\My Games
        let defaultINI: String    // beside the game's executable
        let ini: String
        let prefs: String?
    }

    static let games: [String: Game] = [
        "falloutnv.exe": Game(folder: "FalloutNV", defaultINI: "Fallout_default.ini", ini: "Fallout.ini", prefs: "FalloutPrefs.ini"),
        "fallout3.exe": Game(folder: "Fallout3", defaultINI: "Fallout_default.ini", ini: "Fallout.ini", prefs: "FalloutPrefs.ini"),
        "oblivion.exe": Game(folder: "Oblivion", defaultINI: "Oblivion_default.ini", ini: "Oblivion.ini", prefs: nil),
        "tesv.exe": Game(folder: "Skyrim", defaultINI: "Skyrim_default.ini", ini: "Skyrim.ini", prefs: "SkyrimPrefs.ini"),
        "fallout4.exe": Game(folder: "Fallout4", defaultINI: "Fallout4_Default.ini", ini: "Fallout4.ini", prefs: "Fallout4Prefs.ini"),
    ]

    /// The prefs file the launcher writes after detecting the hardware: windowed at
    /// the session's resolution, the settings it always fills in.
    static func prefs(width: Int, height: Int) -> String {
        """
        [Display]
        iSize W=\(width)
        iSize H=\(height)
        bFull Screen=0
        iAdapter=0
        iPresentInterval=1
        bBorderless=1
        iMultiSample=0
        fDefaultFOV=75.0000

        [Launcher]
        bEnableFileSelection=1

        """
    }

    /// Writes the game's INI files under every Windows user of the prefix that has none.
    static func ensure(game executable: URL, prefix: URL, width: Int = 1280, height: Int = 720) {
        guard let game = games[executable.lastPathComponent.lowercased()] else { return }
        let fm = FileManager.default
        let folder = executable.deletingLastPathComponent()
        let defaultFile = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
            .first { $0.caseInsensitiveCompare(game.defaultINI) == .orderedSame }
            .map { folder.appendingPathComponent($0) }
        let users = prefix.appendingPathComponent("drive_c/users", isDirectory: true)
        let names = ((try? fm.contentsOfDirectory(atPath: users.path)) ?? [])
            .filter { $0 != "Public" && !$0.hasPrefix(".") }
        for user in names {
            let target = users.appendingPathComponent(user, isDirectory: true)
                .appendingPathComponent("Documents/My Games", isDirectory: true)
                .appendingPathComponent(game.folder, isDirectory: true)
            try? fm.createDirectory(at: target, withIntermediateDirectories: true)
            var wrote: [String] = []
            let ini = target.appendingPathComponent(game.ini)
            if !fm.fileExists(atPath: ini.path), let defaultFile, (try? fm.copyItem(at: defaultFile, to: ini)) != nil {
                wrote.append(game.ini)
            }
            if let name = game.prefs {
                let file = target.appendingPathComponent(name)
                if !fm.fileExists(atPath: file.path),
                   (try? prefs(width: width, height: height).write(to: file, atomically: true, encoding: .utf8)) != nil {
                    wrote.append(name)
                }
            }
            if !wrote.isEmpty {
                SteamLog.event("[launch] \(executable.lastPathComponent): wrote \(wrote.joined(separator: ", ")) in My Games\\\(game.folder), as its launcher would")
            }
        }
    }
}
