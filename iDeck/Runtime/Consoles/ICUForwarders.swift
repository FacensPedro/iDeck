// ICUForwarders.swift
// 3.3: Qt 6 programs (RPCS3, PCSX2, DuckStation) import icuuc.dll, the ICU that Windows 10
// ships under that name with unversioned functions (u_strlen). Wine has none, and RPCS3
// stopped at once (c0000135, "Library icuuc.dll (which is needed by Qt6Core.dll) not
// found"). The Unicode project's own ICU build for Windows has the same code with
// versioned names (icuuc78.dll, u_strlen_78). iDeck downloads it once, puts it beside
// the emulator, and writes icuuc.dll and icuin.dll there: two small DLLs that hold only
// export forwarders, each unversioned name to the versioned one ("u_strlen" ->
// "icuuc78.u_strlen_78"). Windows' loader (and Wine's) follows them to the real ICU.

import Foundation

enum ICUForwarders {
    enum Failure: LocalizedError {
        case download, files
        var errorDescription: String? {
            switch self {
            case .download: return tr("ICU (a library the emulator needs) could not be downloaded. Try again later.")
            case .files: return tr("The ICU download did not have the files the emulator needs.")
            }
        }
    }

    /// Whether the folder holds a Qt 6 program, which needs ICU.
    static func needed(in folder: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: folder.appendingPathComponent("Qt6Core.dll").path)
            && !fm.fileExists(atPath: folder.appendingPathComponent("icuuc.dll").path)
    }

    /// Downloads ICU and writes the forwarders beside the program, once.
    /// 3.3.1: the newest release with a Windows x64 build (the latest release can be one
    /// without it), and the files are checked afterwards: before, a launch could go on
    /// with no icuuc.dll and stop at once on c0000135.
    static func ensure(in folder: URL) async throws {
        guard needed(in: folder) else { return }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/unicode-org/icu/releases?per_page=10")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        struct Release: Decodable { struct Asset: Decodable { let name: String; let browser_download_url: URL }; let assets: [Asset] }
        guard let (data, _) = try? await ConsoleDownload.data(request),
              let releases = try? JSONDecoder().decode([Release].self, from: data),
              let asset = releases.lazy.compactMap({ $0.assets.first(where: { isWindowsBuild($0.name) }) }).first,
              let (zip, _) = try? await ConsoleDownload.file(asset.browser_download_url) else {
            AppLog.record("[icu] no Windows x64 build of ICU could be downloaded")
            throw Failure.download
        }
        defer { try? FileManager.default.removeItem(at: zip) }
        do {
            try await Task.detached(priority: .utility) { try install(zip: zip, into: folder) }.value
        } catch {
            AppLog.record("[icu] \(asset.name): \(error.localizedDescription)")
            throw error
        }
        let fm = FileManager.default
        guard ["icuuc.dll", "icuin.dll"].allSatisfy({ fm.fileExists(atPath: folder.appendingPathComponent($0).path) }) else {
            throw Failure.files
        }
        AppLog.record("[icu] \(asset.name): icuuc.dll and icuin.dll forward to it beside \(folder.lastPathComponent)'s Qt 6")
    }

    static func isWindowsBuild(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("win64") && lower.hasSuffix(".zip") && !lower.contains("pdb")
    }

    static func install(zip: URL, into folder: URL) throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("ideck-icu-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        try GameZip.extract(archive: zip, to: temp)
        // Some ICU releases put the Windows files in a second .zip inside the download.
        if let walker = fm.enumerator(at: temp, includingPropertiesForKeys: nil) {
            let inner = walker.compactMap { $0 as? URL }.filter { $0.pathExtension.lowercased() == "zip" }
            for (index, file) in inner.enumerated() {
                try GameZip.extract(archive: file, to: temp.appendingPathComponent("inner-\(index)", isDirectory: true))
            }
        }
        var found: [String: URL] = [:]       // "uc", "in", "dt" -> file
        var version = ""
        if let walker = fm.enumerator(at: temp, includingPropertiesForKeys: nil) {
            for case let url as URL in walker where url.path.lowercased().contains("bin64") {
                let name = url.lastPathComponent.lowercased()
                for kind in ["uc", "in", "dt"] {
                    guard name.hasPrefix("icu" + kind), name.hasSuffix(".dll") else { continue }
                    let digits = name.dropFirst(5).dropLast(4)
                    guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { continue }
                    found[kind] = url
                    version = String(digits)
                }
            }
        }
        guard let uc = found["uc"], let i18n = found["in"], found["dt"] != nil, !version.isEmpty else { throw Failure.files }
        for (_, file) in found {
            let target = folder.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: file, to: target)
        }
        let suffix = "_" + version
        func forwards(_ file: URL, module: String) -> [(String, String)] {
            exportNames(file).compactMap { name in
                guard name.hasSuffix(suffix) else { return nil }        // C++ names stay out, as in Windows' ICU
                return (String(name.dropLast(suffix.count)), module + "." + name)
            }
        }
        let common = forwards(uc, module: "icuuc" + version)
        let i18nNames = forwards(i18n, module: "icuin" + version)
        guard !common.isEmpty else { throw Failure.files }
        try forwarder(name: "icuuc.dll", exports: common + i18nNames).write(to: folder.appendingPathComponent("icuuc.dll"))
        try forwarder(name: "icuin.dll", exports: i18nNames + common).write(to: folder.appendingPathComponent("icuin.dll"))
    }

    // MARK: PE

    /// The names a DLL exports.
    static func exportNames(_ file: URL) -> [String] {
        guard let d = try? Data(contentsOf: file, options: .alwaysMapped), d.count > 0x40 else { return [] }
        let b = [UInt8](d)
        func u16(_ o: Int) -> Int { o + 2 <= b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 4 <= b.count ? u16(o) | u16(o + 2) << 16 : 0 }
        let pe = u32(0x3C)
        guard u32(pe) == 0x4550 else { return [] }
        let sections = u16(pe + 6), optional = pe + 24, optionalSize = u16(pe + 20)
        let directories = optional + (u16(optional) == 0x20B ? 112 : 96)
        let exportRVA = u32(directories)
        func offset(_ rva: Int) -> Int? {
            for i in 0..<sections {
                let s = optional + optionalSize + 40 * i
                let va = u32(s + 12), size = max(u32(s + 8), u32(s + 16)), raw = u32(s + 20)
                if rva >= va && rva < va + size { return raw + rva - va }
            }
            return nil
        }
        guard exportRVA != 0, let dir = offset(exportRVA), let names = offset(u32(dir + 32)) else { return [] }
        var out: [String] = []
        for i in 0..<min(u32(dir + 24), 20_000) {
            guard let at = offset(u32(names + 4 * i)) else { continue }
            var end = at
            while end < b.count, b[end] != 0, end - at < 512 { end += 1 }
            out.append(String(decoding: b[at..<end], as: UTF8.self))
        }
        return out
    }

    /// An x64 DLL whose export table only forwards: no code, no imports.
    static func forwarder(name: String, exports raw: [(String, String)]) -> Data {
        var seen = Set<String>()
        let exports = raw.filter { seen.insert($0.0).inserted }.sorted { Array($0.0.utf8).lexicographicallyPrecedes(Array($1.0.utf8)) }
        let count = exports.count
        let sectionRVA = 0x1000, headerSize = 0x400
        // .edata: directory, address table, name pointers, ordinals, then the strings.
        let functions = 40, namesTable = functions + 4 * count, ordinals = namesTable + 4 * count
        var strings = Data()
        var stringsStart = ordinals + 2 * count
        stringsStart = (stringsStart + 3) & ~3
        func addString(_ s: String) -> Int {
            let at = stringsStart + strings.count
            strings.append(contentsOf: Array(s.utf8)); strings.append(0)
            return sectionRVA + at
        }
        let dllName = addString(name)
        var forwardRVAs: [Int] = [], nameRVAs: [Int] = []
        for (export, target) in exports {
            nameRVAs.append(addString(export))
            forwardRVAs.append(addString(target))
        }
        var section = Data(count: stringsStart)
        func put32(_ value: Int, _ at: Int, _ d: inout Data) { for k in 0..<4 { d[at + k] = UInt8((value >> (8 * k)) & 0xFF) } }
        func put16(_ value: Int, _ at: Int, _ d: inout Data) { for k in 0..<2 { d[at + k] = UInt8((value >> (8 * k)) & 0xFF) } }
        put32(dllName, 12, &section)
        put32(1, 16, &section)                       // ordinal base
        put32(count, 20, &section); put32(count, 24, &section)
        put32(sectionRVA + functions, 28, &section)
        put32(sectionRVA + namesTable, 32, &section)
        put32(sectionRVA + ordinals, 36, &section)
        for i in 0..<count {
            put32(forwardRVAs[i], functions + 4 * i, &section)
            put32(nameRVAs[i], namesTable + 4 * i, &section)
            put16(i, ordinals + 2 * i, &section)
        }
        section.append(strings)
        let virtualSize = section.count
        let rawSize = (virtualSize + 0x1FF) & ~0x1FF
        section.append(Data(count: rawSize - virtualSize))

        var h = Data(count: headerSize)
        h[0] = 0x4D; h[1] = 0x5A
        put32(0x40, 0x3C, &h)
        let pe = 0x40
        put32(0x4550, pe, &h)
        put16(0x8664, pe + 4, &h)                   // x64
        put16(1, pe + 6, &h)                        // one section
        put16(240, pe + 20, &h)                     // PE32+ optional header
        put16(0x2022, pe + 22, &h)                  // executable image, large address aware, DLL
        let o = pe + 24
        put16(0x20B, o, &h)
        put32(0, o + 16, &h)                        // no entry point
        // Image base 0x180000000.
        put32(0x8000_0000, o + 24, &h); put32(0x1, o + 28, &h)
        put32(0x1000, o + 32, &h); put32(0x200, o + 36, &h)
        put16(6, o + 40, &h); put16(6, o + 48, &h)
        let imageSize = sectionRVA + ((virtualSize + 0xFFF) & ~0xFFF)
        put32(imageSize, o + 56, &h); put32(headerSize, o + 60, &h)
        put16(3, o + 68, &h)                        // console subsystem
        put16(0x100, o + 70, &h)                    // NX compatible
        put32(0x100000, o + 72, &h); put32(0x1000, o + 80, &h)   // stack
        put32(0x100000, o + 88, &h); put32(0x1000, o + 96, &h)   // heap
        put32(16, o + 108, &h)
        put32(sectionRVA, o + 112, &h); put32(virtualSize, o + 116, &h)   // export directory
        let s = o + 240
        for (i, c) in ".edata".utf8.enumerated() { h[s + i] = c }
        put32(virtualSize, s + 8, &h); put32(sectionRVA, s + 12, &h)
        put32(rawSize, s + 16, &h); put32(headerSize, s + 20, &h)
        put32(0x4000_0040, s + 36, &h)              // initialized data, readable
        return h + section
    }
}

/// 3.4: a stand-in for Windows' colour management (mscms.dll) beside a Qt 6 emulator.
/// Its x64 functions answer "no colour profile" (OpenColorProfileW returns no handle,
/// GetColorProfileFromHandle fails, CloseColorProfile succeeds), so Qt's window plugin
/// falls back to sRGB instead of calling Wine's ARM64EC mscms, which stopped every PS1
/// start. Built from tools/mscms-stub/mscms.c by tools/mscms-stub/build.sh (2 KB).
enum QtColorStub {
    static let base64 = "TVp4AAEAAAAEAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAeAAAAA4fug4AtAnNIbgBTM0hVGhpcyBwcm9ncmFtIGNhbm5vdCBiZSBydW4gaW4gRE9TIG1vZGUuJAAAUEUAAGSGAgAhBJTgAAAAAAAAAADwACIgCwIOAAACAAAAAgAAAAAAAAAAAAAAEAAAAAAAgAEAAAAAEAAAAAIAAAYAAAAAAAAABgAAAAAAAAAAMAAAAAQAAAAAAAACAGABAAAQAAAAAAAAEAAAAAAAAAAAEAAAAAAAABAAAAAAAAAAAAAAEAAAABwgAAC7AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAALnRleHQAAADmAAAAABAAAAACAAAABAAAAAAAAAAAAAAAAAAAIAAAYC5yZGF0YQAA1wEAAAAgAAAAAgAAAAYAAAAAAAAAAAAAAAAAAEAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADHAw2ZmZmYuDx+EAAAAAAAxwMNmZmZmLg8fhAAAAAAATYXAdAdBxwAAAAAAMcDDkDHAw2ZmZmYuDx+EAAAAAAC4AQAAAMNmLg8fhAAAAAAAMcDDZmZmZi4PH4QAAAAAADHAw2ZmZmYuDx+EAAAAAAAxwMNmZmZmLg8fhAAAAAAAMcDDZmZmZi4PH4QAAAAAAEiLRCQ4SIXAdAbHAAAAAAAxwMNmZmZmLg8fhAAAAAAAMcDDZmZmZi4PH4QAAAAAAE2FwHQHQccAAAAAALgBAAAAw2ZmZmZmLg8fhAAAAAAAuAEAAADDzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMzMAAAAACEElOAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEQgAAABAAAADAAAAAwAAABOIAAAfiAAAK4gAABtc2Ntcy5kbGwAQBAAAIAQAAAgEAAAMBAAAHAQAAAQEAAAABAAAFAQAACwEAAAkBAAAMAQAABgEAAAxiAAANggAADrIAAABSEAABshAAA5IQAASyEAAF0hAABxIQAAiyEAAKkhAADCIQAAAAABAAIAAwAEAAUABgAHAAgACQAKAAsAQ2xvc2VDb2xvclByb2ZpbGUAR2V0Q29sb3JEaXJlY3RvcnlXAEdldENvbG9yUHJvZmlsZUZyb21IYW5kbGUAR2V0Q29sb3JQcm9maWxlSGVhZGVyAEdldFN0YW5kYXJkQ29sb3JTcGFjZVByb2ZpbGVXAE9wZW5Db2xvclByb2ZpbGVBAE9wZW5Db2xvclByb2ZpbGVXAFdjc0NyZWF0ZUljY1Byb2ZpbGUAV2NzR2V0RGVmYXVsdENvbG9yUHJvZmlsZQBXY3NHZXREZWZhdWx0Q29sb3JQcm9maWxlU2l6ZQBXY3NHZXRVc2VQZXJVc2VyUHJvZmlsZXMAV2NzT3BlbkNvbG9yUHJvZmlsZVcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

    /// Writes mscms.dll beside the emulator (and replaces a different file there).
    static func install(beside exe: URL) {
        guard let data = Data(base64Encoded: base64) else { return }
        let target = exe.deletingLastPathComponent().appendingPathComponent("mscms.dll")
        if (try? Data(contentsOf: target)) == data { return }
        try? data.write(to: target, options: .atomic)
        AppLog.record("[qt-mscms] mscms.dll (no colour profile) written beside \(exe.lastPathComponent)")
    }
}
