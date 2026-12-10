// ConsoleDisc.swift
// 3.3: what an Xbox or Xbox 360 game file is, read from the file itself: the console
// (default.xbe or default.xex on the disc), the title ID and, for Xbox, the title name.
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
            return xbe(read(handle, 0, 0x10000))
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
                if name == "default.xbe" {
                    return xbe(header()) ?? ConsoleDiscInfo(console: .xbox)
                }
                position += (14 + nameLength + 3) & ~3
            }
            // An XDVDFS image without either file: the partition tells the console.
            return ConsoleDiscInfo(console: base == 0 ? .xbox : .xbox360)
        }
        return nil
    }

    /// An Xbox executable: its certificate holds the title ID and name.
    private static func xbe(_ b: [UInt8]) -> ConsoleDiscInfo? {
        guard b.count > 0x120, b[0] == 0x58, b[1] == 0x42, b[2] == 0x45, b[3] == 0x48,   // "XBEH"
              let baseAddress = le32(b, 0x104), let certificateAddress = le32(b, 0x118),
              certificateAddress >= baseAddress else { return ConsoleDiscInfo(console: .xbox) }
        let certificate = Int(certificateAddress - baseAddress)
        var info = ConsoleDiscInfo(console: .xbox)
        if let id = le32(b, certificate + 8), id != 0 { info.titleID = String(format: "%08X", id) }
        if certificate + 0x0C + 80 <= b.count {
            var units: [UInt16] = []
            for i in 0..<40 {
                let unit = UInt16(b[certificate + 0x0C + i * 2]) | UInt16(b[certificate + 0x0D + i * 2]) << 8
                if unit == 0 { break }
                units.append(unit)
            }
            let name = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { info.titleName = name }
        }
        return info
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
/// - Xbox (3.3.1): xemu's xdb covers by title ID first, as xemu.app shows them; then MobCat's original Xbox list (covers by XMID, the publisher letters and
///   serial number the title ID holds; backgrounds by title ID), then libretro's
///   box art by name.
/// - Xbox 360: the front box art XeniOS shows (x360db, then the marketplace).
enum ConsoleCovers {
    private static let mobcat = "MobCat/MobCats-original-xbox-game-list"
    private static let libretroXbox = "libretro-thumbnails/Microsoft_-_Xbox"
    static func candidates(console: GameConsole, info: ConsoleDiscInfo?, fileName: String) async -> [URL] {
        var urls: [URL] = []
        let names = [info?.titleName, (fileName as NSString).deletingPathExtension].compactMap { $0 }
        switch console {
        case .xbox:
            if let id = info?.titleID {
                // 3.3.1: as xemu does (xemu.app's covers come from its xdb list): the front
                // cover at titles/<publisher>/<serial>/cover_front, by the XBE's title ID.
                if let prefix = xmidPrefix(titleID: id) {
                    let folder = "https://raw.githubusercontent.com/xemu-project/xdb/main/titles/\(prefix.prefix(2))/\(prefix.dropFirst(2))/"
                    urls += ["cover_front.jpg", "cover_front.png"].compactMap { URL(string: folder + $0) }
                }
                urls += await mobcatCovers(titleID: id)
                if let url = URL(string: "https://raw.githubusercontent.com/\(mobcat)/main/background/\(id.prefix(4))/\(id).jpg") {
                    urls.append(url)
                }
            }
            for name in names { if let url = await libretro(libretroXbox, name: name) { urls.append(url); break } }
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

    /// The XMID prefix of an Xbox title ID: 0x4D530004 is "MS" and serial 004.
    static func xmidPrefix(titleID: String) -> String? {
        guard let value = UInt32(titleID, radix: 16) else { return nil }
        let high = UInt8(value >> 24), low = UInt8((value >> 16) & 0xFF)
        guard (0x20...0x7E).contains(high), (0x20...0x7E).contains(low) else { return nil }
        return String(UnicodeScalar(high)) + String(UnicodeScalar(low)) + String(format: "%03d", value & 0xFFFF)
    }

    private static func mobcatCovers(titleID: String) async -> [URL] {
        guard let prefix = xmidPrefix(titleID: titleID) else { return [] }
        let folder = "cover/" + prefix.prefix(2) + "/"
        let files = await tree(mobcat, branch: "main").filter { $0.hasPrefix(folder + prefix) && $0.hasSuffix(".jpg") }
        // The plain XMID (MS00409A.jpg) before editions (…-NTSC-U-Platinum.jpg); US, world, then the rest.
        let ranked = files.sorted { a, b in
            func rank(_ path: String) -> (Int, Int, String) {
                let name = (path as NSString).lastPathComponent
                let plain = name.contains("-") ? 1 : 0
                let region = name.dropFirst(7).first.map { $0 == "A" ? 0 : $0 == "W" ? 1 : 2 } ?? 3
                return (plain, region, name)
            }
            return rank(a) < rank(b)
        }
        return ranked.prefix(3).compactMap {
            $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                .flatMap { URL(string: "https://raw.githubusercontent.com/\(mobcat)/main/\($0)") }
        }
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

    private static func libretro(_ repository: String, name: String) async -> URL? {
        let wanted = normalized(name)
        guard !wanted.isEmpty else { return nil }
        let all = await tree(repository, branch: "master")
            .filter { $0.hasPrefix("Named_Boxarts/") && $0.hasSuffix(".png") }
            .map { String($0.dropFirst("Named_Boxarts/".count).dropLast(4)) }
        let matches = all.filter { normalized($0) == wanted }
        let chosen = matches.first { $0.contains("(USA") } ?? matches.first { $0.contains("(Europe") } ?? matches.first
            ?? all.first { normalized($0).hasPrefix(wanted) && wanted.count >= 4 }
        guard let chosen, let encoded = chosen.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/\(repository)/master/Named_Boxarts/\(encoded).png")
    }

    private static var trees: [String: [String]] = [:]

    /// Every path in a GitHub repository, cached in Caches for a week.
    private static func tree(_ repository: String, branch: String) async -> [String] {
        if let known = trees[repository] { return known }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("covers-" + repository.replacingOccurrences(of: "/", with: "_") + ".json")
        if let date = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(date) < 7 * 86_400,
           let data = try? Data(contentsOf: cache), let list = try? JSONDecoder().decode([String].self, from: data), !list.isEmpty {
            trees[repository] = list
            return list
        }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/git/trees/\(branch)?recursive=1")!)
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        struct Tree: Decodable { struct Item: Decodable { let path: String }; let tree: [Item] }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(Tree.self, from: data) else { return [] }
        let list = decoded.tree.map(\.path)
        if !list.isEmpty {
            trees[repository] = list
            try? JSONEncoder().encode(list).write(to: cache)
        }
        return list
    }
}
