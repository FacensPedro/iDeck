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

    /// The emulator's executable when it is installed (searched two levels deep:
    /// some release archives keep it in a subfolder).
    var installedExecutable: URL? {
        let fm = FileManager.default
        let direct = folder.appendingPathComponent(executable)
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in walker {
            if walker.level > 2 { walker.skipDescendants(); continue }
            if url.lastPathComponent.caseInsensitiveCompare(executable) == .orderedSame { return url }
        }
        return nil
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
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder
        try await Task.detached(priority: .utility) { try ZipExtractor.extract(archive: temporary, to: target) }.value
        guard let exe = installedExecutable else { throw InstallError.missingExecutable(name) }
        AppLog.record("[consoles] \(name) installed from \(asset.name)")
        return exe
    }
}

/// A console game added from Files: copied under C:\iDeck\ROMs so Wine can open it.
struct ConsoleGame: Codable, Hashable, Identifiable {
    let console: GameConsole
    let fileName: String
    var id: String { console.rawValue + ":" + fileName }
    var title: String { (fileName as NSString).deletingPathExtension }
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
            case .bootROM: return "MCPX boot ROM"
            case .flash: return "BIOS"
            case .hardDisk: return "Hard disk image"
            }
        }
        var url: URL { ConsoleEmulator.xemu.folder.appendingPathComponent("system/" + rawValue) }
        var windowsPath: String { "C:\\iDeck\\Emulators\\Xbox\\system\\" + rawValue }
    }

    func refresh() {
        var found: [ConsoleGame] = []
        for console in GameConsole.allCases {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder(console).path)) ?? []
            found += names.filter { !$0.hasPrefix(".") }.map { ConsoleGame(console: console, fileName: $0) }
        }
        games = found.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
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

    /// The console a .zip's game is for, from the file inside (nil when an .iso
    /// leaves it open).
    nonisolated static func consoleInside(_ picked: URL) throws -> (file: URL, cleanup: URL?, console: GameConsole?) {
        let all = Set(GameConsole.allCases.flatMap(\.extensions))
        let (file, cleanup) = try unpacked(picked, matching: { all.contains($0) }, extensions: Array(all))
        let ext = file.pathExtension.lowercased()
        let console: GameConsole? = ext == "xiso" ? .xbox : (ext == "xex" || ext == "zar") ? .xbox360 : nil
        return (file, cleanup, console)
    }

    /// Copies a game picked in Files (or unpacked from a .zip) into C:\iDeck\ROMs\<console>.
    func importGame(from chosen: URL, console: GameConsole) throws {
        let (picked, cleanup) = try Self.unpacked(chosen, matching: { console.extensions.contains($0) },
                                                  extensions: console.extensions)
        defer { if let cleanup { try? FileManager.default.removeItem(at: cleanup) } }
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let folder = Self.folder(console)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(picked.lastPathComponent)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.copyItem(at: picked, to: target)
        refresh()
    }

    func importXboxFile(from chosen: URL, as file: XboxFile) throws {
        // A .zip or .7z: its largest file (a BIOS dump, a boot ROM, a disk image).
        let (picked, cleanup) = try Self.unpacked(chosen)
        defer { if let cleanup { try? FileManager.default.removeItem(at: cleanup) } }
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try fm.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: file.url.path) { try fm.removeItem(at: file.url) }
        try fm.copyItem(at: picked, to: file.url)
    }

    func remove(_ game: ConsoleGame) {
        try? FileManager.default.removeItem(at: game.url)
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
