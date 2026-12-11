// ConsoleDisc.swift
// 3.3: what an Xbox 360 game file is, read from the file itself: the title ID of its
// default.xex. (0.4.0: original Xbox discs, default.xbe, are no longer recognised.)
import Foundation

struct ConsoleDiscInfo: Codable, Equatable {
    var console: GameConsole
    var titleID: String?        // 8 hex digits (4D5307E6)
    var titleName: String?
}

enum ConsoleDisc {
    /// Where the game partition starts: an Xbox disc or a trimmed image at 0, Xbox 360
    /// discs at 0x18300000 (XGD1), 0xFD90000 (XGD2) or 0x2080000 (XGD3).
    static let partitions: [UInt64] = [0, 0x1830_0000, 0x0FD9_0000, 0x0208_0000]
    static let magic = Array("MICROSOFT*XBOX*MEDIA".utf8)

    static func inspect(_ url: URL) -> ConsoleDiscInfo? {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        switch url.pathExtension.lowercased() {
        case "xex":
            return xex(read(handle, 0, 0x10000)).map { ConsoleDiscInfo(console: .xbox360, titleID: $0) }
        case "xbe":
            return nil
        default:
            return disc(handle)
        }
    }

    fileprivate static func read(_ handle: FileHandle, _ offset: UInt64, _ count: Int) -> [UInt8] {
        guard (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.read(upToCount: count) else { return [] }
        return [UInt8](data)
    }

    fileprivate static func le32(_ b: [UInt8], _ o: Int) -> UInt32? {
        guard o >= 0, o + 4 <= b.count else { return nil }
        return UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
    }

    private static func be32(_ b: [UInt8], _ o: Int) -> UInt32? {
        guard o >= 0, o + 4 <= b.count else { return nil }
        return UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3])
    }

    /// An XDVDFS disc image: finds default.xbe (Xbox) or default.xex (Xbox 360) in
    /// the root folder of the game partition and reads its title.
    private static func disc(_ handle: FileHandle) -> ConsoleDiscInfo? {
        for base in partitions {
            let volume = read(handle, base + 0x10000, 0x20)
            guard volume.count == 0x20, Array(volume[0..<20]) == magic,
                  let rootSector = le32(volume, 20), let rootSize = le32(volume, 24),
                  rootSize > 0, rootSize < 4 << 20 else { continue }
            let root = read(handle, base + UInt64(rootSector) * 2048, Int(rootSize))
            var position = 0
            while position + 14 <= root.count {
                // 0xFF fills the rest of a sector: the next entry starts on the next one.
                if root[position] == 0xFF && root[position + 1] == 0xFF {
                    position = (position / 2048 + 1) * 2048
                    continue
                }
                guard let start = le32(root, position + 4) else { break }
                let nameLength = Int(root[position + 13])
                guard nameLength > 0, position + 14 + nameLength <= root.count else { break }
                let name = String(decoding: root[(position + 14)..<(position + 14 + nameLength)], as: UTF8.self).lowercased()
                let header = { read(handle, base + UInt64(start) * 2048, 0x10000) }
                if name == "default.xex" {
                    return ConsoleDiscInfo(console: .xbox360, titleID: xex(header()))
                }
                position += (14 + nameLength + 3) & ~3
            }
            // An XDVDFS image without default.xex: an original Xbox disc (partition 0), or
            // an Xbox 360 disc whose executable could not be read.
            return base == 0 ? nil : ConsoleDiscInfo(console: .xbox360)
        }
        return nil
    }

    /// An Xbox 360 executable: the execution-info header holds the title ID.
    private static func xex(_ b: [UInt8]) -> String? {
        guard b.count > 0x18, Array(b[0..<4]) == Array("XEX2".utf8),
              let count = be32(b, 0x14), count < 256 else { return nil }
        for i in 0..<Int(count) {
            guard let key = be32(b, 0x18 + i * 8), let value = be32(b, 0x1C + i * 8) else { break }
            if key == 0x0004_0006, let id = be32(b, Int(value) + 0x0C), id != 0 {
                return String(format: "%08X", id)
            }
        }
        return nil
    }
}

/// Box art for console games, as a list of addresses tried in order (GOGArtworkView).
/// 3.3: the first sources often had nothing for a game; each console now has
/// several, found by the title ID read from the disc, then by the game's name.
/// - Xbox 360: the front box art XeniOS shows (x360db, then the marketplace).
enum ConsoleCovers {
    static func candidates(console: GameConsole, info: ConsoleDiscInfo?, fileName: String) async -> [URL] {
        var urls: [URL] = []
        let names = [info?.titleName, (fileName as NSString).deletingPathExtension].compactMap { $0 }
        switch console {
        case .xbox360:
            urls += await xbox360Covers(titleID: info?.titleID, names: names)
        }
        return urls
    }

    /// One game in x360db's games.json, the title database XeniOS embeds.
    private struct X360Game: Decodable {
        let id: String
        let alternative_id: [String]?
        let title: String?
        let boxart: String?
    }

    /// The Xbox 360 covers XeniOS shows, from the same sources in the same order
    /// (its xe::app::GetBoxArtUrls): x360db's front box art kept under the game's
    /// primary title ID (its site, then GitHub), then the marketplace address in
    /// x360db's games.json. A game whose file gives no title ID is found by name.
    private static func xbox360Covers(titleID: String?, names: [String]) async -> [URL] {
        let games = await x360Games()
        var id = titleID?.uppercased()
        var game: X360Game?
        if let wanted = id {
            game = games.first { $0.id.uppercased() == wanted }
                ?? games.first { $0.alternative_id?.contains { $0.uppercased() == wanted } == true }
        } else {
            for name in names {
                let wanted = normalized(name)
                if !wanted.isEmpty, let found = games.first(where: { normalized($0.title ?? "") == wanted }) {
                    game = found
                    break
                }
            }
            // 3.4: a file from an archive is often named like a release ("Halo.3.USA.XBOX360-GRP",
            // "Halo 3 [Region Free]"): the name is cleaned of tags and matched by its start.
            if game == nil {
                for name in names {
                    let wanted = looseName(name)
                    guard wanted.count >= 5 else { continue }
                    if let found = games.first(where: { looseName($0.title ?? "") == wanted })
                        ?? games.first(where: { let t = looseName($0.title ?? ""); return t.count >= 5 && wanted.hasPrefix(t) }) {
                        game = found
                        break
                    }
                }
            }
        }
        id = game?.id.uppercased() ?? id
        guard let id, id.count == 8, id.allSatisfy(\.isHexDigit) else { return [] }
        var addresses = ["https://xenia-manager.github.io/x360db/titles/\(id)/artwork/boxart.jpg",
                         "https://raw.githubusercontent.com/xenia-manager/x360db/main/titles/\(id)/artwork/boxart.jpg"]
        if let boxart = game?.boxart, !boxart.isEmpty { addresses.append(boxart) }
        return addresses.compactMap { URL(string: $0) }
    }

    private static var x360Database: [X360Game] = []

    /// x360db's games.json, cached in Caches for a week; an older copy serves offline.
    private static func x360Games() async -> [X360Game] {
        if !x360Database.isEmpty { return x360Database }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("covers-x360db-games.json")
        func decoded(_ data: Data?) -> [X360Game] {
            data.flatMap { try? JSONDecoder().decode([X360Game].self, from: $0) } ?? []
        }
        let saved = decoded(try? Data(contentsOf: cache))
        if !saved.isEmpty,
           let date = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(date) < 7 * 86_400 {
            x360Database = saved
            return saved
        }
        var request = URLRequest(url: URL(string: "https://raw.githubusercontent.com/xenia-manager/x360db/main/games.json")!,
                                 timeoutInterval: 30)
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        let data = (try? await URLSession.shared.data(for: request))?.0
        let fresh = decoded(data)
        guard !fresh.isEmpty, let data else { return saved }
        try? data.write(to: cache)
        x360Database = fresh
        return fresh
    }

    /// A release name without its tags: text in () or [], what follows a platform or region
    /// word, dots and underscores as spaces, then letters and digits only.
    private static func looseName(_ text: String) -> String {
        var name = text.replacingOccurrences(of: #"[\(\[].*?[\)\]]"#, with: " ", options: .regularExpression)
        name = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " ")
        let stop: Set<String> = ["usa", "eur", "pal", "ntsc", "ntscu", "ntscj", "xbox360", "xbox", "x360", "regionfree", "rf", "multi", "multi5", "dlc", "iso", "god", "jtag", "rgh", "proper", "repack"]
        var kept: [Substring] = []
        for word in name.split(separator: " ") {
            if stop.contains(word.lowercased()) { break }
            kept.append(word)
        }
        return kept.joined().lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func normalized(_ text: String) -> String {
        let base = text.split(separator: "(").first.map(String.init) ?? text
        return base.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
