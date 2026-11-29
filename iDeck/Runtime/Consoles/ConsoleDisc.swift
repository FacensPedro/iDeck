// ConsoleDisc.swift
// 3.3: what an Xbox or Xbox 360 game file is, read from the file itself: the console
// (default.xbe or default.xex on the disc), the title ID and, for Xbox, the title name.

import Foundation

struct ConsoleDiscInfo: Codable, Equatable {
    var console: GameConsole
    var titleID: String?        // 8 hex digits, e.g. 4D5307E6
    var titleName: String?
}

enum ConsoleDisc {
    /// Where the game partition starts: an Xbox disc or a trimmed image at 0, Xbox 360
    /// discs at 0x18300000 (XGD1), 0xFD90000 (XGD2) or 0x2080000 (XGD3).
    static let partitions: [UInt64] = [0, 0x1830_0000, 0x0FD9_0000, 0x0208_0000]
    static let magic = Array("MICROSOFT*XBOX*MEDIA".utf8)

    static func inspect(_ url: URL) -> ConsoleDiscInfo? {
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

    private static func read(_ handle: FileHandle, _ offset: UInt64, _ count: Int) -> [UInt8] {
        guard (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.read(upToCount: count) else { return [] }
        return [UInt8](data)
    }

    private static func le32(_ b: [UInt8], _ o: Int) -> UInt32? {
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

/// Box art for console games. Xbox 360: Microsoft's own box art, by title ID.
/// Xbox: libretro's box art collection, matched by the title name on the disc.
enum ConsoleCovers {
    static func xbox360(titleID: String) -> URL? {
        URL(string: "https://download.xbox.com/content/images/66acd000-77fe-1000-9115-d802\(titleID.lowercased())/1033/boxartlg.jpg")
    }

    private static let repository = "libretro-thumbnails/Microsoft_-_Xbox"
    private static var names: [String]?

    private static func normalized(_ text: String) -> String {
        let base = text.split(separator: "(").first.map(String.init) ?? text
        return base.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The box art names in libretro's Xbox collection, cached in Caches.
    private static func loadNames() async -> [String] {
        if let names { return names }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xbox-boxart-names.json")
        if let data = try? Data(contentsOf: cache), let list = try? JSONDecoder().decode([String].self, from: data),
           !list.isEmpty {
            names = list
            return list
        }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/git/trees/master?recursive=1")!)
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        struct Tree: Decodable { struct Item: Decodable { let path: String }; let tree: [Item] }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let tree = try? JSONDecoder().decode(Tree.self, from: data) else { return [] }
        let list = tree.tree.map(\.path).filter { $0.hasPrefix("Named_Boxarts/") && $0.hasSuffix(".png") }
            .map { String($0.dropFirst("Named_Boxarts/".count).dropLast(4)) }
        if !list.isEmpty {
            names = list
            try? JSONEncoder().encode(list).write(to: cache)
        }
        return list
    }

    static func xbox(titleName: String) async -> URL? {
        let wanted = normalized(titleName)
        guard !wanted.isEmpty else { return nil }
        let all = await loadNames()
        let matches = all.filter { normalized($0) == wanted }
        let chosen = matches.first { $0.contains("(USA") } ?? matches.first { $0.contains("(Europe") } ?? matches.first
            ?? all.first { normalized($0).hasPrefix(wanted) }
        guard let chosen,
              let encoded = chosen.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/\(repository)/master/Named_Boxarts/\(encoded).png")
    }
}
