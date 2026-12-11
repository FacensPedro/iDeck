// ConsoleEmulators.swift
// Xbox 360 games, run by the XeniaCore built into iDeck (not under Wine).

import Foundation
import UIKit

enum GameConsole: String, CaseIterable, Codable, Identifiable {
    case xbox360

    var id: String { rawValue }
    var title: String { "Xbox 360" }
    /// Folder under C:\iDeck\ROMs and C:\iDeck\Emulators.
    var folder: String { "Xbox360" }

    /// Disc and game files the emulator opens.
    var extensions: [String] { ["iso", "xex", "zar"] }
}

/// A console's native core, built into iDeck, and the folder of its files.
struct ConsoleEmulator {
    let console: GameConsole
    let name: String

    // Xbox 360: XeniaCore. It does not run under Wine.
    static let xenia = ConsoleEmulator(console: .xbox360, name: "Xenia")

    static func of(_ console: GameConsole) -> ConsoleEmulator { xenia }

    static var root: URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/Emulators", isDirectory: true)
    }

    var folder: URL { Self.root.appendingPathComponent(console.folder, isDirectory: true) }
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
        // 3.3.1: a game shows its name only: the region, languages, version and dump
        // tags of the file's name ("(USA, Europe) (En,Fr,De)", "[!]") go.
        name = name.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = (fileName as NSString).deletingPathExtension }
        return name
    }
    var url: URL { ConsoleGames.folder(console).appendingPathComponent(fileName) }

    /// The file the emulator opens: the game file itself, or a game folder's largest image.
    var launchURL: URL { ConsoleGames.launchFile(in: url, console: console) }
}

@MainActor
final class ConsoleGames: ObservableObject {
    static let shared = ConsoleGames()
    @Published private(set) var games: [ConsoleGame] = []

    nonisolated static func folder(_ console: GameConsole) -> URL {
        SystemCoordinator.StoreClient.drive.appendingPathComponent("iDeck/ROMs/\(console.folder)", isDirectory: true)
    }

    /// Beside each game: what ConsoleDisc read from it and its box art.
    /// version 2 (3.3): several cover addresses; older sidecars are read again.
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
            for name in names where !name.hasPrefix(".") && !name.hasSuffix(".ideck.json") && !name.hasSuffix(".folder")
                && !name.lowercased().hasSuffix(".dkey") {
                var game = ConsoleGame(console: console, fileName: name)
                if let data = try? Data(contentsOf: Self.sidecarURL(game.url)),
                   let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data), sidecar.version == 6,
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
        for game in list {
            let url = game.url
            let info = await Task.detached(priority: .utility) { ConsoleDisc.inspect(url) }.value
            let covers = await ConsoleCovers.candidates(console: game.console, info: info, fileName: game.fileName)
            if let data = try? JSONEncoder().encode(Sidecar(version: 6, info: info, covers: covers)) {
                try? data.write(to: Self.sidecarURL(url))
            }
        }
        // 3.4: free before the refresh: a game imported while this ran (a big archive takes
        // minutes) was still unread when refresh() asked, and describe() refused it, so it
        // stayed without a cover until another refresh.
        describing = false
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
        guard kind == "zip" || kind == "7z" || kind == "rar" else { return (picked, nil) }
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
        try GameZip.extract(archive: picked, to: folder)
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
        case "xex", "zar": return .xbox360
        default:
            let access = file.startAccessingSecurityScopedResource()
            defer { if access { file.stopAccessingSecurityScopedResource() } }
            return ConsoleDisc.inspect(file)?.console
        }
    }

    /// The file an emulator opens for a game: the file itself, or a game folder's
    /// largest image.
    nonisolated static func launchFile(in url: URL, console: GameConsole) -> URL {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return url }
        var largest: (URL, Int)?
        for case let file as URL in walker {
            if walker.level > 5 { walker.skipDescendants(); continue }
            if console.extensions.contains(file.pathExtension.lowercased()) {
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if largest == nil || size > largest!.1 { largest = (file, size) }
            }
        }
        return largest?.0 ?? url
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
        return kind == "zip" || kind == "7z" || kind == "rar" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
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
    /// 3.3: a picked game folder stays a folder.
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
        let extensions = known?.extensions ?? Array(Set(GameConsole.allCases.flatMap(\.extensions)))
        let (file, cleanup) = try unpacked(picked, matching: { extensions.contains($0) }, extensions: extensions)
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
        let target = folder.appendingPathComponent(name)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        if move { try fm.moveItem(at: source, to: target) } else { try fm.copyItem(at: source, to: target) }
        try? fm.removeItem(at: Self.sidecarURL(target))
    }

    /// 3.3.1: the game leaves the list at once and its files are deleted off the main
    /// thread. Deleting a big game folder on it blocked the
    /// app while the details page closed, and iOS stopped it.
    func remove(_ game: ConsoleGame) {
        games.removeAll { $0.id == game.id }
        let urls = [game.url, Self.sidecarURL(game.url)]
        Task {
            await Task.detached(priority: .userInitiated) {
                for url in urls { try? FileManager.default.removeItem(at: url) }
            }.value
            refresh()
        }
    }
}
