// MadeiraOptions.swift
// Madeira's optional switches (env.MADEIRA_*) that iDeck turns on for the games they are for.

import Foundation

/// A switch is a line of the session's per-game config ("env.KEY = 1"). Most are chosen from
/// the game itself (its Steam App ID or install folder, whether it is 32-bit, a Unity player's
/// files); three that only help some crashes are in Settings, off by default.
enum MadeiraOptions {
    static let steamUpdateHoldKey = "env.MADEIRA_STEAM_UPDATE_HOLD"

    // MARK: Settings (off by default)
    static let amdInstructionsStorageKey = "madeiraAMDInstructions"
    static let threadLockStorageKey = "madeiraThreadLock"
    static let sectionDeferStorageKey = "madeiraSectionDefer"
    static let fastTranslationStorageKey = "madeiraFastTranslation"

    // MARK: Games
    static let minecraftDungeonsAppID = 1672970
    static let blackOps3AppID = 311210
    static let overwatch2AppID = 2357570
    static let projectZomboidAppID = 108600

    struct Game {
        var steamAppID: Int?
        /// Lower-case install folder name (the folder under steamapps/common, or the program's own).
        var folder: String
        var executable: String
        var is32Bit: Bool
        var isSteam: Bool
        /// GameAssembly.dll beside the program: a Unity IL2CPP game.
        var isUnityIL2CPP: Bool
        /// A Unity Mono player (<name>_Data/Managed).
        var isUnityMono: Bool
    }

    /// The config lines for one launch. Pure, so the tests can run it.
    static func lines(for game: Game, amdInstructions: Bool, threadLock: Bool, sectionDefer: Bool,
                      fastTranslation: Bool = false) -> [String] {
        var keys: [String] = []
        func add(_ key: String) { if !keys.contains(key) { keys.append(key) } }
        let folder = game.folder.lowercased()
        let exe = game.executable.lowercased()

        // Minecraft Dungeons: startup and sign-in crash guards (ported from zeolsas).
        if game.steamAppID == minecraftDungeonsAppID || folder == "minecraft dungeons" || exe == "dungeons.exe" {
            add("MADEIRA_MCD_FIXES")
        }
        // Games with protection (Black Ops III, Overwatch 2, Resident Evil Requiem) read the firmware
        // tables: they get the same answer as Windows gives.
        if game.steamAppID == blackOps3AppID || game.steamAppID == overwatch2AppID
            || folder == "call of duty black ops iii" || folder == "overwatch" || folder == "overwatch 2"
            || folder == "resident evil requiem" || exe == "overwatch.exe" || exe == "re9.exe" {
            add("MADEIRA_FWTABLE_TOUCH")
        }
        // Overwatch 2: drops translated code made stale when the game unlocks its own code.
        if game.steamAppID == overwatch2AppID || folder == "overwatch" || folder == "overwatch 2" || exe == "overwatch.exe" {
            add("MADEIRA_EC_STALE_NOEXEC")
        }
        // Unity IL2CPP games: the job queue keeps its order.
        if game.isUnityIL2CPP { add("MADEIRA_FEX_UNITY_PLAYER") }
        // 32-bit games, mostly the ones that change their own code: no slow stack leak in the
        // translator on long runs.
        if game.is32Bit && (game.isUnityMono || game.steamAppID == projectZomboidAppID || folder == "projectzomboid") {
            add("MADEIRA_FEX_JIT_EXIT_STACK_RESET")
        }
        // Old (32-bit) games with MMX: a read near the end of memory no longer crashes.
        if game.is32Bit { add("MADEIRA_FEX_MMX_PUNPCKL_M32") }
        // Steam games: no game update starts while the game runs; each install record is read back
        // after it is written (the log says if one is wrong, for an external drive).
        if game.isSteam {
            add("MADEIRA_STEAM_UPDATE_HOLD")
            add("MADEIRA_RECORD_READBACK")
        }
        // For bug reports: the log shows a launcher asking ARM64 or x64 and a game-folder DLL that
        // replaces Madeira's (ReShade, mod loaders).
        add("MADEIRA_MACHINE_QUERY_LOG")
        add("MADEIRA_GAMEDIR_DLL_LOG")
        // Settings.
        if amdInstructions { add("MADEIRA_FEX_ZEN2_OPS") }
        if threadLock { add("MADEIRA_FEX_RPM_THREAD_LOCK") }
        if sectionDefer { add("MADEIRA_SECTION_DEFER_PROT") }
        // FEX stops copying x86's strict memory order onto ARM: the translated code is much
        // cheaper, and a game whose threads rely on that order can crash or misbehave.
        let relaxed = fastTranslation
            ? ["FEX_TSOENABLED", "FEX_VECTORTSOENABLED", "FEX_MEMCPYSETTSOENABLED"] : []
        return keys.map { "env.\($0) = 1" } + relaxed.map { "env.\($0) = 0" }
    }

    /// Reads the game from its files and the Settings.
    static func lines(binary: URL, is32Bit: Bool, steamAppID: UInt32?, steamInstallDirectory: URL?) -> [String] {
        let fm = FileManager.default
        let folderURL = binary.deletingLastPathComponent()
        let names = (try? fm.contentsOfDirectory(atPath: folderURL.path)) ?? []
        let defaults = UserDefaults.standard
        let installName = (steamInstallDirectory ?? folderURL).lastPathComponent
        let game = Game(
            steamAppID: steamAppID.map(Int.init),
            folder: installName.lowercased(),
            executable: binary.lastPathComponent,
            is32Bit: is32Bit,
            isSteam: steamAppID != nil || steamInstallDirectory != nil,
            isUnityIL2CPP: names.contains { $0.caseInsensitiveCompare("GameAssembly.dll") == .orderedSame },
            isUnityMono: names.contains { name in
                name.hasSuffix("_Data") && fm.fileExists(atPath: folderURL.appendingPathComponent(name + "/Managed").path)
            })
        return lines(for: game,
                     amdInstructions: defaults.bool(forKey: amdInstructionsStorageKey),
                     threadLock: defaults.bool(forKey: threadLockStorageKey),
                     sectionDefer: defaults.bool(forKey: sectionDeferStorageKey),
                     fastTranslation: defaults.bool(forKey: fastTranslationStorageKey))
    }

    /// Appends the lines whose key the config does not already hold.
    static func add(to config: inout [String], binary: URL, is32Bit: Bool, steamAppID: UInt32?, steamInstallDirectory: URL?) {
        let held = Set(config.compactMap { $0.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) })
        let new = Self.lines(binary: binary, is32Bit: is32Bit, steamAppID: steamAppID, steamInstallDirectory: steamInstallDirectory)
            .filter { line in
                let key = line.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                return !held.contains(key)
            }
        config += new
    }
}
