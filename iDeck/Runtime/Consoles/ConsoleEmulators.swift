// ConsoleEmulators.swift
// Console games: their Windows emulators (xemu, Xenia Canary, DuckStation, PCSX2,
// RPCS3) run under Wine like any Windows program, with the game as argument.

import Foundation
import UIKit

enum GameConsole: String, CaseIterable, Codable, Identifiable {
    case xbox, xbox360, ps1, ps2, ps3

    var id: String { rawValue }
    var title: String {
        switch self {
        case .xbox: return "Xbox"
        case .xbox360: return "Xbox 360"
        case .ps1: return "PlayStation"
        case .ps2: return "PlayStation 2"
        case .ps3: return "PlayStation 3"
        }
    }
    /// Folder under C:\iDeck\ROMs and C:\iDeck\Emulators.
    var folder: String {
        switch self {
        case .xbox: return "Xbox"
        case .xbox360: return "Xbox360"
        case .ps1: return "PS1"
        case .ps2: return "PS2"
        case .ps3: return "PS3"
        }
    }
    var isPlayStation: Bool { self == .ps1 || self == .ps2 || self == .ps3 }

    /// Disc and game files each emulator opens. A game can also be a folder (a PS1
    /// .cue with its tracks, a PS3 game folder), unpacked from a .zip or .7z.
    var extensions: [String] {
        switch self {
        case .xbox: return ["iso", "xiso"]
        case .xbox360: return ["iso", "xex", "zar"]
        case .ps1: return ["cue", "chd", "pbp", "bin", "img", "m3u", "ecm", "iso"]
        case .ps2: return ["iso", "chd", "cso", "bin", "gz"]
        case .ps3: return ["iso", "dec"]
        }
    }

    /// The on-screen controller drawn for its games (Windows programs: Xbox).
    var padStyle: VirtualPadStyle {
        switch self {
        case .xbox, .xbox360: return .xbox
        case .ps1: return .dualShock1
        case .ps2: return .dualShock2
        case .ps3: return .dualShock3
        }
    }
}

/// One emulator, fetched from its project's GitHub releases on first use.
struct ConsoleEmulator {
    let console: GameConsole
    let name: String
    let repository: String          // owner/name
    /// A release tag to fetch instead of the latest release (DuckStation's rolling "latest").
    var tag: String? = nil
    let assetMatches: (String) -> Bool
    let executable: String
    /// A word in its program's name, to find it when the download names it differently.
    let stem: String
    /// Folders and files beside the program that are the user's, never the emulator's:
    /// system files, BIOS, memory cards, save states and game saves stay when the
    /// emulator is downloaded again (3.3, automatic saves).
    var kept: Set<String> = ["system"]

    /// 3.4: iDeck's own xemu build (.github/workflows/xemu.yml, release "xemu-ideck"):
    /// upstream xemu with patches/xemu, which draws without geometry shaders (the GPU on
    /// iOS has none, and the official build stopped on its first shader) and targets
    /// x86-64-v2, without the AVX the official build needs.
    static let xemu = ConsoleEmulator(
        console: .xbox, name: "xemu", repository: "FacensPedro/iDeck", tag: "xemu-ideck",
        assetMatches: { $0.lowercased() == "xemu-ideck-windows-x86_64.zip" },
        executable: "xemu.exe", stem: "xemu")

    /// Marks an emulator folder that holds iDeck's own build (xemu): an official xemu
    /// installed before is replaced at the next start.
    static let ownBuildMarker = ".ideck-build"
    var needsOwnBuild: Bool { repository == "FacensPedro/iDeck" }

    static let xenia = ConsoleEmulator(
        console: .xbox360, name: "Xenia Canary", repository: "xenia-canary/xenia-canary-releases",
        assetMatches: { $0.lowercased().contains("windows") && $0.lowercased().hasSuffix(".zip") },
        executable: "xenia_canary.exe", stem: "xenia",
        kept: ["system", "content", "cache", "portable.txt", "xenia-canary.config.toml"])

    static let duckStation = ConsoleEmulator(
        console: .ps1, name: "DuckStation", repository: "stenzek/duckstation", tag: "latest",
        assetMatches: { let n = $0.lowercased(); return n.contains("windows-x64") && n.hasSuffix(".zip") && !n.contains("symbols") },
        executable: "duckstation-qt-x64-ReleaseLTCG.exe", stem: "duckstation",
        kept: ["system", "bios", "memcards", "savestates", "settings.ini", "portable.txt", "covers"])

    static let pcsx2 = ConsoleEmulator(
        console: .ps2, name: "PCSX2", repository: "PCSX2/pcsx2",
        assetMatches: { let n = $0.lowercased(); return n.contains("windows-x64") && (n.hasSuffix(".7z") || n.hasSuffix(".zip")) && !n.contains("symbols") },
        executable: "pcsx2-qt.exe", stem: "pcsx2",
        kept: ["system", "bios", "memcards", "sstates", "inis", "portable.ini", "portable.txt", "covers"])

    static let rpcs3 = ConsoleEmulator(
        console: .ps3, name: "RPCS3", repository: "RPCS3/rpcs3-binaries-win",
        assetMatches: { let n = $0.lowercased(); return n.contains("win64") && (n.hasSuffix(".7z") || n.hasSuffix(".zip")) },
        executable: "rpcs3.exe", stem: "rpcs3",
        kept: ["system", "dev_hdd0", "dev_hdd1", "dev_flash", "dev_flash2", "dev_flash3", "dev_usb000",
               "config", "savestates", "config.yml"])

    static func of(_ console: GameConsole) -> ConsoleEmulator {
        switch console {
        case .xbox: return xemu
        case .xbox360: return xenia
        case .ps1: return duckStation
        case .ps2: return pcsx2
        case .ps3: return rpcs3
        }
    }

    static var root: URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/Emulators", isDirectory: true)
    }

    var folder: URL { Self.root.appendingPathComponent(console.folder, isDirectory: true) }

    /// The emulator's program when it is installed: the expected name, else any .exe
    /// whose name contains the emulator's ("xenia", "duckstation"), a few folders deep.
    /// The Xenia Canary download named its program differently from xenia_canary.exe,
    /// and iDeck said it was missing.
    var installedExecutable: URL? {
        let fm = FileManager.default
        let direct = folder.appendingPathComponent(executable)
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        var candidates: [URL] = []
        for case let url as URL in walker {
            if walker.level > 4 { walker.skipDescendants(); continue }
            let name = url.lastPathComponent.lowercased()
            if name == executable.lowercased() { return url }
            if name.hasSuffix(".exe"), name.contains(stem), !name.contains("crash") { candidates.append(url) }
        }
        // The emulator itself before helpers such as an updater; Qt builds first.
        return candidates.sorted { a, b in
            func rank(_ url: URL) -> (Int, Int, Int, Int) {
                let n = url.lastPathComponent.lowercased()
                return (n.contains("canary") || n.contains("qt") ? 0 : 1, n.contains("update") ? 1 : 0,
                        n.contains("debug") ? 1 : 0, n.count)
            }
            return rank(a) < rank(b)
        }.first
    }

    enum InstallError: LocalizedError {
        case noAsset(String)
        case missingExecutable(String)
        case unpack(String)
        var errorDescription: String? {
            switch self {
            case .noAsset(let name): return tr("%@ has no Windows download in its latest release.", name)
            case .missingExecutable(let name): return tr("%@ was downloaded, but its program is missing.", name)
            case .unpack(let message): return tr(message)
            }
        }
    }

    /// Downloads and unpacks the latest Windows release into C:\iDeck\Emulators.
    func install() async throws -> URL {
        let marker = folder.appendingPathComponent(Self.ownBuildMarker)
        if let existing = installedExecutable,
           !needsOwnBuild || FileManager.default.fileExists(atPath: marker.path) { return existing }
        let release = tag.map { "tags/" + $0 } ?? "latest"
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/\(release)")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await ConsoleDownload.data(request)
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let assets: [Asset]
        }
        let decoded = try JSONDecoder().decode(Release.self, from: data)
        guard let asset = decoded.assets.first(where: { assetMatches($0.name) }) else { throw InstallError.noAsset(name) }
        let (temporary, _) = try await ConsoleDownload.file(asset.browser_download_url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let fm = FileManager.default
        // A new download replaces the emulator's files, never the console's own
        // system files the user added (ConsoleEmulator.kept, ConsoleGames.SystemFile).
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !kept.contains(name) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
        let target = folder
        let sevenZip = asset.name.lowercased().hasSuffix(".7z")
        try await Task.detached(priority: .utility) {
            if sevenZip {
                // PCSX2 and RPCS3 publish .7z downloads.
                var message = [CChar](repeating: 0, count: 512)
                guard ideck_7z_extract_all(temporary.path, target.path, &message, message.count) == 0 else {
                    throw InstallError.unpack(String(cString: message))
                }
            } else {
                try GameZip.extract(archive: temporary, to: target)
            }
            // An archive inside the download (a .zip in the .zip): unpacked in place.
            let fm = FileManager.default
            for name in (try? fm.contentsOfDirectory(atPath: target.path)) ?? [] where name.lowercased().hasSuffix(".zip") {
                let inner = target.appendingPathComponent(name)
                try? GameZip.extract(archive: inner, to: target)
            }
        }.value
        guard let exe = installedExecutable else { throw InstallError.missingExecutable(name) }
        if needsOwnBuild { FileManager.default.createFile(atPath: marker.path, contents: Data(asset.name.utf8)) }
        AppLog.record("[consoles] \(name) installed from \(asset.name)")
        return exe
    }
}

/// A console game added from Files: copied under C:\iDeck\ROMs so Wine can open it.
struct ConsoleGame: Codable, Hashable, Identifiable {
    let console: GameConsole
    let fileName: String
    /// Read from the game file (ConsoleDisc), with its box art.
    var titleID: String? = nil
    var titleName: String? = nil
    /// Box art addresses, tried in order.
    var covers: [URL] = []
    var id: String { console.rawValue + ":" + fileName }
    /// The disc's name, written as people write it: " - " between a series and its
    /// subtitle becomes a space ("Guitar Hero III Legends of Rock").
    var title: String {
        var name = (titleName ?? (fileName as NSString).deletingPathExtension).replacingOccurrences(of: " - ", with: " ")
        // 3.3.1: an Xbox or Xbox 360 game shows its name only: the region, languages,
        // version and dump tags of the file's name ("(USA, Europe) (En,Fr,De)", "[!]") go.
        if console == .xbox || console == .xbox360 {
            name = name.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if name.isEmpty { name = (fileName as NSString).deletingPathExtension }
        }
        return name
    }
    var url: URL { ConsoleGames.folder(console).appendingPathComponent(fileName) }

    /// The file the emulator opens: the game file itself, or inside a game folder the
    /// PS3 game's EBOOT.BIN, else the disc's .m3u, .cue or largest image.
    var launchURL: URL { ConsoleGames.launchFile(in: url, console: console) }
    /// The game's path as Windows programs see it (C:\iDeck\ROMs\...).
    var windowsPath: String {
        let root = ConsoleGames.folder(console).standardizedFileURL.path
        let relative = String(launchURL.standardizedFileURL.path.dropFirst(root.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "C:\\iDeck\\ROMs\\\(console.folder)\\" + relative.replacingOccurrences(of: "/", with: "\\")
    }
}

@MainActor
final class ConsoleGames: ObservableObject {
    static let shared = ConsoleGames()
    @Published private(set) var games: [ConsoleGame] = []

    nonisolated static func folder(_ console: GameConsole) -> URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/ROMs/\(console.folder)", isDirectory: true)
    }

    /// Each console's own files its emulator needs and iDeck cannot provide (3.3): the
    /// Xbox's MCPX boot ROM, BIOS (flash) and hard disk image, the PS1 and PS2 BIOS, and
    /// the PS3 system software (which Sony publishes; Settings downloads it).
    enum SystemFile: String, CaseIterable {
        case bootROM = "system/mcpx_1.0.bin", flash = "system/bios.bin", hardDisk = "system/xbox_hdd.qcow2"
        case ps1BIOS = "bios/ps1-bios.bin", ps2BIOS = "bios/ps2-bios.bin", ps3Firmware = "system/PS3UPDAT.PUP"

        var console: GameConsole {
            switch self {
            case .bootROM, .flash, .hardDisk: return .xbox
            case .ps1BIOS: return .ps1
            case .ps2BIOS: return .ps2
            case .ps3Firmware: return .ps3
            }
        }
        var title: String {
            switch self {
            case .bootROM: return "MCPX"
            case .flash, .ps1BIOS, .ps2BIOS: return "BIOS"
            case .hardDisk: return "HDD"
            case .ps3Firmware: return "System software"
            }
        }
        static func of(_ console: GameConsole) -> [SystemFile] { allCases.filter { $0.console == console } }

        var url: URL { ConsoleEmulator.of(console).folder.appendingPathComponent(rawValue) }
        var windowsPath: String {
            "C:\\iDeck\\Emulators\\\(console.folder)\\" + rawValue.replacingOccurrences(of: "/", with: "\\")
        }
        /// Installed: the file is in place; the PS3 system software also once RPCS3
        /// installed it (its dev_flash holds the system modules).
        var isPresent: Bool {
            let fm = FileManager.default
            if fm.fileExists(atPath: url.path) { return true }
            return self == .ps3Firmware && Self.ps3FirmwareInstalled
        }
        static var ps3FirmwareInstalled: Bool {
            FileManager.default.fileExists(atPath: ConsoleEmulator.rpcs3.folder.appendingPathComponent("dev_flash/vsh/module").path)
        }

        /// Which file this is, from its name and size: the MCPX boot ROM is 512 bytes,
        /// an Xbox flash 256 KB or 1 MB, the hard disk a qcow2 image, a PS1 BIOS 512 KB,
        /// a PS2 BIOS 4 MB, the PS3 system software PS3UPDAT.PUP.
        static func identify(name: String, size: Int) -> SystemFile? {
            let lower = name.lowercased()
            let ext = (lower as NSString).pathExtension
            if ext == "pup" { return .ps3Firmware }
            if ext == "qcow2" || lower.contains("hdd") && size > 8 << 20 { return .hardDisk }
            if size == 512 || (lower.contains("mcpx") && size <= 4096) { return .bootROM }
            let image = ["bin", "rom", "rom0", "img", ""].contains(ext)
            guard image else { return nil }
            if size == 4 << 20 { return .ps2BIOS }
            let xboxName = ["xbox", "complex", "cromwell", "evox", "4627", "5838", "5933", "5960", "x2"].contains { lower.contains($0) }
            if size == 512 << 10 { return xboxName ? .flash : .ps1BIOS }
            if size == 256 << 10 || size == 1 << 20 || size == 2 << 20 { return .flash }
            return nil
        }
        /// The extensions and sizes searched for this file in a .7z.
        var archiveSearch: (extensions: String, min: UInt64, max: UInt64) {
            switch self {
            case .bootROM: return ("bin,rom", 512, 512)
            case .flash: return ("bin,rom,img", 256 << 10, 2 << 20)
            case .hardDisk: return ("qcow2", 1, 0)
            case .ps1BIOS: return ("bin,rom", 512 << 10, 512 << 10)
            case .ps2BIOS: return ("bin,rom,rom0", 4 << 20, 4 << 20)
            case .ps3Firmware: return ("pup", 1, 0)
            }
        }
    }

    /// Beside each game: what ConsoleDisc read from it and its box art.
    /// version 2 (3.3): several cover addresses; older sidecars are read again.
    struct Sidecar: Codable { var version: Int?; var info: ConsoleDiscInfo?; var covers: [URL]? }
    nonisolated static func sidecarURL(_ game: URL) -> URL { game.appendingPathExtension("ideck.json") }
    /// A game's own picture, kept beside it (3.3: a PS3 game's ICON0.PNG).
    nonisolated static let iconSuffix = ".ideck-icon.png"
    nonisolated static func iconURL(_ game: URL) -> URL {
        game.deletingLastPathComponent().appendingPathComponent(game.lastPathComponent + iconSuffix)
    }

    /// A game with no cover found is looked up again after a day, not on every refresh.
    nonisolated static func recent(_ file: URL) -> Bool {
        guard let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return false }
        return Date().timeIntervalSince(date) < 86_400
    }

    func refresh() {
        var found: [ConsoleGame] = []
        var unread: [ConsoleGame] = []
        for console in GameConsole.allCases {
            let folder = Self.folder(console)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names where !name.hasPrefix(".") && !name.hasSuffix(".ideck.json") && !name.hasSuffix(".folder")
                && !name.hasSuffix(Self.iconSuffix)
                && !name.lowercased().hasSuffix(".dkey") && !name.hasSuffix(".ideck-decrypting") {
                var game = ConsoleGame(console: console, fileName: name)
                if let data = try? Data(contentsOf: Self.sidecarURL(game.url)),
                   let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data), sidecar.version == 5,
                   !(sidecar.covers ?? []).isEmpty || Self.recent(Self.sidecarURL(game.url)) {
                    game.titleID = sidecar.info?.titleID
                    game.titleName = sidecar.info?.titleName
                    game.covers = sidecar.covers ?? []
                } else {
                    unread.append(game)
                }
                // The game's own picture first (a PS3 game's ICON0.PNG), as RPCS3 shows it.
                let icon = Self.iconURL(game.url)
                if FileManager.default.fileExists(atPath: icon.path) { game.covers.insert(icon, at: 0) }
                else if console == .ps3, !unread.contains(game), !Self.recent(Self.sidecarURL(game.url)) {
                    unread.append(game)     // a PS3 game added before 3.3 gets its icon once
                }
                found.append(game)
            }
        }
        games = found.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if !unread.isEmpty { Task { await describe(unread) } }
    }

    /// Reads each game's title and finds its box art, once; the result is kept beside it.
    private var describing = false

    private func describe(_ list: [ConsoleGame]) async {
        guard !describing else { return }
        describing = true
        defer { describing = false }
        for game in list {
            let url = game.url
            let info = await Task.detached(priority: .utility) { ConsoleDisc.inspect(url) ?? ConsoleDisc.inspectFolder(url) }.value
            if game.console == .ps3 {
                let icon = Self.iconURL(url)
                if let data = await Task.detached(priority: .utility, operation: { ConsoleDisc.ps3Icon(url) }).value {
                    try? data.write(to: icon, options: .atomic)
                }
            }
            let covers = await ConsoleCovers.candidates(console: game.console, info: info, fileName: game.fileName)
            if let data = try? JSONEncoder().encode(Sidecar(version: 5, info: info, covers: covers)) {
                try? data.write(to: Self.sidecarURL(url))
            }
        }
        refresh()
    }



    struct SevenZipError: LocalizedError {
        let message: String
        var errorDescription: String? { tr(message) }
    }

    enum ZipError: LocalizedError {
        case nothingInside
        var errorDescription: String? { tr("The .zip file has no file iDeck can use.") }
    }

    /// A .zip picked in Files: unpacked into a temporary folder; returns the first file
    /// that `matches` (the largest when several do), or the picked file itself.
    nonisolated static func unpacked(_ picked: URL, matching matches: (String) -> Bool = { _ in true },
                                     extensions: [String] = [], extracted: URL? = nil) throws -> (file: URL, cleanup: URL?) {
        let kind = picked.pathExtension.lowercased()
        guard kind == "zip" || kind == "7z" else { return (picked, nil) }
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        // 3.3.1: a .zip unpacked already (by unpackedGameFolder) is not unpacked twice.
        let folder = extracted ?? FileManager.default.temporaryDirectory.appendingPathComponent("ideck-archive-" + UUID().uuidString, isDirectory: true)
        if kind == "7z" {
            // A .7z: only the chosen file is unpacked (SevenZipExtract.c), straight to
            // storage, so a disc image larger than the device's memory comes out too.
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let list = extensions.joined(separator: ",")
            var name = [CChar](repeating: 0, count: 1024)
            var message = [CChar](repeating: 0, count: 512)
            guard ideck_7z_largest_name(picked.path, list, &name, name.count, &message, message.count) == 0 else {
                try? FileManager.default.removeItem(at: folder)
                throw SevenZipError(message: String(cString: message))
            }
            let base = String(cString: name)
            let output = folder.appendingPathComponent(base.isEmpty ? "game" : base)
            guard ideck_7z_extract_largest(picked.path, list, output.path, &message, message.count) == 0 else {
                try? FileManager.default.removeItem(at: folder)
                throw SevenZipError(message: String(cString: message))
            }
            return (output, folder)
        }
        if extracted == nil { try GameZip.extract(archive: picked, to: folder) }
        var best: (URL, Int)?
        if let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values?.isRegularFile == true, !url.lastPathComponent.hasPrefix("."),
                      matches(url.pathExtension.lowercased()) else { continue }
                let size = values?.fileSize ?? 0
                if best == nil || size > best!.1 { best = (url, size) }
            }
        }
        guard let file = best?.0 else {
            try? FileManager.default.removeItem(at: folder)
            throw ZipError.nothingInside
        }
        return (file, folder)
    }

    /// The console a game file is for: from its extension, or for a disc image from
    /// the disc itself (default.xbe or default.xex, SYSTEM.CNF, PS3_GAME). Nil when the
    /// file says neither (a .chd, which holds a compressed disc).
    nonisolated static func detect(_ file: URL) -> GameConsole? {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), isFolder.boolValue {
            return ConsoleDisc.inspectFolder(file)?.console
        }
        switch file.pathExtension.lowercased() {
        case "xiso", "xbe": return .xbox
        case "xex", "zar": return .xbox360
        case "cue", "pbp", "ecm", "m3u": return .ps1
        case "cso", "gz": return .ps2
        case "sfo": return .ps3
        default:
            let access = file.startAccessingSecurityScopedResource()
            defer { if access { file.stopAccessingSecurityScopedResource() } }
            return ConsoleDisc.inspect(file)?.console
        }
    }

    /// The file an emulator opens for a game: the file itself, or inside a game folder
    /// the PS3 game's EBOOT.BIN, else an .m3u, a .cue, or the largest disc image.
    nonisolated static func launchFile(in url: URL, console: GameConsole) -> URL {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return url }
        var eboot: URL?, playlist: URL?, cue: URL?, largest: (URL, Int)?
        for case let file as URL in walker {
            if walker.level > 5 { walker.skipDescendants(); continue }
            let name = file.lastPathComponent.lowercased()
            let ext = file.pathExtension.lowercased()
            if name == "eboot.bin", file.deletingLastPathComponent().lastPathComponent.uppercased() == "USRDIR" {
                // PS3_GAME/USRDIR/EBOOT.BIN before any other EBOOT.BIN (updates, DLC).
                if eboot == nil || file.path.uppercased().contains("PS3_GAME/") { eboot = file }
            }
            if ext == "m3u", playlist == nil { playlist = file }
            if ext == "cue", cue == nil { cue = file }
            if console.extensions.contains(ext), ext != "cue", ext != "m3u" {
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if largest == nil || size > largest!.1 { largest = (file, size) }
            }
        }
        if console == .ps3 { return eboot ?? largest?.0 ?? url }
        return playlist ?? cue ?? largest?.0 ?? url
    }

    /// What is being imported, for the Installed page: the game's name, without its
    /// .zip or .7z (3.3.1).
    @Published var importing: String?
    /// 3.3.1: how far the unpacking is, 0...1, while it is known.
    @Published var importProgress: Double?

    /// 3.3.1: the import running now, kept across a restart of iDeck so the game stays on
    /// the Installed page and its import starts again.
    struct PendingImport: Codable { var bookmark: Data; var console: String?; var name: String }
    static let pendingKey = "consoles.pendingImport.v1"
    private var resumeChecked = false

    static func displayName(_ url: URL) -> String {
        let kind = url.pathExtension.lowercased()
        return kind == "zip" || kind == "7z" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
    }

    private func savePending(_ picked: URL, console: GameConsole?) {
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? picked.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil),
              let data = try? JSONEncoder().encode(PendingImport(bookmark: bookmark, console: console?.rawValue,
                                                                 name: Self.displayName(picked))) else { return }
        UserDefaults.standard.set(data, forKey: Self.pendingKey)
    }

    /// Starts again an import that iDeck was closed during, once per run.
    func resumePendingImport() {
        guard !resumeChecked, importing == nil else { return }
        resumeChecked = true
        guard let data = UserDefaults.standard.data(forKey: Self.pendingKey),
              let pending = try? JSONDecoder().decode(PendingImport.self, from: data) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: pending.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            UserDefaults.standard.removeObject(forKey: Self.pendingKey)
            AppLog.record("[consoles] the import of \(pending.name) could not start again: its file is gone")
            return
        }
        AppLog.record("[consoles] the import of \(pending.name) starts again after iDeck was closed")
        Task { @MainActor in
            do { _ = try await self.importPicked(url, console: pending.console.flatMap(GameConsole.init(rawValue:))) }
            catch { AppLog.record("[consoles] the import of \(pending.name) failed again: \(error.localizedDescription)") }
        }
    }
    /// 3.3.1: what system files are being installed, apart from games: a game being
    /// imported no longer turns off the Install BIOS button.
    @Published var installingSystem: String?

    /// Off the main thread (3.3): unpacking a multi-GB .7z on it froze the app, and
    /// iOS killed it (SIGKILL in LzmaDec under addPickedFile).
    /// Returns nil when the game is in place, or the file to ask a console for.
    func importPicked(_ picked: URL, console known: GameConsole? = nil) async throws -> URL? {
        importing = Self.displayName(picked)
        importProgress = nil
        savePending(picked, console: known)
        ideck_unpack_progress_reset(0)
        // The percentage, read from the unpacker four times a second.
        let watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                var done: UInt64 = 0, total: UInt64 = 0
                ideck_unpack_progress(&done, &total)
                if total > 0 { self?.importProgress = min(1, Double(done) / Double(total)) }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        defer {
            watcher.cancel()
            importing = nil
            importProgress = nil
            // Done or failed, the import is no longer one to start again.
            UserDefaults.standard.removeObject(forKey: Self.pendingKey)
        }
        let needsConsole = try await Task.detached(priority: .userInitiated) {
            try Self.place(picked, console: known)
        }.value
        refresh()
        return needsConsole
    }

    /// Unpacks a .zip or .7z, reads the console from the game file when it is not
    /// given, and moves (an unpacked file) or copies (a picked one) it into
    /// C:\iDeck\ROMs\<console>. Returns the picked file when the console stays unknown.
    /// 3.3: a game of several files stays a folder: a picked folder (a PS3 game), or
    /// an archive holding a .cue or .m3u with its tracks, or a PARAM.SFO.
    nonisolated static func place(_ picked: URL, console known: GameConsole?) throws -> URL? {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        if fm.fileExists(atPath: picked.path, isDirectory: &isFolder), isFolder.boolValue {
            guard let console = known ?? detect(picked) else { return picked }
            try store(picked, name: picked.lastPathComponent, console: console, move: false)
            return nil
        }
        // 3.3.1: a PS3 disc key (.dkey) goes beside the PS3 games, where PS3Decrypt finds it.
        if picked.pathExtension.lowercased() == "dkey" {
            try store(picked, name: picked.lastPathComponent, console: .ps3, move: false)
            return nil
        }
        // 3.3.1: a .zip of one disc image is unpacked once: its folder is used below
        // instead of unpacking the archive a second time.
        var leftover: URL?
        let found = try unpackedGameFolder(picked)
        if let found, !found.several { leftover = found.folder }
        if let found, found.several {
            let folder = found.folder
            defer { try? fm.removeItem(at: folder) }
            // One folder at the top of the archive is the game's own folder.
            let top = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") }
            var root = folder
            if top.count == 1, (try? top[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
               top[0].lastPathComponent.uppercased() != "PS3_GAME" {
                root = top[0]
            }
            guard let console = known ?? detect(root) else { return picked }
            let name = root == folder ? picked.deletingPathExtension().lastPathComponent : root.lastPathComponent
            try store(root, name: name, console: console, move: true)
            return nil
        }
        let extensions = known?.extensions ?? Array(Set(GameConsole.allCases.flatMap(\.extensions)))
        let cleanupLeftover = leftover
        defer { if let cleanupLeftover { try? fm.removeItem(at: cleanupLeftover) } }
        let (file, cleanup) = try unpacked(picked, matching: { extensions.contains($0) }, extensions: extensions, extracted: leftover)
        defer { if let cleanup { try? fm.removeItem(at: cleanup) } }
        guard let console = known ?? detect(file) else { return picked }
        try store(file, name: file.lastPathComponent, console: console, move: cleanup != nil)
        return nil
    }

    // 3.3.1: a picked .zip or .7z is never deleted after it is unpacked (3.3 deleted it to
    // save space); the file stays where the player keeps it.

    /// Puts a game file or folder under C:\iDeck\ROMs\<console>. An unpacked one is
    /// moved, not copied: a disc image is not held twice.
    nonisolated private static func store(_ source: URL, name: String, console: GameConsole, move: Bool) throws {
        let fm = FileManager.default
        let folder = Self.folder(console)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // 3.3.1: PS3DEC's output (Game.iso.dec, Game.dec) is a plain ISO; RPCS3 opens .iso.
        var name = name
        if (name as NSString).pathExtension.lowercased() == "dec" {
            let base = (name as NSString).deletingPathExtension
            name = (base as NSString).pathExtension.lowercased() == "iso" ? base : base + ".iso"
        }
        let target = folder.appendingPathComponent(name)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        if move { try fm.moveItem(at: source, to: target) } else { try fm.copyItem(at: source, to: target) }
        try? fm.removeItem(at: Self.sidecarURL(target))
    }

    /// A .zip or .7z holding a game of several files (a .cue or .m3u, or a PS3 game's
    /// PARAM.SFO), unpacked whole into a temporary folder; nil for any other file.
    nonisolated private static func unpackedGameFolder(_ picked: URL) throws -> (folder: URL, several: Bool)? {
        let kind = picked.pathExtension.lowercased()
        guard kind == "zip" || kind == "7z" else { return nil }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("ideck-game-" + UUID().uuidString, isDirectory: true)
        if kind == "7z" {
            var name = [CChar](repeating: 0, count: 1024)
            var message = [CChar](repeating: 0, count: 512)
            // No .cue, .m3u or .sfo inside: a single-image archive, unpacked as before.
            guard ideck_7z_largest_name(picked.path, "cue,m3u,sfo,dkey", &name, name.count, &message, message.count) == 0 else { return nil }
            guard ideck_7z_extract_all(picked.path, folder.path, &message, message.count) == 0 else {
                try? fm.removeItem(at: folder)
                throw SevenZipError(message: String(cString: message))
            }
            return (folder, true)
        }
        try GameZip.extract(archive: picked, to: folder)
        var several = false
        if let walker = fm.enumerator(at: folder, includingPropertiesForKeys: nil) {
            for case let url as URL in walker where ["cue", "m3u", "sfo", "dkey"].contains(url.pathExtension.lowercased()) {
                several = true
                break
            }
        }
        // 3.3.1: kept either way; one image alone is picked from it by unpacked().
        return (folder, several)
    }

    /// The same for a BIOS file, off the main thread.
    /// 3.3: Settings › Consoles › BIOS › Install BIOS. Each picked file, and every file
    /// inside a picked .zip or .7z, is recognised (boot ROM, BIOS, hard disk) and put in
    /// its place. Returns the files installed; throws when none was recognised.
    @discardableResult
    func installSystemFiles(from chosen: [URL]) async throws -> [SystemFile] {
        guard let first = chosen.first else { return [] }
        installingSystem = chosen.count == 1 ? first.lastPathComponent : tr("BIOS files")
        defer { installingSystem = nil }
        let (installed, _) = try await Task.detached(priority: .userInitiated) { () throws -> ([SystemFile], [URL]) in
            let fm = FileManager.default
            var done: [SystemFile] = []
            var used: [URL] = []
            var placed = 0
            func place(_ source: URL, as file: SystemFile, move: Bool) throws {
                try fm.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: file.url.path) { try fm.removeItem(at: file.url) }
                if move { try fm.moveItem(at: source, to: file.url) } else { try fm.copyItem(at: source, to: file.url) }
                if !done.contains(file) { done.append(file) }
                placed += 1
            }
            for url in chosen {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let before = placed
                defer { if placed > before { used.append(url) } }
                let kind = url.pathExtension.lowercased()
                let folder = fm.temporaryDirectory.appendingPathComponent("ideck-bios-" + UUID().uuidString, isDirectory: true)
                defer { try? fm.removeItem(at: folder) }
                if kind == "7z" {
                    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    for file in SystemFile.allCases {
                        let search = file.archiveSearch
                        // A flat name: rawValue has a folder ("bios/ps1-bios.bin") that the
                        // temporary folder does not have, and the file could not be written.
                        let output = folder.appendingPathComponent(file.rawValue.replacingOccurrences(of: "/", with: "-"))
                        var message = [CChar](repeating: 0, count: 512)
                        var name = [CChar](repeating: 0, count: 1024)
                        // The file the search finds must be this one by its own name and
                        // size (a PS1 BIOS is not an Xbox flash).
                        guard ideck_7z_largest_name_sized(url.path, search.extensions, search.min, search.max,
                                                          &name, name.count, &message, message.count) == 0 else { continue }
                        if ideck_7z_extract_sized(url.path, search.extensions, search.min, search.max,
                                                  output.path, &message, message.count) == 0,
                           SystemFile.identify(name: String(cString: name),
                                               size: (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) == file {
                            try place(output, as: file, move: true)
                        }
                    }
                } else if kind == "zip" {
                    try GameZip.extract(archive: url, to: folder)
                    var best: [SystemFile: (URL, Int)] = [:]
                    if let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
                        for case let item as URL in walker.allObjects {
                            let values = try? item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                            guard values?.isRegularFile == true, !item.lastPathComponent.hasPrefix("."),
                                  let size = values?.fileSize,
                                  let file = SystemFile.identify(name: item.lastPathComponent, size: size) else { continue }
                            if best[file] == nil || size > best[file]!.1 { best[file] = (item, size) }
                        }
                    }
                    for (file, found) in best { try place(found.0, as: file, move: true) }
                } else {
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    if let file = SystemFile.identify(name: url.lastPathComponent, size: size) {
                        try place(url, as: file, move: false)
                    }
                }
            }
            return (done, used)
        }.value
        objectWillChange.send()
        guard !installed.isEmpty else { throw BIOSError.notRecognised }
        return installed
    }

    struct BIOSError: LocalizedError {
        static let notRecognised = BIOSError()
        var errorDescription: String? {
            tr("No console system file was recognised. Pick the Xbox boot ROM (512 bytes), BIOS (256 KB or 1 MB) and hard disk image (.qcow2), a PS1 BIOS (512 KB), a PS2 BIOS (4 MB) or the PS3 system software (PS3UPDAT.PUP), or a .zip or .7z with them.")
        }
    }

    /// 3.3.1: the game leaves the list at once and its files are deleted off the main
    /// thread. Deleting a big game folder on it (a PS1 .cue with its tracks) blocked the
    /// app while the details page closed, and iOS stopped it.
    func remove(_ game: ConsoleGame) {
        games.removeAll { $0.id == game.id }
        let urls = [game.url, Self.sidecarURL(game.url), Self.iconURL(game.url)]
        Task {
            await Task.detached(priority: .userInitiated) {
                for url in urls { try? FileManager.default.removeItem(at: url) }
            }.value
            refresh()
        }
    }

    /// The system files a console's games cannot start without.
    func missingFiles(_ console: GameConsole) -> [SystemFile] {
        SystemFile.of(console).filter { !$0.isPresent }
    }

    /// xemu reads xemu.toml beside its program (portable mode): the system files.
    /// 3.4: and its Vulkan renderer. The OpenGL one needs geometry shaders, which zink on
    /// MoltenVK (Metal) does not have: xemu stopped on its first shader.
    func writeXemuConfig(beside exe: URL) {
        let toml = """
        [general]
        show_welcome = false

        [display]
        renderer = 'VULKAN'

        [sys.files]
        bootrom_path = '\(SystemFile.bootROM.windowsPath)'
        flashrom_path = '\(SystemFile.flash.windowsPath)'
        hdd_path = '\(SystemFile.hardDisk.windowsPath)'

        """
        try? toml.write(to: exe.deletingLastPathComponent().appendingPathComponent("xemu.toml"),
                        atomically: true, encoding: .utf8)
    }
}

/// 3.4: the downloads a console game's first start makes (its emulator, ICU, the PS3
/// system software). That start also opens StikDebug for JIT, iOS puts iDeck in the
/// background meanwhile and drops its connections, and the first PS1 game always
/// stopped on "The network connection was lost". A dropped or timed-out connection is
/// tried again, four times in all, once iDeck is back in front.
enum ConsoleDownload {
    static let transient: Set<URLError.Code> = [.networkConnectionLost, .timedOut, .notConnectedToInternet,
                                               .cannotConnectToHost, .dnsLookupFailed, .cancelled,
                                               .backgroundSessionWasDisconnected]

    static func data(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await retrying { try await URLSession.shared.data(for: request) }
    }

    static func file(_ url: URL) async throws -> (URL, URLResponse) {
        try await retrying { try await URLSession.shared.download(from: url) }
    }

    private static func retrying<T>(_ body: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            attempt += 1
            do { return try await body() } catch let error as URLError where transient.contains(error.code) && attempt < 4 {
                AppLog.record("[consoles] download attempt \(attempt) failed (\(error.code.rawValue)); trying again")
                try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
                // Wait until iDeck is in front again (StikDebug hands it back in a few seconds).
                for _ in 0..<60 {
                    let active = await MainActor.run { UIApplication.shared.applicationState == .active }
                    if active { break }
                    try await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
    }
}
