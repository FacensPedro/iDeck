import Darwin
import Foundation

enum PowerShellArchiveError: LocalizedError {
    case invalidArchive
    case unsupportedArchive(String)
    case unsafePath(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "The PowerShell ZIP archive is damaged or incomplete."
        case .unsupportedArchive(let reason): return "The PowerShell ZIP archive is not supported: \(reason)."
        case .unsafePath(let path): return "The PowerShell archive contains an unsafe path: \(path)."
        case .writeFailed(let path): return "Could not extract the PowerShell file: \(path)."
        }
    }
}

/// Extracts Microsoft's official PowerShell ZIP without invoking Process/unzip on iOS.
/// ZIP payloads are streamed by the existing zlib bridge directly into files.
enum PowerShellArchiveExtractor {
    private static let archiveRoot = "PowerShell-7.6.6-win-x64"
    private static let maximumEntries = 20_000
    private static let maximumExpandedBytes: UInt64 = 1_610_612_736
    private static let maximumFileBytes: UInt64 = 1_073_741_824

    @discardableResult
    static func extract(archive: URL, to destination: URL) throws -> Int {
        let data = try Data(contentsOf: archive, options: .alwaysMapped)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        return try data.withUnsafeBytes { raw in
            try extract(raw, to: destination)
        }
    }

    private static func extract(_ data: UnsafeRawBufferPointer, to destination: URL) throws -> Int {
        guard data.count >= 22, let base = data.baseAddress?.assumingMemoryBound(to: UInt8.self),
              let eocd = findEndOfCentralDirectory(data) else {
            throw PowerShellArchiveError.invalidArchive
        }

        let disk = try u16(data, eocd + 4)
        let centralDisk = try u16(data, eocd + 6)
        let diskEntries = try u16(data, eocd + 8)
        let entryCount = try u16(data, eocd + 10)
        let directorySize = try u32(data, eocd + 12)
        let directoryOffset = try u32(data, eocd + 16)
        let commentLength = try u16(data, eocd + 20)

        guard disk == 0, centralDisk == 0, diskEntries == entryCount else {
            throw PowerShellArchiveError.unsupportedArchive("multi-disk ZIP files")
        }
        guard entryCount != 0xFFFF, directorySize != 0xFFFF_FFFF,
              directoryOffset != 0xFFFF_FFFF else {
            throw PowerShellArchiveError.unsupportedArchive("ZIP64 archives")
        }
        guard entryCount <= maximumEntries,
              eocd + 22 + commentLength <= data.count,
              directoryOffset <= eocd,
              directorySize <= eocd - directoryOffset else {
            throw PowerShellArchiveError.invalidArchive
        }

        let root = destination.standardizedFileURL.path
        let resolvedRoot = destination.resolvingSymlinksInPath().standardizedFileURL.path
        let centralEnd = directoryOffset + directorySize
        var cursor = directoryOffset
        var extractedBytes: UInt64 = 0
        var seenPaths = Set<String>()
        var written = 0

        for _ in 0..<entryCount {
            guard cursor <= centralEnd, centralEnd - cursor >= 46,
                  try u32(data, cursor) == 0x0201_4B50 else {
                throw PowerShellArchiveError.invalidArchive
            }

            let flags = try u16(data, cursor + 8)
            let method = try u16(data, cursor + 10)
            let compressedSize = UInt64(try u32(data, cursor + 20))
            let uncompressedSize = UInt64(try u32(data, cursor + 24))
            let nameLength = try u16(data, cursor + 28)
            let extraLength = try u16(data, cursor + 30)
            let entryCommentLength = try u16(data, cursor + 32)
            let diskStart = try u16(data, cursor + 34)
            let externalAttributes = try u32(data, cursor + 38)
            let localOffset = try u32(data, cursor + 42)
            let nameStart = cursor + 46
            let metadataLength = nameLength + extraLength + entryCommentLength

            guard metadataLength <= centralEnd - nameStart, diskStart == 0 else {
                throw PowerShellArchiveError.invalidArchive
            }
            guard flags & 0x2041 == 0, method == 0 || method == 8 else {
                throw PowerShellArchiveError.unsupportedArchive("encrypted entries or compression method \(method)")
            }
            guard compressedSize != 0xFFFF_FFFF, uncompressedSize != 0xFFFF_FFFF,
                  localOffset != 0xFFFF_FFFF else {
                throw PowerShellArchiveError.unsupportedArchive("ZIP64 entries")
            }

            let nameData = Data(bytes: base.advanced(by: nameStart), count: nameLength)
            guard let rawName = String(data: nameData, encoding: .utf8), !rawName.isEmpty else {
                throw PowerShellArchiveError.invalidArchive
            }
            cursor = nameStart + metadataLength

            let pathComponents = try safeComponents(rawName)
            if pathComponents.isEmpty { continue }
            let relative = pathComponents.joined(separator: "/")
            let key = relative.lowercased()
            guard !seenPaths.contains(key) else {
                throw PowerShellArchiveError.invalidArchive
            }
            seenPaths.insert(key)

            let unixMode = Int(externalAttributes >> 16)
            let fileType = unixMode & 0xF000
            let isDirectory = rawName.hasSuffix("/") || fileType == 0x4000
            if fileType == 0xA000 {
                throw PowerShellArchiveError.unsupportedArchive("symbolic links")
            }
            if fileType != 0 && fileType != 0x8000 && fileType != 0x4000 {
                throw PowerShellArchiveError.unsupportedArchive("special filesystem entries")
            }

            if isDirectory {
                let folder = pathComponents.reduce(destination) {
                    $0.appendingPathComponent($1, isDirectory: true)
                }
                guard folder.standardizedFileURL.path.hasPrefix(root + "/") else {
                    throw PowerShellArchiveError.unsafePath(rawName)
                }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try ensureInside(folder.resolvingSymlinksInPath(), root: resolvedRoot)
                continue
            }

            let (total, overflow) = extractedBytes.addingReportingOverflow(uncompressedSize)
            guard !overflow, total <= maximumExpandedBytes,
                  uncompressedSize <= maximumFileBytes,
                  compressedSize > 0 || uncompressedSize == 0,
                  uncompressedSize <= max(compressedSize, 1) * 500 else {
                throw PowerShellArchiveError.unsupportedArchive("expanded data exceeds the safety limit")
            }
            extractedBytes = total

            guard localOffset <= data.count, data.count - localOffset >= 30,
                  try u32(data, localOffset) == 0x0403_4B50,
                  try u16(data, localOffset + 6) == flags,
                  try u16(data, localOffset + 8) == method else {
                throw PowerShellArchiveError.invalidArchive
            }
            let localNameLength = try u16(data, localOffset + 26)
            let localExtraLength = try u16(data, localOffset + 28)
            let payloadStart = localOffset + 30 + localNameLength + localExtraLength
            guard localNameLength == nameLength,
                  payloadStart <= data.count,
                  compressedSize <= UInt64(data.count - payloadStart),
                  memcmp(base.advanced(by: localOffset + 30), base.advanced(by: nameStart), nameLength) == 0 else {
                throw PowerShellArchiveError.invalidArchive
            }

            let target = pathComponents.reduce(destination) {
                $0.appendingPathComponent($1, isDirectory: false)
            }
            guard target.standardizedFileURL.path.hasPrefix(root + "/") else {
                throw PowerShellArchiveError.unsafePath(rawName)
            }
            let parent = target.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try ensureInside(parent.resolvingSymlinksInPath(), root: resolvedRoot)

            let descriptor = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o644))
            guard descriptor >= 0 else { throw PowerShellArchiveError.writeFailed(relative) }
            let payload = base.advanced(by: payloadStart)
            let status: Int32
            if method == 0 {
                status = ideck_zip_write_to_fd(payload, Int(compressedSize), descriptor)
            } else {
                status = ideck_zip_inflate_to_fd(payload, Int(compressedSize), descriptor, uncompressedSize)
            }
            let closeStatus = close(descriptor)
            guard status == 0, closeStatus == 0 else {
                try? FileManager.default.removeItem(at: target)
                throw PowerShellArchiveError.writeFailed(relative)
            }

            let permissions = unixMode & 0o777
            if permissions != 0 {
                try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
            }
            written += 1
        }

        guard cursor == centralEnd else { throw PowerShellArchiveError.invalidArchive }
        return written
    }

    private static func safeComponents(_ raw: String) throws -> [String] {
        let path = raw.replacingOccurrences(of: "\\", with: "/")
        guard !path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            throw PowerShellArchiveError.unsafePath(raw)
        }

        var components = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if components.first == archiveRoot {
            components.removeFirst()
            if components.isEmpty { return [] }
        }
        guard !components.isEmpty, components.count <= 128 else {
            throw PowerShellArchiveError.unsafePath(raw)
        }
        for component in components {
            guard component != ".", component != "..", !component.contains(":"),
                  component.utf8.count <= 255 else {
                throw PowerShellArchiveError.unsafePath(raw)
            }
        }
        return components
    }

    private static func ensureInside(_ url: URL, root: String) throws {
        let path = url.standardizedFileURL.path
        guard path == root || path.hasPrefix(root + "/") else {
            throw PowerShellArchiveError.unsafePath(path)
        }
    }

    private static func findEndOfCentralDirectory(_ data: UnsafeRawBufferPointer) -> Int? {
        guard data.count >= 22 else { return nil }
        let lowest = max(0, data.count - 22 - 0xFFFF)
        var cursor = data.count - 22
        while cursor >= lowest {
            if data[cursor] == 0x50, data[cursor + 1] == 0x4B,
               data[cursor + 2] == 0x05, data[cursor + 3] == 0x06 {
                return cursor
            }
            cursor -= 1
        }
        return nil
    }

    private static func u16(_ data: UnsafeRawBufferPointer, _ offset: Int) throws -> Int {
        guard offset >= 0, offset + 2 <= data.count else {
            throw PowerShellArchiveError.invalidArchive
        }
        let bytes = data.baseAddress!.assumingMemoryBound(to: UInt8.self)
        return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    private static func u32(_ data: UnsafeRawBufferPointer, _ offset: Int) throws -> Int {
        guard offset >= 0, offset + 4 <= data.count else {
            throw PowerShellArchiveError.invalidArchive
        }
        let bytes = data.baseAddress!.assumingMemoryBound(to: UInt8.self)
        return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 |
            Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
    }
}
