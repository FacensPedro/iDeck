// GuestCodeDump.swift
// 3.3: when a Windows program dies in translated code, the Wine log names the guest
// address ("[rsp-trunc] ... guest_rip=0x24217df", Ubisoft Connect's upc.exe) but reads
// "x86 @rip UNREADABLE": the instruction there is unknown. iDeck reads those bytes from
// the program's file on disk (the module the address falls in, by its load address in the
// log) and writes them to its log, so the instruction the translator did not handle is
// known (a direct system call, int 0x2e / sysenter / syscall, is the suspect).

import Foundation

enum GuestCodeDump {
    static func record(log data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        // Every faulting guest address, once.
        var rips: [UInt64] = []
        for match in text.matches(#"guest_rip=0x([0-9a-fA-F]+)"#) {
            if let v = UInt64(match, radix: 16), v > 0x10000, !rips.contains(v) { rips.append(v) }
            if rips.count >= 4 { break }
        }
        guard !rips.isEmpty else { return }
        // Loaded modules: 'Loaded L"C:\\...\\upc.exe" at 00400000: native'.
        var modules: [(path: String, base: UInt64)] = []
        for line in text.split(separator: "\n") where line.contains("build_module Loaded L\"") && line.contains(": native") {
            guard let q1 = line.range(of: "L\""), let q2 = line.range(of: "\" at ", range: q1.upperBound..<line.endIndex) else { continue }
            let path = String(line[q1.upperBound..<q2.lowerBound]).replacingOccurrences(of: "\\\\", with: "\\")
            let rest = line[q2.upperBound...].prefix { $0.isHexDigit }
            if let base = UInt64(rest, radix: 16) { modules.append((path, base)) }
        }
        for rip in rips {
            let low = rip & 0xFFFF_FFFF
            // The module whose image holds the address: the highest base below it. Several
            // processes load their programs at 0x400000, so every one at that base is tried.
            let below = modules.filter { ($0.base & 0xFFFF_FFFF) <= low }
            guard let top = below.map({ $0.base & 0xFFFF_FFFF }).max() else { continue }
            var seen = Set<String>()
            for module in below where module.base & 0xFFFF_FFFF == top && seen.insert(module.path.lowercased()).inserted {
                guard let file = windowsFile(module.path), let bytes = codeBytes(file: file, rva: low - top) else { continue }
                let name = (module.path as NSString).lastPathComponent
                AppLog.record(String(format: "[guest-code] %@+0x%llx (guest 0x%llx), bytes -16..+16: ", name, low - top, rip)
                              + bytes.map { String(format: "%02x", $0) }.joined(separator: " "))
            }
        }
    }

    static func windowsFile(_ path: String) -> URL? {
        guard path.count > 3, path.dropFirst().hasPrefix(":\\") else { return nil }
        let drive = WindowsInstallerEnvironment.documents.appendingPathComponent("wine/drive_c", isDirectory: true)
        let parts = path.dropFirst(3).split(separator: "\\").map(String.init)
        var url = drive
        for part in parts {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
            guard let match = names.first(where: { $0.caseInsensitiveCompare(part) == .orderedSame }) else { return nil }
            url.appendPathComponent(match)
        }
        return url
    }

    /// 16 bytes before and after `rva`, from the section that holds it.
    static func codeBytes(file: URL, rva: UInt64) -> [UInt8]? {
        guard let d = try? Data(contentsOf: file, options: .alwaysMapped), d.count > 0x40 else { return nil }
        func u16(_ o: Int) -> Int { o + 2 <= d.count ? Int(d[o]) | Int(d[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 4 <= d.count ? u16(o) | u16(o + 2) << 16 : 0 }
        let pe = u32(0x3C)
        guard u32(pe) == 0x4550 else { return nil }
        let sections = u16(pe + 6), table = pe + 24 + u16(pe + 20)
        for i in 0..<sections {
            let s = table + 40 * i
            let va = u32(s + 12), size = max(u32(s + 8), u32(s + 16)), raw = u32(s + 20)
            guard rva >= va, rva < va + size else { continue }
            let at = raw + Int(rva) - va
            let from = max(0, at - 16), to = min(d.count, at + 16)
            guard from < to else { return nil }
            return [UInt8](d[from..<to])
        }
        return nil
    }
}

private extension String {
    /// The first capture group of every match.
    func matches(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap {
            Range($0.range(at: 1), in: self).map { String(self[$0]) }
        }
    }
}
