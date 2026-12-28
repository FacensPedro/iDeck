// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 Akshay CM
// Ported from Madeira's EpicLibrary.swift; iDeck keeps installed games in its
// own Wine prefix (Documents/wine/drive_c).
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

import CryptoKit
import Foundation
import UIKit

// The Epic Games account's games and their downloads (docs/EPIC.md).
//
// Epic decides ownership: the list is the account's Windows assets, and a build's
// manifest is only served to an account that owns it. Games download unmodified
// from Epic's CDN into C:\Program Files\Epic Games\<folder> and start as their own
// program in Wine, with a one-use Epic sign-in code on the command line (the
// launcher's own -AUTH_PASSWORD/-AUTH_TYPE=exchangecode arguments), so the game
// signs in to Epic Online Services itself. There is no Epic launcher in the
// prefix. `env.MADEIRA_EPIC = 0` turns the whole thing off.
// Log tags: [epic-library], [epic-download], [epic-launch] (app names, counts and
// short reason codes; never account data).

/// A game the account owns.
struct EpicOwnedGame: Codable, Identifiable, Hashable, Sendable {
    var appName: String
    var title: String
    var namespace: String
    var catalogItemID: String
    var buildVersion: String
    var cover: URL?
    var wide: URL?
    var folderName: String
    var canRunOffline: Bool
    var requiresOwnershipToken: Bool
    var additionalCommandLine: String?
    /// The catalog's category paths ("games", "engines", ...); nil in a list cached
    /// before they were kept, which looks the game up again.
    var publishers: [String]? = nil
    var categories: [String]? = nil
    var id: String { appName }
}

/// A game Madeira installed: where, which build and how it starts.
struct EpicInstalledGame: Codable, Sendable {
    var appName: String
    var title: String
    var namespace: String
    var catalogItemID: String
    /// The install folder, relative to drive_c ("Program Files/Epic Games/rocketleague").
    var folder: String
    var buildVersion: String
    /// The program, relative to the install folder, with "/" separators.
    var launchExe: String
    var launchCommand: String
    var installBytes: Int64
    var canRunOffline: Bool
    var requiresOwnershipToken: Bool
    var additionalCommandLine: String?
    /// The build's content keys (encrypted builds only), to read the saved manifest again.
    var secrets: [String: String]?
    /// Optional content of the build's own manifest (its install tags) the player
    /// installed; nil or empty: the base game only.
    var selectedTags: [String]?
    var programPath: String { folder + "/" + launchExe }

    func launchURL(in drive: URL) -> URL {
        let manifestURL = drive.appendingPathComponent(programPath)
        let relativePath: String
        switch (title.lowercased(), manifestURL.lastPathComponent.lowercased()) {
        case ("maneater", "maneater.exe"):
            relativePath = "Maneater/Binaries/Win64/Maneater-Win64-Shipping.exe"
        case ("borderlands 2", "launcher.exe"):
            relativePath = "Binaries/Win32/Borderlands2.exe"
        // Mafia: Definitive Edition's launcher.exe is the 2K launcher (a web view that
        // stops while FEX loads it); the game's own exe sits beside it.
        case (let name, "launcher.exe") where name.contains("mafia") && name.contains("definitive"):
            relativePath = "mafiadefinitiveedition.exe"
        default:
            // Bethesda's launchers (FalloutNVLauncher.exe and the others): the game's
            // own executable beside them, as for every store (WindowsEnvironment).
            return WindowsEnvironment.bethesdaGameExecutable(for: manifestURL) ?? manifestURL
        }
        let binary = drive.appendingPathComponent(folder).appendingPathComponent(relativePath)
        return (try? binary.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            ? binary : manifestURL
    }
}

/// A DLC the account owns that has files to download (Epic lists it as an asset).
struct EpicOwnedDLC: Codable, Identifiable, Hashable, Sendable {
    var appName: String
    var title: String
    var namespace: String
    var catalogItemID: String
    var buildVersion: String
    var image: URL?
    var id: String { appName }
}

/// Optional content inside a game's own build: the files Epic marks with one install
/// tag (a DLC shipped with the game, high-resolution textures, a language's audio).
struct EpicOptionalPack: Identifiable, Hashable, Sendable {
    var tag: String
    /// Bytes of the files only this optional content adds.
    var bytes: Int64
    var id: String { tag }

    /// The packs of a manifest: each tag with the size of its files, largest first.
    static func packs(in manifest: EpicManifest) -> [EpicOptionalPack] {
        var sizes: [String: Int64] = [:]
        for file in manifest.files where file.symlinkTarget.isEmpty {
            for tag in Set(file.installTags) { sizes[tag, default: 0] += file.size }
        }
        return sizes.map { EpicOptionalPack(tag: $0.key, bytes: $0.value) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.tag < $1.tag }
    }
}

/// A DLC installed into its base game's folder.
struct EpicInstalledDLC: Codable, Sendable {
    var appName: String
    var baseApp: String
    var buildVersion: String
    var secrets: [String: String]?
}

@MainActor final class EpicLibrary: ObservableObject {
    static let shared = EpicLibrary()

    static var enabled: Bool { true }

    @Published private(set) var signedIn = false
    private(set) var accountID: String?
    @Published private(set) var accountName: String? { didSet { PrivacyRedactor.register(accountName) } }
    @Published private(set) var owned: [EpicOwnedGame] = []
    @Published private(set) var installed: [String: EpicInstalledGame] = [:]
    /// Base game app name -> its downloadable DLC the account owns.
    @Published private(set) var dlcs: [String: [EpicOwnedDLC]] = [:]
    /// DLC app name -> where it is installed.
    @Published private(set) var installedDLC: [String: EpicInstalledDLC] = [:]
    /// Installed game -> the optional content its manifest offers (EpicOptionalPack).
    @Published private(set) var optionalPacks: [String: [EpicOptionalPack]] = [:]
    @Published private(set) var refreshing = false
    @Published private(set) var libraryUpdated: Date?
    @Published var error: String?

    struct Download: Equatable {
        enum Kind: String { case install, update, repair }
        enum State: Equatable { case queued, active, paused, failed(String) }
        var kind: Kind
        var state: State
        var progress = EpicDownloadProgress()
    }
    @Published private(set) var downloads: [String: Download] = [:]
    private var queue: [String] = []
    private var active: (app: String, task: Task<Void, Never>)?
    private var inSession = false
    private var resumeAfterSession = Set<String>()
    private var cancellationCleanup: [String: Task<Void, Never>] = [:]
    private var resumeAfterBackground = Set<String>()
    private var started = false
    private var timer: Timer?
    /// Continued processing ("<bundle id>.download.epic") or the grace period.
    private var background: BackgroundDownloads { BackgroundDownloads.epic }
    private let api = EpicAPI.shared
    private let downloader = EpicDownloader()

    private init() { loadInstalled() }

    var hasActiveDownload: Bool { downloads.values.contains { $0.state == .active || $0.state == .queued } }
    func game(_ app: String) -> EpicOwnedGame? { owned.first { $0.appName == app } }

    /// Compressed bytes for a fresh download of the selected base files.
    @Published private(set) var manifestSizes: [String: Int64] = [:]
    private var manifestSizeBuilds: [String: String] = [:]
    private var accountGeneration = 0

    /// Size for the game details page: the recorded install size, or the
    /// download size of the current build.
    func loadSize(_ app: String) async {
        if let record = installed[app] {
            let folder = Self.drive.appendingPathComponent(record.folder).resolvingSymlinksInPath()
            let measured = await Task.detached(priority: .utility) {
                SteamInstallFiles.logicalInstalledSize(at: folder)
            }.value
            if let measured, measured > 0, downloads[app] == nil,
               installed[app]?.folder == record.folder, installed[app]?.buildVersion == record.buildVersion {
                installed[app]?.installBytes = Int64(clamping: measured)
            }
            return
        }
        guard signedIn, let game = game(app) else { return }
        if manifestSizes[app] != nil && manifestSizeBuilds[app] == game.buildVersion { return }
        let generation = accountGeneration
        let account = accountID
        let asset = EpicAsset(appName: game.appName, labelName: "Live", buildVersion: game.buildVersion,
                              catalogItemId: game.catalogItemID, namespace: game.namespace)
        guard let location = try? await api.manifestLocation(asset),
              let data = try? await api.manifest(location),
              let manifest = try? await Task.detached(priority: .utility, operation: {
                  try EpicManifest.parse(data, secrets: location.secrets)
              }).value else { return }
        guard signedIn, accountGeneration == generation, accountID == account,
              installed[app] == nil, game == self.game(app) else { return }
        manifestSizeBuilds[app] = game.buildVersion
        manifestSizes[app] = manifest.baseDownloadBytes

    }

    // MARK: Files

    static var drive: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("wine/drive_c", isDirectory: true)
    }

    /// drive_c/users/<name>: the Wine user's folder, once a prefix exists.
    static func wineUserFolder(drive: URL) -> URL? {
        let users = drive.appendingPathComponent("users", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: users.path)) ?? []
        guard let name = names.sorted().first(where: { $0 != "Public" && !$0.hasPrefix(".") }) else { return nil }
        return users.appendingPathComponent(name, isDirectory: true)
    }
    static let installRoot = "Program Files/Epic Games"
    private static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iDeck", isDirectory: true)
    }
    private static var cacheURL: URL { support.appendingPathComponent("epic-library.json") }
    private static var installedURL: URL { support.appendingPathComponent("epic-installed.json") }
    private static var installedDLCURL: URL { support.appendingPathComponent("epic-installed-dlc.json") }
    private static func manifestURL(_ app: String) -> URL {
        support.appendingPathComponent("epic-manifests", isDirectory: true).appendingPathComponent(safeName(app) + ".manifest")
    }
    private static func journalURL(_ app: String) -> URL {
        support.appendingPathComponent("epic-downloads", isDirectory: true).appendingPathComponent(safeName(app) + ".journal")
    }
    /// A file or folder name made from Epic's text: no separators, no dots at the ends.
    static func safeName(_ text: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = String(text.unicodeScalars.map { banned.contains($0) ? "_" : Character($0) })
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return cleaned.isEmpty ? "game" : String(cleaned.prefix(120))
    }
    private struct Cache: Codable { var version: Int; var updated: Date; var account: String; var games: [EpicOwnedGame] }
    private static func accountKey(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Lifecycle

    /// Called when the library shows the Epic section; once per app run.
    func start() {
        guard Self.enabled, !started else { return }
        started = true
        background.attach(active: { [weak self] in self?.hasActiveDownload == true },
                          pause: { [weak self] in self?.pauseForBackground() },
                          resume: { [weak self] in self?.resumeFromBackground(); self?.reconcileSession() })
        Task {
            let account = await api.account()
            signedIn = account != nil
            accountID = account?.id
            accountName = account?.name
            if let account { loadCache(account: account.id) }
            EpicLog.event("[epic-library] start signed-in=\(signedIn ? 1 : 0) cached=\(owned.count) installed=\(installed.count)")
            if signedIn, Date().timeIntervalSince(libraryUpdated ?? .distantPast) > 6 * 3600 {
                await refreshLibrary(interactive: false)
            }
            if signedIn { EpicCloud.shared.startupCheck() }
        }
    }

    private func loadCache(account: String) {
        guard let data = try? Data(contentsOf: Self.cacheURL), data.count <= 32 << 20,
              let cache = try? JSONDecoder().decode(Cache.self, from: data), cache.version == 1,
              cache.account == Self.accountKey(account) else { return }
        owned = cache.games; libraryUpdated = cache.updated
    }

    private func writeCache(account: String) {
        guard let updated = libraryUpdated else { return }
        try? FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Cache(version: 1, updated: updated, account: Self.accountKey(account), games: owned))
            .write(to: Self.cacheURL, options: .atomic)
    }

    /// Reads the install records again (games added from outside).
    func reloadInstalled() { loadInstalled() }

    private func loadInstalled() {
        guard let data = try? Data(contentsOf: Self.installedURL),
              let records = try? JSONDecoder().decode([String: EpicInstalledGame].self, from: data) else { return }
        // A record whose program is gone (the folder was deleted in Files) is dropped.
        installed = records.filter { FileManager.default.fileExists(atPath: Self.drive.appendingPathComponent($0.value.programPath).path) }
        if let dlcData = try? Data(contentsOf: Self.installedDLCURL),
           let dlcRecords = try? JSONDecoder().decode([String: EpicInstalledDLC].self, from: dlcData) {
            installedDLC = dlcRecords.filter { installed[$0.value.baseApp] != nil }
        }
    }

    private func writeInstalledDLC() {
        try? FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(installedDLC).write(to: Self.installedDLCURL, options: .atomic)
    }

    private func writeInstalled() {
        try? FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(installed).write(to: Self.installedURL, options: .atomic)
    }

    // MARK: Account

    /// The authorization code from Epic's login page (EpicSignInView).
    func signIn(code: String) async throws {
        let session = try await api.signIn(authorizationCode: code)
        await signedIn(session)
    }

    /// Signs in through Epic's page in Safari and connects by itself when the account
    /// approves there (EpicAPI.beginDeviceLogin). Returns when signed in, or throws.
    func signInWithSafari(open: @MainActor (URL) -> Void) async throws {
        let login = try await api.beginDeviceLogin()
        open(login.url)
        while Date() < login.expires {
            try await Task.sleep(nanoseconds: UInt64(login.interval * 1_000_000_000))
            if let session = try await api.pollDeviceLogin(login) {
                await signedIn(session)
                return
            }
        }
        throw EpicAPIError.invalid("sign-in timed out")
    }

    private func signedIn(_ session: EpicSession) async {
        accountGeneration += 1
        manifestSizes.removeAll()
        manifestSizeBuilds.removeAll()
        signedIn = true
        accountName = session.displayName
        accountID = session.accountID
        owned = []; libraryUpdated = nil
        await refreshLibrary(interactive: true)
        EpicCloud.shared.startupCheck()
    }

    /// Removes the tokens and the cached list. Installed games stay; they need a
    /// sign-in again to start online or to update.
    func signOut() {
        for app in Array(downloads.keys) { pause(app) }
        Task { await api.signOut() }
        try? FileManager.default.removeItem(at: Self.cacheURL)
        accountGeneration += 1
        manifestSizes.removeAll()
        manifestSizeBuilds.removeAll()
        signedIn = false; accountName = nil; accountID = nil; owned = []; libraryUpdated = nil
    }

    private func handle(_ error: Error, context: String, report: Bool) {
        if case EpicAPIError.signedOut = error {
            accountGeneration += 1
            manifestSizes.removeAll()
            manifestSizeBuilds.removeAll()
            signedIn = false; accountName = nil; accountID = nil
        }
        let reason = (error as? EpicAPIError)?.reason ?? (error as? URLError).map { "url-\($0.code.rawValue)" } ?? String(describing: type(of: error))
        EpicLog.event("[epic-library] \(context) failed reason=\(reason)")
        if report { self.error = error.localizedDescription }
    }

    // MARK: Library

    func refreshLibrary(interactive: Bool = true) async {
        guard Self.enabled, signedIn, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let assets = try await api.assets().filter { $0.namespace != "ue" }
            var known = Dictionary(owned.map { ($0.appName, $0) }, uniquingKeysWith: { a, _ in a })
            // Catalog details for new games, games whose build changed and games cached without
            // their categories; at most eight at once.
            let wanted = assets.filter {
                known[$0.appName] == nil || known[$0.appName]?.buildVersion != $0.buildVersion || known[$0.appName]?.categories == nil || known[$0.appName]?.publishers == nil
            }
            var details: [String: EpicCatalogItem] = [:]
            try await withThrowingTaskGroup(of: (String, EpicCatalogItem?).self) { group in
                var next = 0
                func add() {
                    guard next < wanted.count else { return }
                    let asset = wanted[next]; next += 1
                    group.addTask { [api] in (asset.appName, try? await api.catalogItem(namespace: asset.namespace, id: asset.catalogItemId)) }
                }
                for _ in 0..<8 { add() }
                while let (app, item) = try await group.next() {
                    if let item { details[app] = item }
                    add()
                }
            }
            var games: [EpicOwnedGame] = []
            var ownedDLC: [(main: String, dlc: EpicOwnedDLC)] = []
            for asset in assets {
                if let item = details[asset.appName] {
                    if item.isDLC, let main = item.mainGameID, item.attributes["ThirdPartyManagedApp"] == nil {
                        ownedDLC.append((main, EpicOwnedDLC(
                            appName: asset.appName, title: item.title.isEmpty ? asset.appName : item.title,
                            namespace: asset.namespace, catalogItemID: asset.catalogItemId, buildVersion: asset.buildVersion,
                            image: item.images["DieselGameBox"] ?? item.images["OfferImageWide"] ?? item.images["Thumbnail"]
                                ?? item.images["DieselGameBoxTall"])))
                    }
                    if item.isDLC || item.attributes["ThirdPartyManagedApp"] != nil || !Self.isGame(categories: item.categories) {
                        known[asset.appName] = nil; continue
                    }
                    let images = item.images
                    games.append(EpicOwnedGame(
                        appName: asset.appName, title: item.title.isEmpty ? asset.appName : item.title, namespace: asset.namespace,
                        catalogItemID: asset.catalogItemId, buildVersion: asset.buildVersion,
                        cover: images["DieselGameBoxTall"] ?? images["OfferImageTall"] ?? images["Thumbnail"],
                        wide: images["DieselGameBox"] ?? images["OfferImageWide"],
                        folderName: Self.safeName(item.attributes["FolderName"] ?? asset.appName),
                        canRunOffline: (item.attributes["CanRunOffline"] ?? "true").lowercased() == "true",
                        requiresOwnershipToken: (item.attributes["OwnershipToken"] ?? "false").lowercased() == "true",
                        additionalCommandLine: item.attributes["AdditionalCommandLine"], publishers: item.publishers, categories: item.categories))
                } else if var game = known[asset.appName], Self.isGame(categories: game.categories ?? []) {
                    game.buildVersion = asset.buildVersion
                    games.append(game)
                }
            }
            let builds = Dictionary(games.map { ($0.appName, $0.buildVersion) }, uniquingKeysWith: { first, _ in first })
            manifestSizes = manifestSizes.filter { builds[$0.key] == manifestSizeBuilds[$0.key] }
            manifestSizeBuilds = manifestSizeBuilds.filter { builds[$0.key] == $0.value }
            owned = games.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            let byCatalog = Dictionary(games.map { ($0.catalogItemID, $0.appName) }, uniquingKeysWith: { first, _ in first })
            var grouped: [String: [EpicOwnedDLC]] = [:]
            for entry in ownedDLC {
                guard let base = byCatalog[entry.main] else { continue }
                grouped[base, default: []].append(entry.dlc)
            }
            dlcs = grouped.mapValues { $0.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
            libraryUpdated = Date()
            if let account = await api.account() { writeCache(account: account.id); accountName = account.name }
            EpicLog.event("[epic-library] owned assets=\(assets.count) games=\(owned.count) dlc=\(ownedDLC.count)")
        } catch {
            handle(error, context: "library", report: interactive)
        }
    }

    /// Whether a catalog item with these categories belongs in the games list. Not games:
    /// mods (as Legendary) and add-ons ("addons/durable", "addons/consumable": ported from
    /// willfaust/Madeira#207, iediot), and Unreal Engine content outside the "ue"
    /// namespace: marketplace assets, plugins and sample projects ("Animation Starter
    /// Pack"), and engines and editors ("ARK ModKit (UE4)" is filed under "engines" and
    /// "applications"). Only items filed under "games" are listed: software
    /// and applications without that category are left out too.
    static func isGame(categories: [String]) -> Bool {
        let roots = Set(categories.map { $0.split(separator: "/").first.map(String.init) ?? $0 })
        if roots.contains("mods") || roots.contains("addons") { return false }
        return roots.contains("games")
    }

    func updateAvailable(_ app: String) -> Bool {
        guard let record = installed[app], let latest = game(app)?.buildVersion, !latest.isEmpty else { return false }
        return latest != record.buildVersion
    }

    func hasPartialDownload(_ app: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.journalURL(app).path)
    }

    // MARK: Downloads

    func install(_ app: String) { enqueue(app, kind: installed[app] == nil ? .install : .update) }
    func repair(_ app: String) { enqueue(app, kind: .repair) }

    private func enqueue(_ app: String, kind: Download.Kind) {
        guard Self.enabled else { return }
        guard signedIn else { error = "Sign in to Epic Games to download games."; return }
        if kind == .install, AntiCheatPolicy.isBlocked(title: game(app)?.title ?? app, epicAppName: app) { error = AntiCheatPolicy.message; return }
        guard !EpicCloud.shared.isBusy else { error = "Wait for Epic save sync to finish, then try again."; return }
        if active?.app == app || queue.contains(app) { return }
        if inSession { resumeAfterSession.insert(app); downloads[app] = Download(kind: kind, state: .paused); return }
        var item = downloads[app] ?? Download(kind: kind, state: .queued)
        item.state = .queued
        downloads[app] = item
        queue.append(app)
        startTimer()
        pump()
    }

    func pause(_ app: String) {
        if let current = active, current.app == app {
            current.task.cancel()
            // Shown as paused at once: the task stops at its next chunk.
            downloads[app]?.state = .paused
        } else if let index = queue.firstIndex(of: app) {
            queue.remove(at: index)
            downloads[app]?.state = .paused
        }
        resumeAfterSession.remove(app)
    }

    /// Stop download: ends the download and uninstalls the game. A first install
    /// loses its partial files; an installed game being updated is uninstalled.
    func cancel(_ app: String) {
        let running = active?.app == app ? active?.task : nil
        let firstInstall = installed[app] == nil
        pause(app)
        downloads[app] = nil
        if !firstInstall {
            cancellationCleanup[app] = Task {
                await running?.value
                uninstall(app)
                cancellationCleanup.removeValue(forKey: app)
            }
            return
        }
        guard let game = game(app) else { return }
        let folder = Self.drive.appendingPathComponent(Self.installRoot).appendingPathComponent(game.folderName)
        cancellationCleanup[app] = Task {
            await running?.value
            if !ExternalInstallLink.removeInstallDirectory(at: folder) {
                EpicLog.event("[epic-download] external cleanup failed; files kept for retry")
            }
            try? FileManager.default.removeItem(at: Self.journalURL(app))
            EpicLog.event("[epic-download] cancelled app=\(app) partial-files-removed=1")
            cancellationCleanup.removeValue(forKey: app)
        }
    }

    func cancelAndWait(_ app: String) async {
        let running = active?.app == app ? active?.task : nil
        cancel(app)
        let cleanup = cancellationCleanup[app]
        await running?.value
        await cleanup?.value
    }

    /// Deletes the game's files and its library entry (its per-game settings).
    func uninstall(_ app: String) {
        guard let record = installed[app], !inSession else { return }
        pause(app)
        downloads[app] = nil
        let folder = Self.drive.appendingPathComponent(record.folder, isDirectory: true)
        let manifest = Self.manifestURL(app), journal = Self.journalURL(app)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let removed = await Task.detached(priority: .utility) {
                ExternalInstallLink.removeInstallDirectory(at: folder)
            }.value
            guard removed else {
                self.error = tr("The game files could not be deleted from the selected storage location. Reconnect it and try again.")
                EpicLog.event("[epic-download] uninstall failed app=\(app); installed record kept")
                return
            }
            self.installed[app] = nil
            self.writeInstalled()
            for (dlc, entry) in self.installedDLC where entry.baseApp == app {
                self.installedDLC[dlc] = nil
                try? FileManager.default.removeItem(at: Self.manifestURL(dlc))
            }
            self.writeInstalledDLC()
            try? FileManager.default.removeItem(at: manifest)
            try? FileManager.default.removeItem(at: journal)
            self.error = nil
            EpicLog.event("[epic-download] uninstalled app=\(app)")
        }
    }

    // MARK: DLC

    /// The DLC entry for an app name, with its base game, when it is a DLC.
    private func dlcEntry(_ app: String) -> (base: String, dlc: EpicOwnedDLC)? {
        for (base, list) in dlcs { if let dlc = list.first(where: { $0.appName == app }) { return (base, dlc) } }
        if let record = installedDLC[app] {
            return (record.baseApp, EpicOwnedDLC(appName: app, title: app, namespace: installed[record.baseApp]?.namespace ?? "",
                                                 catalogItemID: "", buildVersion: record.buildVersion, image: nil))
        }
        return nil
    }


    /// Installs or updates a DLC into its base game's folder, as the Epic launcher does.
    func installDLC(_ dlcApp: String) {
        guard let entry = dlcEntry(dlcApp), installed[entry.base] != nil else {
            error = "Install the game before its DLC."; return
        }
        enqueue(dlcApp, kind: installedDLC[dlcApp] == nil ? .install : .update)
    }

    /// Deletes the DLC's files (those its manifest lists and the base game does not).
    // MARK: Optional content

    /// The optional content of an installed game, from its saved manifest.
    func loadOptionalPacks(_ app: String) async {
        guard let record = installed[app], optionalPacks[app] == nil else { return }
        let url = Self.manifestURL(app), secrets = record.secrets ?? [:]
        let packs = await Task.detached(priority: .utility) { () -> [EpicOptionalPack] in
            guard let data = try? Data(contentsOf: url), let manifest = try? EpicManifest.parse(data, secrets: secrets) else { return [] }
            return EpicOptionalPack.packs(in: manifest)
        }.value
        if installed[app]?.buildVersion == record.buildVersion { optionalPacks[app] = packs }
    }

    func packInstalled(_ app: String, tag: String) -> Bool { installed[app]?.selectedTags?.contains(tag) == true }

    /// Adds an optional content to the game: its files download as an update of the
    /// installed build, which keeps every file already there.
    func installPack(_ app: String, tag: String) {
        guard installed[app] != nil, downloads[app] == nil, !inSession else { return }
        var tags = Set(installed[app]?.selectedTags ?? [])
        tags.insert(tag)
        installed[app]?.selectedTags = tags.sorted()
        writeInstalled()
        EpicLog.event("[epic-download] optional content add app=\(app) tag=\(tag)")
        enqueue(app, kind: .update)
    }

    /// Removes an optional content's files: those carrying its tag that neither the base
    /// game (untagged) nor another installed optional content also needs.
    func uninstallPack(_ app: String, tag: String) {
        guard let record = installed[app], downloads[app] == nil, !inSession else { return }
        let remaining = Set(record.selectedTags ?? []).subtracting([tag])
        installed[app]?.selectedTags = remaining.isEmpty ? nil : remaining.sorted()
        writeInstalled()
        let folder = Self.drive.appendingPathComponent(record.folder, isDirectory: true)
        let url = Self.manifestURL(app), secrets = record.secrets ?? [:]
        Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url), let manifest = try? EpicManifest.parse(data, secrets: secrets) else { return }
            let paths = EpicPathResolver(root: folder)
            for file in manifest.files where file.installTags.contains(tag) && remaining.isDisjoint(with: file.installTags) {
                if let parts = EpicManifest.components(file.name), let existing = paths.existing(parts) {
                    try? FileManager.default.removeItem(at: existing)
                }
            }
        }
        EpicLog.event("[epic-download] optional content removed app=\(app) tag=\(tag)")
    }

    func uninstallDLC(_ dlcApp: String) {
        guard let record = installedDLC[dlcApp], let base = installed[record.baseApp], !inSession else { return }
        pause(dlcApp); downloads[dlcApp] = nil
        installedDLC[dlcApp] = nil
        writeInstalledDLC()
        let folder = Self.drive.appendingPathComponent(base.folder, isDirectory: true)
        let dlcData = try? Data(contentsOf: Self.manifestURL(dlcApp))
        let baseData = try? Data(contentsOf: Self.manifestURL(record.baseApp))
        let dlcSecrets = record.secrets ?? [:], baseSecrets = base.secrets ?? [:]
        let manifestFile = Self.manifestURL(dlcApp)
        Task.detached(priority: .utility) {
            guard let dlcData, let manifest = try? EpicManifest.parse(dlcData, secrets: dlcSecrets) else { return }
            let baseNames = Set((baseData.flatMap { try? EpicManifest.parse($0, secrets: baseSecrets) }?.files ?? []).map { $0.name.lowercased() })
            let paths = EpicPathResolver(root: folder)
            for file in manifest.files where !baseNames.contains(file.name.lowercased()) {
                if let parts = EpicManifest.components(file.name), let url = paths.existing(parts) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            try? FileManager.default.removeItem(at: manifestFile)
        }
        EpicLog.event("[epic-download] uninstalled dlc=\(dlcApp) base=\(record.baseApp)")
    }

    private func installDLCFiles(_ app: String, dlc: EpicOwnedDLC, baseApp: String) async throws {
        guard let base = installed[baseApp] else { throw EpicAPIError.invalid("dlc-without-game") }
        if let cloudProvider = try CloudStorageManager.shared.prepareCloudInstallDestination(
            prefix: Self.drive.deletingLastPathComponent()
        ) {
            let localGameFolder = Self.drive.appendingPathComponent(base.folder, isDirectory: true)
            guard ExternalDrives.shared.externalInstallMatches(
                local: localGameFolder, store: "Epic", provider: cloudProvider.rawValue
            ) else {
                throw NSError(domain: "iDeck.CloudStorage", code: 3,
                              userInfo: [NSLocalizedDescriptionKey:
                                tr("This Epic game is already installed on this device. Move or reinstall it in cloud mode before adding DLC.")])
            }
        }
        let asset = EpicAsset(appName: app, labelName: "Live", buildVersion: dlc.buildVersion,
                              catalogItemId: dlc.catalogItemID, namespace: dlc.namespace)
        let location = try await api.manifestLocation(asset)
        let data = try await api.manifest(location)
        let manifest = try await Task.detached(priority: .userInitiated) { try EpicManifest.parse(data, secrets: location.secrets) }.value
        let previousData = try? Data(contentsOf: Self.manifestURL(app))
        let previousSecrets = installedDLC[app]?.secrets ?? [:]
        let previous = await Task.detached(priority: .utility) { previousData.flatMap { try? EpicManifest.parse($0, secrets: previousSecrets) } }.value
        EpicLog.event("[epic-download] start dlc=\(app) base=\(baseApp) files=\(manifest.files.count)")
        let result = try await downloader.install(
            manifest: manifest, baseURLs: location.baseURLs, secrets: location.secrets,
            folder: Self.drive.appendingPathComponent(base.folder, isDirectory: true),
            previous: previous, verifyAll: false, journal: Self.journalURL(app)) { progress in
                guard ProgressThrottle.allow("epic:" + app, state: "\(progress.phase)",
                                             done: progress.doneBytes, total: progress.totalBytes) else { return }
                Task { @MainActor in
                    EpicLibrary.shared.downloads[app]?.progress = progress
                    BackgroundDownloads.epic.progress(done: progress.doneBytes, total: progress.totalBytes)
                }
            }
        try? FileManager.default.createDirectory(at: Self.manifestURL(app).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.manifestURL(app), options: .atomic)
        installedDLC[app] = EpicInstalledDLC(appName: app, baseApp: baseApp,
                                             buildVersion: manifest.buildVersion.isEmpty ? location.buildVersion : manifest.buildVersion,
                                             secrets: location.secrets.isEmpty ? nil : location.secrets)
        writeInstalledDLC()
        EpicLog.event("[epic-download] done dlc=\(app) written=\(result.filesWritten) kept=\(result.filesKept)")
    }

    private func pump() {
        guard active == nil, !inSession, !queue.isEmpty else { return }
        let app = queue.removeFirst()
        downloads[app]?.state = .active
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(app)
        }
        active = (app, task)
        background.started(name: game(app)?.title ?? installed[app]?.title ?? "Epic game")
    }

    private func run(_ app: String) async {
        let kind = downloads[app]?.kind ?? .install
        var outcome = BackgroundDownloads.Outcome.paused
        BenchmarkSession.begin(kind: "install", scenario: "Epic: " + (game(app)?.title ?? installed[app]?.title ?? app),
                               settings: ["store": "epic", "operation": kind.rawValue])
        do {
          let cloudProvider = try CloudStorageManager.shared.prepareCloudInstallDestination(
              prefix: Self.drive.deletingLastPathComponent()
          )
          if let entry = dlcEntry(app) {
            try await installDLCFiles(app, dlc: entry.dlc, baseApp: entry.base)
            downloads[app] = nil
            outcome = .completed
          } else {
            guard let game = game(app) ?? installed[app].map({ record in
                EpicOwnedGame(appName: record.appName, title: record.title, namespace: record.namespace, catalogItemID: record.catalogItemID,
                              buildVersion: record.buildVersion, folderName: URL(fileURLWithPath: record.folder).lastPathComponent,
                              canRunOffline: record.canRunOffline, requiresOwnershipToken: record.requiresOwnershipToken,
                              additionalCommandLine: record.additionalCommandLine)
            }) else { throw EpicAPIError.invalid("unknown-game") }
            if kind == .install {
                var publishers = game.publishers
                if publishers == nil {
                    publishers = try await api.catalogItem(namespace: game.namespace, id: game.catalogItemID)?.publishers
                }
                if let client = SystemCoordinator.StoreClient.required(for: publishers ?? [], title: game.title),
                   await Task.detached(priority: .utility, operation: { client.installedURL == nil }).value {
                    throw NSError(domain: "iDeck.StoreClient", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: client.installInstruction])
                }
            }
            let asset = EpicAsset(appName: game.appName, labelName: "Live", buildVersion: game.buildVersion,
                                  catalogItemId: game.catalogItemID, namespace: game.namespace)
            // iDeck: the installed build's file list is read and parsed while the new
            // manifest downloads, instead of after it (a large game's list took seconds).
            let previousManifestURL = Self.manifestURL(app)
            let previousSecrets = installed[app]?.secrets ?? [:]
            let previousTask = Task.detached(priority: .userInitiated) { () -> EpicManifest? in
                guard let data = try? Data(contentsOf: previousManifestURL) else { return nil }
                return try? EpicManifest.parse(data, secrets: previousSecrets)
            }
            let location = try await api.manifestLocation(asset)
            downloader.window = DownloadSpeed.epicWindow
            let data = try await api.manifest(location)
            let manifest = try await Task.detached(priority: .userInitiated) { try EpicManifest.parse(data, secrets: location.secrets) }.value
            let launch = manifest.launchExe.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !launch.isEmpty, EpicManifest.components(launch) != nil else {
                throw EpicFormatError.unsupported("no start program in the manifest")
            }
            let record = installed[app]
            let folder = record?.folder ?? (Self.installRoot + "/" + game.folderName)
            let localGameFolder = Self.drive.appendingPathComponent(folder, isDirectory: true)
            if let cloudProvider {
                if record == nil && !hasPartialDownload(app) {
                    guard ExternalDrives.shared.prepareExternalInstall(
                        local: localGameFolder, store: "Epic", provider: cloudProvider.rawValue
                    ) else {
                        throw NSError(domain: "iDeck.CloudStorage", code: 2,
                                      userInfo: [NSLocalizedDescriptionKey:
                                        tr("Could not prepare the selected storage location: %@", ExternalDrives.shared.lastError ?? tr("Unknown error"))])
                    }
                } else {
                    guard ExternalDrives.shared.externalInstallMatches(
                        local: localGameFolder, store: "Epic", provider: cloudProvider.rawValue
                    ) else {
                        throw NSError(domain: "iDeck.CloudStorage", code: 3,
                                      userInfo: [NSLocalizedDescriptionKey:
                                        tr("This Epic game is already installed on this device. Move or reinstall it in cloud mode before updating.")])
                    }
                }
            } else if record == nil && !hasPartialDownload(app) {
                ExternalDrives.shared.prepareExternalInstall(local: localGameFolder, store: "Epic")
            }
            // The installed build's file list, so an update keeps unchanged files without reading them.
            let previous = await previousTask.value
            EpicLog.event("[epic-download] start app=\(app) kind=\(kind.rawValue) files=\(manifest.files.count) chunks=\(manifest.chunks.count) level=\(manifest.featureLevel)")
            let result = try await downloader.install(
                manifest: manifest, baseURLs: location.baseURLs, secrets: location.secrets,
                folder: Self.drive.appendingPathComponent(folder, isDirectory: true),
                previous: kind == .repair ? nil : previous, verifyAll: kind == .repair, journal: Self.journalURL(app),
                includeTags: Set(record?.selectedTags ?? [])) { progress in
                    guard ProgressThrottle.allow("epic:" + app, state: "\(progress.phase)",
                                                 done: progress.doneBytes, total: progress.totalBytes) else { return }
                    Task { @MainActor in
                        EpicLibrary.shared.downloads[app]?.progress = progress
                        BackgroundDownloads.epic.progress(done: progress.doneBytes, total: progress.totalBytes)
                    }
                }
            try? FileManager.default.createDirectory(at: Self.manifestURL(app).deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: Self.manifestURL(app), options: .atomic)
            let finished = EpicInstalledGame(
                appName: app, title: game.title, namespace: game.namespace, catalogItemID: game.catalogItemID, folder: folder,
                buildVersion: manifest.buildVersion.isEmpty ? location.buildVersion : manifest.buildVersion,
                launchExe: launch, launchCommand: manifest.launchCommand, installBytes: result.installBytes,
                canRunOffline: game.canRunOffline, requiresOwnershipToken: game.requiresOwnershipToken,
                additionalCommandLine: game.additionalCommandLine, secrets: location.secrets.isEmpty ? nil : location.secrets,
                selectedTags: installed[app]?.selectedTags)
            installed[app] = finished
            optionalPacks[app] = EpicOptionalPack.packs(in: manifest)
            writeInstalled()
            downloads[app] = nil
            outcome = .completed
            // Rockstar's games need Rockstar Games Launcher: installed now, in the background.
            Task { await RockstarLauncher.installIfNeeded(gameFolder: Self.drive.appendingPathComponent(folder, isDirectory: true)) }
            EpicLog.event("[epic-download] done app=\(app) written=\(result.filesWritten) kept=\(result.filesKept) fetched=\(result.bytesFetched)")
          }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                if downloads[app] != nil { downloads[app]?.state = .paused }
                EpicLog.event("[epic-download] paused app=\(app)")
            } else {
                downloads[app]?.state = .failed(error.localizedDescription)
                outcome = .failed(error.localizedDescription)
                handle(error, context: "download app=\(app)", report: false)
                // A failed first install is removed, as Stop does: no half game is left.
                if installed[app] == nil, let game = game(app) {
                    let folder = Self.drive.appendingPathComponent(Self.installRoot).appendingPathComponent(game.folderName)
                    if !ExternalInstallLink.removeInstallDirectory(at: folder) {
                        EpicLog.event("[epic-download] external cleanup failed; files kept for retry")
                    }
                    try? FileManager.default.removeItem(at: Self.journalURL(app))
                    EpicLog.event("[epic-download] failed app=\(app): partial files removed")
                }
            }
        }
        active = nil
        background.ended(name: game(app)?.title ?? installed[app]?.title ?? "Epic game",
                         outcome: outcome, queueEmpty: queue.isEmpty)
        switch outcome {
        case .completed:
            BenchmarkSession.finish(kind: "install", outcome: "completed",
                                    installBytes: UInt64(max(0, installed[app]?.installBytes ?? 0)))
        case .failed(let message): BenchmarkSession.finish(kind: "install", outcome: "failed: " + message)
        case .paused: BenchmarkSession.finish(kind: "install", outcome: "paused")
        }
        pump()
    }

    // MARK: Sessions and the background

    /// A game session is starting or ended: downloads pause for it (memory, I/O
    /// and CPU belong to the game) and continue afterwards. Idempotent.
    func sessionChanged(active running: Bool) {
        guard running != inSession else { return }
        inSession = running
        if running {
            if let current = active { resumeAfterSession.insert(current.app); current.task.cancel() }
            for app in queue { resumeAfterSession.insert(app); downloads[app]?.state = .paused }
            queue.removeAll()
            if !resumeAfterSession.isEmpty { EpicLog.event("[epic-download] paused for a game session count=\(resumeAfterSession.count)") }
        } else {
            let resume = resumeAfterSession.sorted()
            resumeAfterSession.removeAll()
            for app in resume { enqueue(app, kind: downloads[app]?.kind ?? .install) }
        }
    }

    var sessionRunning: Bool {
        ideck_wineprocess_running() || ideck_wineserver_running()
    }

    func reconcileSession() { sessionChanged(active: sessionRunning) }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reconcileSession()
                if !self.hasActiveDownload { self.timer?.invalidate(); self.timer = nil }
            }
        }
    }

    /// iOS ended Madeira's background time (the grace period before iOS 26, or the
    /// continued-processing task): downloads pause cleanly (finished files are
    /// journaled) and continue when Madeira is active.
    private func pauseForBackground() {
        if let current = active { resumeAfterBackground.insert(current.app); current.task.cancel() }
        for app in queue { resumeAfterBackground.insert(app); downloads[app]?.state = .paused }
        queue.removeAll()
        EpicLog.event("[epic-download] paused for the background count=\(resumeAfterBackground.count)")
    }

    private func resumeFromBackground() {
        let apps = resumeAfterBackground.sorted()
        resumeAfterBackground.removeAll()
        for app in apps { enqueue(app, kind: downloads[app]?.kind ?? .install) }
    }

    // MARK: Launch

    /// The arguments Epic's launcher gives a game: a fresh one-use sign-in code for
    /// the account, the app and the account's name and id. Without a connection,
    /// a game Epic marks as playable offline starts without the code.
    func launchArguments(appName app: String) async throws -> String {
        guard let record = installed[app] else { throw EpicAPIError.invalid("not-installed") }
        var code = ""
        var ownershipFile: String?
        do {
            code = try await api.exchangeCode()
            if record.requiresOwnershipToken {
                let token = try await api.ownershipToken(namespace: record.namespace, catalogItemID: record.catalogItemID)
                let name = "epic-\(Self.safeName(record.namespace + record.catalogItemID)).ovt"
                let url = Self.drive.appendingPathComponent("ideck-games", isDirectory: true).appendingPathComponent(name)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try token.write(to: url, options: .atomic)
                ownershipFile = "C:\\ideck-games\\" + name
            }
        } catch let error as URLError where record.canRunOffline {
            EpicLog.event("[epic-launch] app=\(app) offline reason=url-\(error.code.rawValue)")
        } catch EpicAPIError.signedOut {
            signedIn = false; accountName = nil; accountID = nil
            throw EpicAPIError.signedOut
        }
        let account = await api.account()
        func quoted(_ s: String) -> String { s.contains(" ") ? "\"\(s)\"" : s }
        let name = (account?.name ?? "").replacingOccurrences(of: "\"", with: "")
        var args: [String] = []
        if !record.launchCommand.isEmpty { args.append(record.launchCommand) }
        if let extra = record.additionalCommandLine, !extra.isEmpty { args.append(extra) }
        args += ["-AUTH_LOGIN=unused", "-AUTH_PASSWORD=\(code)", "-AUTH_TYPE=exchangecode", "-epicapp=\(app)", "-epicenv=Prod"]
        if let ownershipFile { args.append(quoted("-epicovt=\(ownershipFile)")) }
        args += ["-EpicPortal", quoted("-epicusername=\(name)"), "-epicuserid=\(account?.id ?? "")", "-epiclocale=\(GameLanguage.locale("epic:" + app, separator: "-"))",
                 "-epicsandboxid=\(record.namespace)"]
        EpicLog.event("[epic-launch] app=\(app) online=\(code.isEmpty ? 0 : 1) ovt=\(ownershipFile == nil ? 0 : 1)")
        return args.joined(separator: " ")
    }
}
