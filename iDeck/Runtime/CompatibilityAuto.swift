// CompatibilityAuto.swift
// Split from WindowsEnvironment.swift (iDeck 3.0 architecture).

import Foundation
import UIKit


/// Where the last unhandled illegal instruction (0xC000001D) of a session was
/// raised, read from Wine's log. Guest code (the game, x86 or x64) runs at the
/// Windows addresses the runtime maps from 0x70_0000_0000 up; an address below
/// that is the runtime's own native code, which AVX translation cannot affect.
enum IllegalInstructionOrigin {
    static let guestBase: UInt64 = 0x70_0000_0000
    private static let marker = "Unhandled exception code c000001d"

    /// The address on the last "Unhandled exception code c000001d ... addr 0x..." line.
    static func lastAddress(in log: String) -> UInt64? {
        guard let line = log.components(separatedBy: "\n").last(where: { $0.contains(marker) }),
              let range = line.range(of: " addr 0x") else { return nil }
        let digits = line[range.upperBound...].prefix { $0.isHexDigit }
        return UInt64(digits, radix: 16)
    }

    static func isHost(address: UInt64) -> Bool { address < guestBase }

    /// True only when the log names an address and it is the runtime's own.
    static func isHost(logURL: URL?, since offset: Int64?) -> Bool {
        guard let logURL, let handle = try? FileHandle(forReadingFrom: logURL) else { return false }
        defer { try? handle.close() }
        if let offset, offset > 0 { try? handle.seek(toOffset: UInt64(offset)) }
        guard let data = try? handle.readToEnd(),
              let address = lastAddress(in: String(decoding: data, as: UTF8.self)) else { return false }
        return isHost(address: address)
    }
}

/// Games that need AVX/AVX2 translation, found when one stops on an illegal
/// instruction (0xC000001D); kept per game, by its profile ID.
/// Games whose session ended in FEX's self-modifying-code loop: the game writes into
/// a page FEX has translated code from, FEX handles the write, and the same write
/// faults again until the fault is "redelivered" 2000 times and iDeck stops
/// (Overcooked: Gourmet Edition, GOG, 32-bit Unity). FEX's full code checks
/// (FEX_SMCCHECKS = full) do not protect pages, so the loop cannot start.
enum FullCodeChecksAuto {
    private static let key = "fullCodeChecksAutoGames"
    static let lastGameKey = "diagnostics.lastProfileID"
    /// What the Wine log says when the loop ended the session.
    static let markers = ["unrecoverable host fault misdelivered to guest"]

    static func isOn(_ game: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(game)
    }

    /// True when it was off before.
    @discardableResult
    static func enable(_ game: String) -> Bool {
        var games = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !game.isEmpty, !games.contains(game) else { return false }
        games.append(game)
        UserDefaults.standard.set(games, forKey: key)
        AppLog.record("[code-checks] \(game) looped on self-modifying code: full code checks on for it")
        return true
    }

    /// Whether the newest `bytes` of a Wine log show the loop.
    static func logShowsLoop(_ url: URL, bytes: UInt64 = 8 << 20) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(),
              (try? handle.seek(toOffset: size > bytes ? size - bytes : 0)) != nil,
              let data = try? handle.readToEnd() else { return false }
        return markers.contains { data.range(of: Data($0.utf8)) != nil }
    }

    /// At iDeck's start, when the last session ended with the app: the game that ran
    /// gets full code checks if the Wine log shows the loop.
    static func checkAfterAppRestart(sessionWasRunning: Bool) {
        guard sessionWasRunning, let game = UserDefaults.standard.string(forKey: lastGameKey),
              let log = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("madeira-log.txt"),
              logShowsLoop(log) else { return }
        enable(game)
    }
}

enum AVXAuto {
    private static let key = "avxAutoGames"

    static func isOn(_ game: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(game)
    }

    /// True when it was off before.
    @discardableResult
    static func enable(_ game: String) -> Bool {
        var games = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !games.contains(game) else { return false }
        games.append(game)
        UserDefaults.standard.set(games, forKey: key)
        AppLog.record("[avx] \(game) stopped on an illegal instruction: AVX/AVX2 translation on for it")
        return true
    }
}

/// 3.4: games built for AVX/AVX2 are found before their first start, so they get AVX
/// translation at once instead of stopping on an illegal instruction (c000001d) and
/// getting it at the next start (AVXAuto). A compiler that targets AVX ends every
/// function that touches the 256-bit registers with VZEROUPPER (C5 F8 77); a program
/// built for SSE only has a few, in CPU-dispatched library code. Read once per file
/// (path, size and date), up to 256 MB.
enum AVXDetect {
    private static let cacheKey = "avxDetect.v1"
    static let threshold = 200

    static func requiresAVX(_ file: URL) -> Bool {
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: file.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value, size > 0 else { return false }
        let date = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let id = "\(file.path)|\(size)|\(Int(date))"
        var cache = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Int] ?? [:]
        if let count = cache[id] { return count >= threshold }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        var count = 0, carry = Data(), read: Int64 = 0
        while count < threshold, read < 256 << 20, let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            read += Int64(chunk.count)
            let data = carry + chunk
            data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                let b = raw.bindMemory(to: UInt8.self)
                var i = 0
                while i + 2 < b.count {
                    if b[i] == 0xC5, b[i + 1] == 0xF8, b[i + 2] == 0x77 { count += 1; i += 3 } else { i += 1 }
                }
            }
            carry = data.suffix(2)
        }
        if cache.count > 500 { cache.removeAll() }
        cache[id] = count
        UserDefaults.standard.set(cache, forKey: cacheKey)
        return count >= threshold
    }

    /// The program to read for a launch: the game itself, or for a Steam start through
    /// Valve's client (dockhost.exe), the largest .exe in the game's folder.
    static func program(binary: URL, installDirectory: URL?) -> URL? {
        let name = binary.lastPathComponent.lowercased()
        guard name == "dockhost.exe" || name == "steam.exe" else { return binary }
        guard let folder = installDirectory,
              let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return nil }
        var best: (URL, Int)?
        for case let url as URL in walker {
            if walker.level > 2 { walker.skipDescendants(); continue }
            guard url.pathExtension.lowercased() == "exe",
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { continue }
            if size > best?.1 ?? 0 { best = (url, size) }
        }
        return best?.0
    }
}
