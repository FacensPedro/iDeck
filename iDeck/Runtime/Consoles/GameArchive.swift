// GameArchive.swift
// 3.3: .zip files of console games, BIOS files and emulator downloads. ZipExtractor is
// the IPA installer's: it keeps only Payload/<app>.app entries, skips files at the top
// and has no ZIP64, so a game's .zip came out empty and one over 4 GB was refused.
// This one takes every entry, with ZIP64 sizes and offsets, under the same path
// checks (no absolute paths, no "..", nothing outside the destination).

import Foundation

enum GameZip {
    enum Failure: LocalizedError {
        case invalid, unsupported, unsafe(String)
        /// 3.3: which entry and why, instead of "damaged" for every failure.
        case damaged(String, String)
        case unwritable(String, String)
        var errorDescription: String? {
            switch self {
            case .invalid: return tr("The .zip file is damaged.")
            case .damaged(let name, let reason): return tr("The .zip file is damaged at %@ (%@).", name, reason)
            case .unwritable(let name, let reason): return tr("%@ from the .zip could not be written (%@).", name, reason)
            case .unsupported: return tr("This .zip uses a method iDeck cannot unpack (encrypted, or not Deflate).")
            case .unsafe(let name): return tr("The .zip file has an unsafe path: %@", name)
            }
        }
    }

    /// Unpacks every file of `archive` into `destination`, keeping its folders.
    /// 3.3: the files are written in parallel (one per core, up to 4): folders are made
    /// first, then each entry inflates on its own thread straight from the mapping.
    static func extract(archive: URL, to destination: URL) throws {
        // 3.3.1: a file in iCloud Drive or another provider is fully downloaded first
        // (a coordinated read); mapping a file still arriving gave a .zip without its end.
        var coordinated = archive
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: archive, options: [], error: &coordinationError) { coordinated = $0 }
        // 3.3.1: what the file is, by its first bytes, not its name: a .7z or a RAR
        // renamed .zip said "no end of central directory".
        if let handle = try? FileHandle(forReadingFrom: coordinated) {
            let magic = [UInt8]((try? handle.read(upToCount: 8)) ?? Data())
            try? handle.close()
            if magic.starts(with: [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                var message = [CChar](repeating: 0, count: 512)
                guard ideck_7z_extract_all(coordinated.path, destination.path, &message, message.count) == 0 else {
                    throw ConsoleGames.SevenZipError(message: String(cString: message))
                }
                return
            }
            // 3.4: a RAR (by its first bytes, whatever the name): UnRAR, in parallel when it is not solid.
            if magic.starts(with: Array("Rar!".utf8)) {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                var message = [CChar](repeating: 0, count: 512)
                guard ideck_rar_extract_all(coordinated.path, destination.path, &message, message.count) == 0 else {
                    throw ConsoleGames.SevenZipError(message: String(cString: message))
                }
                return
            }
        }
        let data = try Data(contentsOf: coordinated, options: .alwaysMapped)
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        // 3.3.1: compared as built, not standardised. On iOS standardizedFileURL drops
        // "/private" from a path that exists (the folder) but not from one that does not
        // yet (the file), so every file of a .zip unpacked in the temporary folder looked
        // outside it ("unsafe path: APIChangeReport.html" for ICU). safeComponents already
        // refuses absolute paths and "..", so a target built from them stays inside.
        let root = destination.path.hasSuffix("/") ? String(destination.path.dropLast()) : destination.path
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var jobs: [(entry: Entry, target: URL)] = []
            for entry in try entries(raw) {
                guard let parts = safeComponents(entry.name) else { throw Failure.unsafe(String(entry.name.prefix(160))) }
                if parts.isEmpty { continue }
                let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
                guard target.path.hasPrefix(root + "/") else { throw Failure.unsafe(entry.name) }
                if entry.name.hasSuffix("/") || entry.name.hasSuffix("\\") {
                    try fm.createDirectory(at: target, withIntermediateDirectories: true)
                    continue
                }
                // macOS metadata is not part of a game.
                if parts.contains(where: { $0 == "__MACOSX" || $0 == ".DS_Store" || $0.hasPrefix("._") }) { continue }
                guard entry.flags & 1 == 0, entry.method == 0 || entry.method == 8 else {
                    // 3.3: say which: encrypted, or the method (9 is Deflate64, which Windows uses for big files).
                    AppLog.record("[game-zip] \(entry.name.suffix(80)): \(entry.flags & 1 != 0 ? "encrypted" : "method \(entry.method)")")
                    throw Failure.unsupported
                }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                jobs.append((entry, target))
            }
            // 3.3.1: what the entries will write, for the import's percentage.
            ideck_unpack_progress_add_total(UInt64(jobs.reduce(0) { $0 + max($1.entry.size, 0) }))
            let lock = NSLock()
            var failure: Error?
            let workers = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 1, jobs.count))
            let next = UnsafeMutablePointer<Int>.allocate(capacity: 1)
            next.initialize(to: 0)
            defer { next.deallocate() }
            DispatchQueue.concurrentPerform(iterations: workers) { _ in
                while true {
                    lock.lock()
                    let index = next.pointee
                    next.pointee += 1
                    let stop = failure != nil
                    lock.unlock()
                    guard !stop, index < jobs.count else { return }
                    do { try write(jobs[index].entry, to: jobs[index].target, from: raw) } catch {
                        lock.lock(); if failure == nil { failure = error }; lock.unlock()
                    }
                }
            }
            if let failure { throw failure }
        }
    }

    private static func write(_ entry: Entry, to target: URL, from raw: UnsafeRawBufferPointer) throws {
        let local = entry.localOffset
        let name = String(entry.name.suffix(80))
        guard (try? u32(raw, local)) == 0x0403_4b50 else { throw Failure.damaged(name, "no local header") }
        let start = local + 30 + ((try? u16(raw, local + 26)) ?? 0) + ((try? u16(raw, local + 28)) ?? 0)
        guard start >= 0, entry.compressed >= 0, start + entry.compressed <= raw.count else {
            throw Failure.damaged(name, "data past the end: the .zip is incomplete")
        }
        // O_NOFOLLOW still refuses links; a file of the same name (two entries whose
        // names come out alike) is replaced instead of failing the whole archive.
        let fd = open(target.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { throw Failure.unwritable(name, String(cString: strerror(errno))) }
        let base = raw.baseAddress!.advanced(by: start).assumingMemoryBound(to: UInt8.self)
        let status = entry.method == 0
            ? ideck_zip_write_to_fd(base, entry.compressed, fd)
            : ideck_zip_inflate_to_fd(base, entry.compressed, fd, UInt64(entry.size))
        close(fd)
        guard status == Int32(IDECK_ZIP_OK), entry.method == 8 || entry.compressed == entry.size else {
            try? FileManager.default.removeItem(at: target)
            if status == Int32(IDECK_ZIP_IO) { throw Failure.unwritable(name, "storage full or not writable") }
            throw Failure.damaged(name, entry.method == 8 ? "compressed data does not inflate to its size" : "stored size differs")
        }
    }

    static let cp437 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatinUS.rawValue)))

    struct Entry { let name: String; let flags: Int; let method: Int; let compressed: Int; let size: Int; let localOffset: Int }

    /// The central directory, with ZIP64 values where a field says 0xFFFFFFFF.
    static func entries(_ data: UnsafeRawBufferPointer) throws -> [Entry] {
        guard data.count >= 22 else { throw Failure.invalid }
        var eocd = -1
        var index = data.count - 22
        let lowest = max(0, data.count - 22 - 0xFFFF)
        while index >= lowest {
            if try u32(data, index) == 0x0605_4b50 { eocd = index; break }
            index -= 1
        }
        guard eocd >= 0 else {
            // 3.3.1: no central directory (a download cut short, or written as a stream):
            // the entries are read from their own local headers, as far as they go.
            let local = try localEntries(data)
            guard !local.isEmpty else { throw Failure.damaged("-", "no end of central directory: the .zip is incomplete or split in parts") }
            AppLog.record("[game-zip] no central directory; \(local.count) entr(ies) read from their local headers")
            return local
        }
        var count = try u16(data, eocd + 10)
        var directory = try u32(data, eocd + 16)
        // ZIP64 end of central directory, through its locator just before the EOCD.
        if (count == 0xFFFF || directory == 0xFFFF_FFFF), eocd >= 20, try u32(data, eocd - 20) == 0x0706_4b50 {
            let record = try u64(data, eocd - 12)
            guard try u32(data, record) == 0x0606_4b50 else { throw Failure.invalid }
            count = try u64(data, record + 32)
            directory = try u64(data, record + 48)
        }
        var list: [Entry] = []
        var cursor = directory
        for _ in 0..<count {
            guard (try? u32(data, cursor)) == 0x0201_4b50 else { throw Failure.damaged("-", "central directory entry \(list.count + 1) unreadable") }
            let flags = try u16(data, cursor + 8), method = try u16(data, cursor + 10)
            var compressed = try u32(data, cursor + 20), size = try u32(data, cursor + 24)
            let nameLength = try u16(data, cursor + 28), extraLength = try u16(data, cursor + 30)
            let commentLength = try u16(data, cursor + 32)
            var local = try u32(data, cursor + 42)
            let nameStart = cursor + 46
            guard nameStart + nameLength + extraLength <= data.count else { throw Failure.invalid }
            let nameBytes = UnsafeRawBufferPointer(rebasing: data[nameStart..<(nameStart + nameLength)])
            // 3.3: without the UTF-8 flag (bit 11) Windows' zips write names in DOS code page
            // 437; decoding those as UTF-8 turned accented names into the same "?" name.
            let name = (flags & 0x800 == 0 ? String(bytes: nameBytes, encoding: Self.cp437).flatMap { text in
                    nameBytes.allSatisfy({ $0 < 0x80 }) || String(bytes: nameBytes, encoding: .utf8) == nil ? text : nil } : nil)
                ?? String(bytes: nameBytes, encoding: .utf8) ?? String(decoding: nameBytes, as: UTF8.self)
            // ZIP64 extra field (0x0001): the 64-bit values, in order, for the fields that overflowed.
            var extra = nameStart + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = try u16(data, extra), length = try u16(data, extra + 2)
                if id == 0x0001 {
                    var field = extra + 4
                    if size == 0xFFFF_FFFF { size = try u64(data, field); field += 8 }
                    if compressed == 0xFFFF_FFFF { compressed = try u64(data, field); field += 8 }
                    if local == 0xFFFF_FFFF { local = try u64(data, field) }
                }
                extra += 4 + length
            }
            list.append(Entry(name: name, flags: flags, method: method, compressed: compressed, size: size, localOffset: local))
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return list
    }

    /// Entries from the local headers, front to back, for a .zip without its central
    /// directory. Stops at the first entry whose size is not in its header (a data
    /// descriptor) or whose data goes past the end.
    static func localEntries(_ data: UnsafeRawBufferPointer) throws -> [Entry] {
        var list: [Entry] = []
        var cursor = 0
        while cursor + 30 <= data.count, (try? u32(data, cursor)) == 0x0403_4b50 {
            let flags = try u16(data, cursor + 6), method = try u16(data, cursor + 8)
            var compressed = try u32(data, cursor + 18), size = try u32(data, cursor + 22)
            let nameLength = try u16(data, cursor + 26), extraLength = try u16(data, cursor + 28)
            let nameStart = cursor + 30
            guard nameStart + nameLength + extraLength <= data.count else { break }
            let nameBytes = UnsafeRawBufferPointer(rebasing: data[nameStart..<(nameStart + nameLength)])
            let name = String(bytes: nameBytes, encoding: .utf8) ?? String(bytes: nameBytes, encoding: Self.cp437) ?? ""
            var extra = nameStart + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = try u16(data, extra), length = try u16(data, extra + 2)
                if id == 0x0001 {
                    var field = extra + 4
                    if size == 0xFFFF_FFFF { size = try u64(data, field); field += 8 }
                    if compressed == 0xFFFF_FFFF { compressed = try u64(data, field) }
                }
                extra += 4 + length
            }
            if flags & 8 != 0, compressed == 0, !name.hasSuffix("/") { break }
            let end = extraEnd + compressed
            guard end <= data.count else { break }
            list.append(Entry(name: name, flags: flags, method: method, compressed: compressed, size: size, localOffset: cursor))
            cursor = end
            if flags & 8 != 0 {                     // the data descriptor after the data
                cursor += (try? u32(data, cursor)) == 0x0807_4b50 ? 16 : 12
            }
        }
        return list
    }

    /// The path's parts, or nil when it is absolute or climbs out with "..".
    static func safeComponents(_ raw: String) -> [String]? {
        let path = raw.replacingOccurrences(of: "\\", with: "/")
        guard !path.hasPrefix("/"), path.utf8.count <= 4096,
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        var result: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { return nil }
            guard !part.contains(":"), part.utf8.count <= 255 else { return nil }
            result.append(String(part))
        }
        return result
    }

    private static func u16(_ d: UnsafeRawBufferPointer, _ o: Int) throws -> Int {
        guard o >= 0, o + 2 <= d.count else { throw Failure.invalid }
        return Int(d[o]) | Int(d[o + 1]) << 8
    }

    private static func u32(_ d: UnsafeRawBufferPointer, _ o: Int) throws -> Int {
        guard o >= 0, o + 4 <= d.count else { throw Failure.invalid }
        return Int(d[o]) | Int(d[o + 1]) << 8 | Int(d[o + 2]) << 16 | Int(d[o + 3]) << 24
    }

    private static func u64(_ d: UnsafeRawBufferPointer, _ o: Int) throws -> Int {
        let low = try u32(d, o), high = try u32(d, o + 4)
        guard high < 0x8000_0000 else { throw Failure.invalid }
        return low | high << 32
    }
}
