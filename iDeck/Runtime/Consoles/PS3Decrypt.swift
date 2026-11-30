// PS3Decrypt.swift
// 3.3.1: what PS3DEC does, inside iDeck. A PS3 disc image dumped as Redump dumps it
// keeps the disc's encryption: sector 0 lists the plain regions (count, then each
// region's first and last sector, big-endian), and every sector between two plain
// regions is AES-128-CBC encrypted with the disc's key, the IV being the sector
// number (big-endian, in the IV's last 4 bytes). RPCS3 cannot read such an image.
// The key comes with the dump as a .dkey file (32 hex digits) beside the .iso, as
// PS3DEC takes it (16 bytes, or 32 hex digits). iDeck checks the key on EBOOT.BIN first, then decrypts the
// image in place (no second copy of a 25 GB file), several sectors at a time on
// every core, and keeps its progress beside the image so an interrupted run
// continues where it stopped.

import CommonCrypto
import Foundation

enum PS3Decrypt {
    enum Failure: LocalizedError {
        case noKey, wrongKey, io(String)
        var errorDescription: String? {
            switch self {
            case .noKey: return tr("This PS3 disc image is encrypted. Put its key (.dkey file, as Redump gives it) beside the .iso with the same name, or import it, then start the game again.")
            case .wrongKey: return tr("The .dkey file is not the key of this PS3 disc image.")
            case .io(let reason): return tr("The PS3 disc image could not be decrypted (%@).", reason)
            }
        }
    }

    static let sector = 2048

    struct Region { let first: UInt32; let last: UInt32 }   // encrypted sectors, inclusive

    static func progressURL(_ iso: URL) -> URL {
        iso.deletingLastPathComponent().appendingPathComponent(iso.lastPathComponent + ".ideck-decrypting")
    }

    /// The encrypted ranges from sector 0, or nil when the image has no region table.
    static func regions(_ iso: URL) -> [Region]? {
        guard let handle = try? FileHandle(forReadingFrom: iso) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 2 * sector), head.count == 2 * sector else { return nil }
        let b = [UInt8](head)
        guard Array(b[sector..<(sector + 12)]) == Array("PlayStation3".utf8) else { return nil }
        func be(_ o: Int) -> UInt32 { UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3]) }
        let plain = Int(be(0))
        guard plain >= 1, plain <= 128 else { return nil }
        var list: [Region] = []
        for i in 0..<(plain - 1) {
            let end = be(12 + 8 * i), nextStart = be(8 + 8 * (i + 1))
            if nextStart > end + 1 { list.append(Region(first: end + 1, last: nextStart - 1)) }
        }
        return list
    }

    /// The disc key: <image name>.dkey beside it, else the only .dkey in its folder.
    static func key(for iso: URL) -> [UInt8]? {
        let fm = FileManager.default
        let folder = iso.deletingLastPathComponent()
        var candidates = [iso.deletingPathExtension().appendingPathExtension("dkey"), iso.appendingPathExtension("dkey")]
        let all = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "dkey" }
        if all.count == 1 { candidates += all }
        for url in candidates {
            // Redump's .dkey download is the 16 bytes themselves; others write them in hex.
            if let raw = try? Data(contentsOf: url), raw.count == 16 { return [UInt8](raw) }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let hex = text.filter(\.isHexDigit)
            guard hex.count == 32 else { continue }
            var bytes: [UInt8] = []
            var index = hex.startIndex
            while index < hex.endIndex {
                let next = hex.index(index, offsetBy: 2)
                bytes.append(UInt8(hex[index..<next], radix: 16)!)
                index = next
            }
            return bytes
        }
        return nil
    }

    static func decryptSectors(_ buffer: UnsafeMutableRawPointer, count: Int, firstSector: UInt32, key: [UInt8]) -> Bool {
        var ok = true
        for i in 0..<count {
            var iv = [UInt8](repeating: 0, count: 16)
            let number = firstSector + UInt32(i)
            iv[12] = UInt8(number >> 24); iv[13] = UInt8((number >> 16) & 0xFF)
            iv[14] = UInt8((number >> 8) & 0xFF); iv[15] = UInt8(number & 0xFF)
            let data = buffer.advanced(by: i * sector)
            var moved = 0
            let status = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), 0,
                                 key, key.count, iv, data, sector, data, sector, &moved)
            if status != CCCryptorStatus(kCCSuccess) { ok = false }
        }
        return ok
    }

    /// Whether the image still has encrypted sectors to decrypt.
    static func needsDecryption(_ iso: URL) -> Bool {
        if FileManager.default.fileExists(atPath: progressURL(iso).path) { return true }
        guard let regions = regions(iso), !regions.isEmpty else { return false }
        guard let eboot = ConsoleDisc.ps3EbootSector(iso) else {
            AppLog.record("[ps3-decrypt] \(iso.lastPathComponent): encrypted regions but no PS3_GAME/USRDIR/EBOOT.BIN found")
            return false
        }
        guard regions.contains(where: { eboot >= $0.first && eboot <= $0.last }) else { return false }
        return !isSCE(readSector(iso, eboot))
    }

    /// A PS3 program (SELF) starts with "SCE\0".
    private static func isSCE(_ bytes: [UInt8]) -> Bool { bytes.count >= 4 && Array(bytes[0..<4]) == [0x53, 0x43, 0x45, 0] }

    private static func readSector(_ iso: URL, _ number: UInt32) -> [UInt8] {
        guard let handle = try? FileHandle(forReadingFrom: iso) else { return [] }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(number) * UInt64(sector))) != nil,
              let data = try? handle.read(upToCount: sector) else { return [] }
        return [UInt8](data)
    }

    /// Decrypts the image in place. `progress` gets 0...1.
    static func decrypt(_ iso: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        guard let key = key(for: iso) else { throw Failure.noKey }
        guard let regions = regions(iso) else { throw Failure.io("no region table") }
        let marker = progressURL(iso)
        var done = UInt32((try? String(contentsOf: marker, encoding: .utf8)).flatMap { UInt32($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0)
        let resuming = FileManager.default.fileExists(atPath: marker.path)
        if !resuming {
            // The key is checked on EBOOT.BIN before anything is written.
            if let eboot = ConsoleDisc.ps3EbootSector(iso), regions.contains(where: { eboot >= $0.first && eboot <= $0.last }) {
                var bytes = readSector(iso, eboot)
                guard bytes.count == sector else { throw Failure.io("short read") }
                _ = bytes.withUnsafeMutableBytes { decryptSectors($0.baseAddress!, count: 1, firstSector: eboot, key: key) }
                guard isSCE(bytes) else { throw Failure.wrongKey }
            }
            done = 0
            try? "0".write(to: marker, atomically: true, encoding: .utf8)
        }
        let fd = open(iso.path, O_RDWR)
        guard fd >= 0 else { throw Failure.io(String(cString: strerror(errno))) }
        defer { close(fd) }
        let total = regions.reduce(0.0) { $0 + Double($1.last - $1.first + 1) }
        var finished = regions.reduce(0.0) { sum, r in sum + Double(done > r.last ? r.last - r.first + 1 : done > r.first ? done - r.first : 0) }
        let chunk: UInt32 = 4096                 // 8 MB per job
        let workers = max(1, min(6, ProcessInfo.processInfo.activeProcessorCount))
        for region in regions where region.last >= done {
            var start = max(region.first, done)
            while start <= region.last {
                // One batch: `workers` chunks in parallel, then the progress is saved.
                var jobs: [(UInt32, Int)] = []
                var cursor = start
                while jobs.count < workers, cursor <= region.last {
                    let count = Int(min(chunk, region.last - cursor + 1))
                    jobs.append((cursor, count)); cursor += UInt32(count)
                }
                let lock = NSLock()
                var failure: String?
                DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
                    let (first, count) = jobs[index]
                    let bytes = count * sector
                    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
                    defer { buffer.deallocate() }
                    let offset = off_t(first) * off_t(sector)
                    var problem: String?
                    if pread(fd, buffer, bytes, offset) != bytes { problem = "read: " + String(cString: strerror(errno)) }
                    else if !decryptSectors(buffer, count: count, firstSector: first, key: key) { problem = "AES" }
                    else if pwrite(fd, buffer, bytes, offset) != bytes { problem = "write: " + String(cString: strerror(errno)) }
                    if let problem { lock.lock(); failure = failure ?? problem; lock.unlock() }
                }
                if let failure { throw Failure.io(failure) }
                fsync(fd)
                finished += Double(cursor - start)
                start = cursor
                try? String(start).write(to: marker, atomically: true, encoding: .utf8)
                progress(min(1, finished / max(total, 1)))
            }
        }
        try? FileManager.default.removeItem(at: marker)
        AppLog.record("[ps3-decrypt] \(iso.lastPathComponent): \(regions.count) encrypted region(s) decrypted with its .dkey")
    }
}
