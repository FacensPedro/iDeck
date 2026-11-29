// ConsoleEmulators.swift
// Xbox and Xbox 360 games: their Windows emulators (xemu, Xenia Canary) run under
// Wine like any Windows program, with the game's disc image as argument.

import Foundation

enum GameConsole: String, CaseIterable, Codable, Identifiable {
    case xbox, xbox360

    var id: String { rawValue }
    var title: String { self == .xbox ? "Xbox" : "Xbox 360" }
    /// Folder under C:\iDeck\ROMs.
    var folder: String { self == .xbox ? "Xbox" : "Xbox360" }

    /// Disc and game files each emulator opens.
    var extensions: [String] {
        switch self {
        case .xbox: return ["iso", "xiso"]
        case .xbox360: return ["iso", "xex", "zar"]
        }
    }
}

/// One emulator, fetched from its project's latest GitHub release on first use.
struct ConsoleEmulator {
    let console: GameConsole
    let name: String
    let repository: String          // owner/name
    let assetMatches: (String) -> Bool
    let executable: String

    static let xemu = ConsoleEmulator(
        console: .xbox, name: "xemu", repository: "xemu-project/xemu",
        assetMatches: { $0.lowercased().contains("win-x86_64-release") && $0.lowercased().hasSuffix(".zip") },
        executable: "xemu.exe")

    static let xenia = ConsoleEmulator(
        console: .xbox360, name: "Xenia Canary", repository: "xenia-canary/xenia-canary-releases",
        assetMatches: { $0.lowercased().contains("windows") && $0.lowercased().hasSuffix(".zip") },
        executable: "xenia_canary.exe")

    static func of(_ console: GameConsole) -> ConsoleEmulator { console == .xbox ? xemu : xenia }

    static var root: URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/Emulators", isDirectory: true)
    }

    var folder: URL { Self.root.appendingPathComponent(console.folder, isDirectory: true) }

    /// The emulator's program when it is installed: the expected name, else any .exe
    /// whose name contains the emulator's ("xenia", "xemu"), a few folders deep. The
    /// Xenia Canary download named its program differently from xenia_canary.exe, and
    /// iDeck said it was missing.
    var installedExecutable: URL? {
        let fm = FileManager.default
        let direct = folder.appendingPathComponent(executable)
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        let stem = console == .xbox ? "xemu" : "xenia"
        var candidates: [URL] = []
        for case let url as URL in walker {
            if walker.level > 4 { walker.skipDescendants(); continue }
            let name = url.lastPathComponent.lowercased()
            if name == executable.lowercased() { return url }
            if name.hasSuffix(".exe"), name.contains(stem) { candidates.append(url) }
        }
        // xenia_canary.exe before helpers such as an updater.
        return candidates.sorted { a, b in
            let pa = a.lastPathComponent.lowercased(), pb = b.lastPathComponent.lowercased()
            let sa = (pa.contains("canary") ? 0 : 1, pa.contains("update") ? 1 : 0, pa.count)
            let sb = (pb.contains("canary") ? 0 : 1, pb.contains("update") ? 1 : 0, pb.count)
            return sa < sb
        }.first
    }

    enum InstallError: LocalizedError {
        case noAsset(String)
        case missingExecutable(String)
        var errorDescription: String? {
            switch self {
            case .noAsset(let name): return tr("%@ has no Windows download in its latest release.", name)
            case .missingExecutable(let name): return tr("%@ was downloaded, but its program is missing.", name)
            }
        }
    }

    /// Downloads and unpacks the latest Windows release into C:\iDeck\Emulators.
    func install() async throws -> URL {
        if let existing = installedExecutable { return existing }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let assets: [Asset]
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard let asset = release.assets.first(where: { assetMatches($0.name) }) else { throw InstallError.noAsset(name) }
        let (temporary, _) = try await URLSession.shared.download(from: asset.browser_download_url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let fm = FileManager.default
        // A new download replaces the emulator's files, never the console's own
        // system files the user added (system/, see ConsoleGames.XboxFile).
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where name != "system" {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
        let target = folder
        try await Task.detached(priority: .utility) {
            try ZipExtractor.extract(archive: temporary, to: target)
            // An archive inside the download (a .zip in the .zip): unpacked in place.
            let fm = FileManager.default
            for name in (try? fm.contentsOfDirectory(atPath: target.path)) ?? [] where name.lowercased().hasSuffix(".zip") {
                let inner = target.appendingPathComponent(name)
                try? ZipExtractor.extract(archive: inner, to: target)
            }
        }.value
        guard let exe = installedExecutable else { throw InstallError.missingExecutable(name) }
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
        (titleName ?? (fileName as NSString).deletingPathExtension).replacingOccurrences(of: " - ", with: " ")
    }
    var url: URL { ConsoleGames.folder(console).appendingPathComponent(fileName) }
    /// The game's path as Windows programs see it (C:\iDeck\ROMs\...).
    var windowsPath: String { "C:\\iDeck\\ROMs\\\(console.folder)\\\(fileName)" }
}

@MainActor
final class ConsoleGames: ObservableObject {
    static let shared = ConsoleGames()
    @Published private(set) var games: [ConsoleGame] = []

    nonisolated static func folder(_ console: GameConsole) -> URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/ROMs/\(console.folder)", isDirectory: true)
    }

    /// Xbox's own files xemu needs, which iDeck cannot provide: the MCPX boot ROM, the
    /// console's BIOS (flash) and a hard disk image. Kept under C:\iDeck\Emulators\Xbox.
    enum XboxFile: String, CaseIterable {
        case bootROM = "mcpx_1.0.bin", flash = "bios.bin", hardDisk = "xbox_hdd.qcow2"
        var title: String {
            switch self {
            case .bootROM: return "Boot ROM"
            case .flash: return "BIOS"
            case .hardDisk: return "Hard disk image"
            }
        }
        var url: URL { ConsoleEmulator.xemu.folder.appendingPathComponent("system/" + rawValue) }
        /// Which file this is, from its name and size: the MCPX boot ROM is 512 bytes,
        /// the flash 256 KB to 1 MB (some dumps 2 MB), the hard disk a qcow2 image.
        static func identify(name: String, size: Int) -> XboxFile? {
            let lower = name.lowercased()
            let ext = (lower as NSString).pathExtension
            if ext == "qcow2" || lower.contains("hdd") && size > 8 << 20 { return .hardDisk }
            if size == 512 || (lower.contains("mcpx") && size <= 4096) { return .bootROM }
            if ["bin", "rom", "img"].contains(ext), size >= 256 << 10, size <= 2 << 20 { return .flash }
            return nil
        }
        /// The extensions and sizes searched for this file in a .7z.
        var archiveSearch: (extensions: String, min: UInt64, max: UInt64) {
            switch self {
            case .bootROM: return ("bin,rom", 512, 512)
            case .flash: return ("bin,rom,img", 256 << 10, 2 << 20)
            case .hardDisk: return ("qcow2", 1, 0)
            }
        }
        var windowsPath: String { "C:\\iDeck\\Emulators\\Xbox\\system\\" + rawValue }
    }

    /// Beside each game: what ConsoleDisc read from it and its box art.
    /// version 2 (3.3.1): several cover addresses; older sidecars are read again.
    struct Sidecar: Codable { var version: Int?; var info: ConsoleDiscInfo?; var covers: [URL]? }
    nonisolated static func sidecarURL(_ game: URL) -> URL { game.appendingPathExtension("ideck.json") }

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
            for name in names where !name.hasPrefix(".") && !name.hasSuffix(".ideck.json") && !name.hasSuffix(".folder") {
                var game = ConsoleGame(console: console, fileName: name)
                if let data = try? Data(contentsOf: Self.sidecarURL(game.url)),
                   let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data), sidecar.version == 2,
                   !(sidecar.covers ?? []).isEmpty || Self.recent(Self.sidecarURL(game.url)) {
                    game.titleID = sidecar.info?.titleID
                    game.titleName = sidecar.info?.titleName
                    game.covers = sidecar.covers ?? []
                } else {
                    unread.append(game)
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
            let info = await Task.detached(priority: .utility) { ConsoleDisc.inspect(url) }.value
            let covers = await ConsoleCovers.candidates(console: game.console, info: info, fileName: game.fileName)
            if let data = try? JSONEncoder().encode(Sidecar(version: 2, info: info, covers: covers)) {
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
                                     extensions: [String] = []) throws -> (file: URL, cleanup: URL?) {
        let kind = picked.pathExtension.lowercased()
        guard kind == "zip" || kind == "7z" else { return (picked, nil) }
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ideck-archive-" + UUID().uuidString, isDirectory: true)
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
        try ZipExtractor.extract(archive: picked, to: folder)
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
    /// the disc itself (default.xbe or default.xex). Nil when the file says neither.
    nonisolated static func detect(_ file: URL) -> GameConsole? {
        switch file.pathExtension.lowercased() {
        case "xiso", "xbe": return .xbox
        case "xex", "zar": return .xbox360
        default:
            let access = file.startAccessingSecurityScopedResource()
            defer { if access { file.stopAccessingSecurityScopedResource() } }
            return ConsoleDisc.inspect(file)?.console
        }
    }

    /// What is being imported, for the Installed page ("Importing Halo.7z...").
    @Published private(set) var importing: String?

    /// Off the main thread (3.3.1): unpacking a multi-GB .7z on it froze the app, and
    /// iOS killed it (SIGKILL in LzmaDec under addPickedFile).
    /// Returns nil when the game is in place, or the file to ask a console for.
    func importPicked(_ picked: URL, console known: GameConsole? = nil) async throws -> URL? {
        importing = picked.lastPathComponent
        defer { importing = nil }
        let needsConsole = try await Task.detached(priority: .userInitiated) {
            try Self.place(picked, console: known)
        }.value
        refresh()
        return needsConsole
    }

    /// Unpacks a .zip or .7z, reads the console from the game file when it is not
    /// given, and moves (an unpacked file) or copies (a picked one) it into
    /// C:\iDeck\ROMs\<console>. Returns the picked file when the console stays unknown.
    nonisolated static func place(_ picked: URL, console known: GameConsole?) throws -> URL? {
        let extensions = known?.extensions ?? Array(Set(GameConsole.allCases.flatMap(\.extensions)))
        let (file, cleanup) = try unpacked(picked, matching: { extensions.contains($0) }, extensions: extensions)
        defer { if let cleanup { try? FileManager.default.removeItem(at: cleanup) } }
        guard let console = known ?? detect(file) else { return picked }
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let folder = Self.folder(console)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(file.lastPathComponent)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        // An unpacked file is moved, not copied: a disc image is not held twice.
        if cleanup != nil { try fm.moveItem(at: file, to: target) } else { try fm.copyItem(at: file, to: target) }
        try? fm.removeItem(at: Self.sidecarURL(target))
        return nil
    }

    /// The same for a BIOS file, off the main thread.
    /// 3.3.1: Settings › Consoles › BIOS › Install BIOS. Each picked file, and every file
    /// inside a picked .zip or .7z, is recognised (boot ROM, BIOS, hard disk) and put in
    /// its place. Returns the files installed; throws when none was recognised.
    @discardableResult
    func installXboxFiles(from chosen: [URL]) async throws -> [XboxFile] {
        guard let first = chosen.first else { return [] }
        importing = chosen.count == 1 ? first.lastPathComponent : tr("BIOS files")
        defer { importing = nil }
        let installed = try await Task.detached(priority: .userInitiated) { () throws -> [XboxFile] in
            let fm = FileManager.default
            var done: [XboxFile] = []
            func place(_ source: URL, as file: XboxFile, move: Bool) throws {
                try fm.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: file.url.path) { try fm.removeItem(at: file.url) }
                if move { try fm.moveItem(at: source, to: file.url) } else { try fm.copyItem(at: source, to: file.url) }
                if !done.contains(file) { done.append(file) }
            }
            for url in chosen {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let kind = url.pathExtension.lowercased()
                let folder = fm.temporaryDirectory.appendingPathComponent("ideck-bios-" + UUID().uuidString, isDirectory: true)
                defer { try? fm.removeItem(at: folder) }
                if kind == "7z" {
                    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    for file in XboxFile.allCases {
                        let search = file.archiveSearch
                        let output = folder.appendingPathComponent(file.rawValue)
                        var message = [CChar](repeating: 0, count: 512)
                        if ideck_7z_extract_sized(url.path, search.extensions, search.min, search.max,
                                                  output.path, &message, message.count) == 0 {
                            try place(output, as: file, move: true)
                        }
                    }
                } else if kind == "zip" {
                    try ZipExtractor.extract(archive: url, to: folder)
                    var best: [XboxFile: (URL, Int)] = [:]
                    if let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
                        for case let item as URL in walker {
                            let values = try? item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                            guard values?.isRegularFile == true, !item.lastPathComponent.hasPrefix("."),
                                  let size = values?.fileSize,
                                  let file = XboxFile.identify(name: item.lastPathComponent, size: size) else { continue }
                            if best[file] == nil || size > best[file]!.1 { best[file] = (item, size) }
                        }
                    }
                    for (file, found) in best { try place(found.0, as: file, move: true) }
                } else {
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    if let file = XboxFile.identify(name: url.lastPathComponent, size: size) {
                        try place(url, as: file, move: false)
                    }
                }
            }
            return done
        }.value
        objectWillChange.send()
        guard !installed.isEmpty else { throw BIOSError.notRecognised }
        return installed
    }

    struct BIOSError: LocalizedError {
        static let notRecognised = BIOSError()
        var errorDescription: String? {
            tr("No Xbox system file was recognised. Pick the boot ROM (512 bytes), the BIOS (256 KB or 1 MB) and the hard disk image (.qcow2), or a .zip or .7z with them.")
        }
    }

    func remove(_ game: ConsoleGame) {
        try? FileManager.default.removeItem(at: game.url)
        try? FileManager.default.removeItem(at: Self.sidecarURL(game.url))
        refresh()
    }

    var missingXboxFiles: [XboxFile] {
        XboxFile.allCases.filter { !FileManager.default.fileExists(atPath: $0.url.path) }
    }

    /// xemu reads xemu.toml beside its program (portable mode): the system files.
    func writeXemuConfig(beside exe: URL) {
        let toml = """
        [general]
        show_welcome = false

        [sys.files]
        bootrom_path = '\(XboxFile.bootROM.windowsPath)'
        flashrom_path = '\(XboxFile.flash.windowsPath)'
        hdd_path = '\(XboxFile.hardDisk.windowsPath)'

        """
        try? toml.write(to: exe.deletingLastPathComponent().appendingPathComponent("xemu.toml"),
                        atomically: true, encoding: .utf8)
    }
}
