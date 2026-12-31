// SteamGameProcess: the program a Steam start through Madeira Dock ends up running.
//
// The program iDeck starts is Dock's host (dockhost.exe), not the game. Wine logs
// every child it creates ("NtCreateUserProcess: image=L\"C:\\...\""), so the game's
// own program is the one of those that sits in the game's install folder.

import Foundation

enum SteamGameProcess {
    /// The image paths of the programs a Wine log says were started, in order.
    static func images(inLog text: String) -> [String] {
        var found: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let marker = line.range(of: "NtCreateUserProcess: image=L\"") else { continue }
            if let path = unescape(line[marker.upperBound...]) { found.append(path) }
        }
        return found
    }

    /// Reads a debugstr_w string up to its closing quote; nil when cut short.
    private static func unescape(_ text: Substring) -> String? {
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if character == "\"" {
                // "..." after the quote: Wine shortened the string.
                if text[index...].hasPrefix("...") { return nil }
                return result.hasPrefix("\\??\\") ? String(result.dropFirst(4)) : result
            }
            guard character == "\\" else { result.append(character); continue }
            guard index < text.endIndex else { return nil }
            let next = text[index]
            index = text.index(after: index)
            if next == "\\" || next == "\"" {
                result.append(next)
                continue
            }
            // Four hex digits: a character outside ASCII.
            var digits = String(next)
            while digits.count < 4, index < text.endIndex {
                digits.append(text[index])
                index = text.index(after: index)
            }
            guard digits.count == 4, let code = UInt32(digits, radix: 16),
                  let scalar = Unicode.Scalar(code) else { return nil }
            result.unicodeScalars.append(scalar)
        }
        return nil
    }

    /// Programs a game starts that are not the game.
    static let helperMarks = ["crash", "unins", "setup", "redist", "dotnet", "vc_", "vcredist", "easyanticheat",
                              "battleye", "beservice", "report", "overlay", "helper", "cefprocess", "touchup",
                              "activation", "dxwebsetup", "prereq"]

    /// The part of `image` below steamapps\common\<folder>\, nil for a program outside it.
    static func relativePath(_ image: String, gameFolderName: String) -> [String]? {
        let parts = image.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
        let wanted = gameFolderName.lowercased()
        for index in parts.indices.dropFirst(2) where parts[index].lowercased() == wanted
            && parts[index - 1].lowercased() == "common" && parts[index - 2].lowercased() == "steamapps" {
            let rest = Array(parts[(index + 1)...])
            guard !rest.isEmpty, !rest.contains(".."), !rest.contains(".") else { return nil }
            return rest
        }
        return nil
    }

    /// Unreal's shipping program when one started; else the last program in the game's
    /// folder that is not a known helper (a launcher starts the game after itself).
    static func gameImage(_ images: [String], gameFolderName: String) -> [String]? {
        let candidates = images.compactMap { relativePath($0, gameFolderName: gameFolderName) }.filter { parts in
            let name = parts[parts.count - 1].lowercased()
            return name.hasSuffix(".exe") && !helperMarks.contains { name.contains($0) }
        }
        return candidates.last { $0[$0.count - 1].lowercased().contains("-shipping") } ?? candidates.last
    }

    /// `parts` below `folder` on a case-sensitive file system, nil when a part is missing.
    static func resolve(_ parts: [String], in folder: URL) -> URL? {
        var url = folder
        for part in parts {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path),
                  let name = names.first(where: { $0 == part })
                    ?? names.first(where: { $0.lowercased() == part.lowercased() }) else { return nil }
            url = url.appendingPathComponent(name)
        }
        return url
    }

    static func key(_ profileID: String) -> String { "steam.gameProcess." + profileID }

    static func remember(_ program: URL, folder: URL, profileID: String, defaults: UserDefaults = .standard) {
        let base = folder.standardizedFileURL.pathComponents
        let parts = program.standardizedFileURL.pathComponents
        guard parts.count > base.count, Array(parts.prefix(base.count)) == base else { return }
        defaults.set(parts.dropFirst(base.count).joined(separator: "/"), forKey: key(profileID))
    }

    /// The game's program found by an earlier session, if it is still there.
    static func remembered(folder: URL, profileID: String, defaults: UserDefaults = .standard) -> URL? {
        guard !profileID.isEmpty, let saved = defaults.string(forKey: key(profileID)) else { return nil }
        return resolve(saved.split(separator: "/").map(String.init), in: folder)
    }

    /// Up to `limit` bytes of the log from `offset`, where this session's lines begin.
    static func sessionText(_ log: URL, from offset: Int64, limit: Int = 16 << 20) -> String {
        guard let handle = try? FileHandle(forReadingFrom: log) else { return "" }
        defer { try? handle.close() }
        try? handle.seek(toOffset: UInt64(max(offset, 0)))
        return String(decoding: (try? handle.read(upToCount: limit)) ?? Data(), as: UTF8.self)
    }
}
