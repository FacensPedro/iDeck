// AutoDLLManager: install, verify, pending DLLs, Wine log and undo.
// Split from AutoDLLManager.swift (iDeck 3.0 architecture).

import Foundation

extension AutoDLLManager {
    struct Installed: Codable, Equatable {
        var program: String
        var files: [String]
        var date: Date
    }

    static var ledgerURL: URL { cacheRoot.appendingPathComponent("installed.json") }

    static func ledger() -> [Installed] {
        (try? Data(contentsOf: ledgerURL)).flatMap { try? JSONDecoder().decode([Installed].self, from: $0) } ?? []
    }

    static func saveLedger(_ entries: [Installed]) {
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: ledgerURL, options: .atomic)
    }

    /// DLLs the Wine log of a failed start named as missing (c0000135): the next start
    /// gets them. Kept per program.
    static let pendingKey = "autoDLL.pending.v1"

    static func notePending(_ dlls: [String], program: URL) {
        let wanted = dlls.filter { component(for: $0) != nil }
        guard !wanted.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: pendingKey) as? [String: [String]] ?? [:]
        all[program.path] = Array(Set((all[program.path] ?? []) + wanted.map { $0.lowercased() })).sorted()
        UserDefaults.standard.set(all, forKey: pendingKey)
        wanted.compactMap(component(for:)).forEach(prefetch)
        AppLog.record("[auto-dll] \(program.lastPathComponent): \(wanted.joined(separator: ", ")) will be installed at the next start")
    }

    /// Before the launch: copies cached DLLs the check found missing, verifies, and
    /// starts downloads for the rest. Returns a line for the log and report.
    /// 3.3: with `waitForDownloads` (off the main thread), a component that is not cached
    /// yet is downloaded now, for up to three minutes, so the game gets its DLLs at this
    /// start instead of failing once and getting them at the next.
    @discardableResult
    static func resolve(_ result: DependencyCheck.Result, program: URL, prefix: URL,
                        waitForDownloads: Bool = false) -> String? {
        lastProgram = program
        let pending = (UserDefaults.standard.dictionary(forKey: pendingKey) as? [String: [String]])?[program.path] ?? []
        let missing = Array(Set(result.missing.map { $0.lowercased() } + pending)).sorted()
        guard !missing.isEmpty else { return nil }
        if waitForDownloads, !Thread.isMainThread {
            let needed = Set(missing.compactMap { component(for: $0.hasSuffix(".dll") ? $0 : $0 + ".dll") }.map(\.id))
            for component in catalog where needed.contains(component.id) && !isCached(component) {
                AppLog.record("[auto-dll] \(program.lastPathComponent): downloading \(component.title) before the start")
                let done = DispatchSemaphore(value: 0)
                Task.detached(priority: .userInitiated) {
                    do { try await prepare(component) } catch {
                        AppLog.record("[auto-dll] \(component.title): download failed: \(error.localizedDescription)")
                    }
                    done.signal()
                }
                if done.wait(timeout: .now() + 180) == .timedOut {
                    AppLog.record("[auto-dll] \(component.title): still downloading after 3 minutes; the game starts without it")
                }
            }
        }
        let machine: UInt16 = result.machine == 0x014C ? 0x014C : 0x8664
        let fm = FileManager.default
        let folder = program.deletingLastPathComponent()
        var copied: [String] = [], waiting: [String] = [], unknown: [String] = []
        for dll in missing {
            let file = dll.hasSuffix(".dll") ? dll : dll + ".dll"
            guard let component = component(for: file) else { unknown.append(file); continue }
            guard isCached(component) else { prefetch(component); waiting.append(file); continue }
            let source = cacheFolder(component, machine: machine).appendingPathComponent(file)
            let target = folder.appendingPathComponent(file)
            guard !fm.fileExists(atPath: target.path) else { continue }
            guard fm.fileExists(atPath: source.path) else { unknown.append(file); continue }
            // The cached copy is checked before it goes next to the game.
            guard isValidDLL(source, machine: machine) else {
                invalidate(component, reason: "\(file) is not a valid \(machine == 0x014C ? "x86" : "x64") DLL")
                prefetch(component)
                waiting.append(file)
                continue
            }
            if (try? fm.copyItem(at: source, to: target)) != nil, isValidDLL(target, machine: machine) {
                copied.append(file)
            } else {
                try? fm.removeItem(at: target)
            }
        }
        // Verify: a copy that the program still cannot use is taken back.
        if !copied.isEmpty {
            let runtime = DependencyCheck.runtimeFolder(for: result.machine) ?? "arm64ec-windows"
            let system = prefix.appendingPathComponent("drive_c/windows").appendingPathComponent(machine == 0x014C ? "syswow64" : "system32")
            if let again = DependencyCheck.check(program: program, systemFolders: [MadeiraRuntime.file(runtime), system]) {
                let still = Set(again.missing.map { $0.lowercased() } + again.wrongArchitecture.map { $0.lowercased() })
                for file in copied where still.contains(file) {
                    try? fm.removeItem(at: folder.appendingPathComponent(file))
                }
                copied.removeAll { still.contains($0) }
                DependencyCheck.last = again
            }
            var entries = ledger()
            entries.append(Installed(program: program.path, files: copied.map { folder.appendingPathComponent($0).path }, date: Date()))
            saveLedger(entries)
        }
        if !copied.isEmpty || waiting.isEmpty {
            var all = UserDefaults.standard.dictionary(forKey: pendingKey) as? [String: [String]] ?? [:]
            all[program.path] = waiting.isEmpty ? nil : waiting
            UserDefaults.standard.set(all, forKey: pendingKey)
        }
        var parts: [String] = []
        if !copied.isEmpty { parts.append("installed " + copied.joined(separator: ", ")) }
        if !waiting.isEmpty { parts.append("downloading for the next start " + waiting.joined(separator: ", ")) }
        if !unknown.isEmpty { parts.append("no official source known for " + unknown.joined(separator: ", ")) }
        let line = program.lastPathComponent + ": " + parts.joined(separator: "; ")
        AppLog.record("[auto-dll] " + line)
        return line
    }

    /// Copies the packages the game's page asks for next to its program, downloading
    /// their component from its publisher first. Files already there are left alone,
    /// and every copy is recorded, so Undo automatic DLLs removes it. Not for the
    /// main thread.
    static func installPackages(_ ids: [String], program: URL) {
        let wanted = packages.filter { item in ids.contains { $0.lowercased() == item.id } }
        let unknown = ids.filter { id in !packages.contains { $0.id == id.lowercased() } }
        if !unknown.isEmpty {
            AppLog.record("[auto-dll] unknown library package: " + unknown.joined(separator: ", "))
        }
        guard !wanted.isEmpty, let machine = DependencyCheck.read(program)?.machine else { return }
        let architecture: UInt16 = machine == 0x014C ? 0x014C : 0x8664
        let fm = FileManager.default
        let folder = program.deletingLastPathComponent()
        var copied: [String] = []
        for item in wanted {
            if !isCached(item.component) {
                let done = DispatchSemaphore(value: 0)
                Task.detached(priority: .userInitiated) {
                    do { try await prepare(item.component) } catch {
                        AppLog.record("[auto-dll] \(item.component.title): download failed: \(error.localizedDescription)")
                    }
                    done.signal()
                }
                _ = done.wait(timeout: .now() + 180)
            }
            guard isCached(item.component) else {
                AppLog.record("[auto-dll] \(item.id): not downloaded yet; installed at a later start")
                continue
            }
            for name in item.dlls {
                let source = cacheFolder(item.component, machine: architecture).appendingPathComponent(name + ".dll")
                let target = folder.appendingPathComponent(name + ".dll")
                guard !fm.fileExists(atPath: target.path), isValidDLL(source, machine: architecture),
                      (try? fm.copyItem(at: source, to: target)) != nil else { continue }
                copied.append(target.path)
            }
        }
        guard !copied.isEmpty else { return }
        saveLedger(ledger() + [Installed(program: program.path, files: copied, date: Date())])
        AppLog.record("[auto-dll] \(program.lastPathComponent): \(copied.count) package DLL(s) installed")
    }

    /// The program the last launch checked, for a failed start's Wine log.
    nonisolated(unsafe) static var lastProgram: URL?

    /// Catalog DLLs that a Wine log names as not found ("[dll-missing] ... foo.dll ...
    /// status=c0000135"), read 1 MB at a time from the session's part of the log.
    static func missingInLog(_ logURL: URL?, since offset: Int64?) -> [String] {
        guard let logURL, let handle = try? FileHandle(forReadingFrom: logURL) else { return [] }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        let start = max(UInt64(max(offset ?? 0, 0)), end > 16 << 20 ? end - (16 << 20) : 0)
        try? handle.seek(toOffset: start)
        let marker = Data("c0000135".utf8), notFound = Data("not found".utf8)
        var found = Set<String>()
        let names = catalog.flatMap(\.dlls).map { $0 + ".dll" }
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            guard chunk.range(of: marker) != nil || chunk.range(of: notFound) != nil,
                  let text = String(data: chunk, encoding: .utf8)?.lowercased() else { continue }
            // Madeira's "[dll-missing] ... status=c0000135" and Wine's own "Library X (which
            // is needed by Y) not found", which a start that goes on without the DLL writes.
            for line in text.split(separator: "\n")
            where line.contains("c0000135") || (line.contains("library ") && line.contains("not found")) {
                for name in names where line.contains(name) { found.insert(name) }
            }
        }
        return found.sorted()
    }

    /// Removes every DLL this manager put in a game's folder. Returns how many.
    @discardableResult
    static func rollbackAll() -> Int {
        var removed = 0
        for entry in ledger() {
            for path in entry.files where (try? FileManager.default.removeItem(atPath: path)) != nil { removed += 1 }
        }
        saveLedger([])
        UserDefaults.standard.removeObject(forKey: pendingKey)
        AppLog.record("[auto-dll] undo: \(removed) DLL(s) removed from game folders")
        return removed
    }

    // MARK: Microsoft's XACT (3.4)

    /// The program of this launch that gets Microsoft's XACT (its recommendation's
    /// nativeXACTProgram), set while the session's config is written.
    nonisolated(unsafe) static var nativeXACTProgram: String?

    /// XACT 3.1 and the XAudio2 it plays through (32-bit; XACT 3.1's games are).
    static let nativeXACTModules = ["xactengine3_1", "xaudio2_1"]

    /// Where Microsoft's XACT DLLs wait for the next Wine start (Documents/xact32).
    static var nativeXACTFolder: URL {
        (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())).appendingPathComponent("xact32", isDirectory: true)
    }

    /// A game that does not ask for Microsoft's XACT gets Wine's: the folder is emptied.
    static func clearNativeXACT() {
        try? FileManager.default.removeItem(at: nativeXACTFolder)
    }

    /// Puts Microsoft's XACT 3.1 and XAudio2 2.1, from the cached DirectX runtime, in the
    /// prefix's 32-bit system folder, where their COM classes point, and makes Wine
    /// prefer them for `program` only (AppDefaults; every other program keeps Wine's).
    /// Off the main thread the runtime is downloaded first, for up to three minutes.
    /// Returns a line for the log.
    static func provideNativeXACT(program: String, prefix: URL) -> String {
        if !isCached(directX), !Thread.isMainThread {
            let done = DispatchSemaphore(value: 0)
            Task.detached(priority: .userInitiated) {
                do { try await prepare(directX) } catch {
                    AppLog.record("[auto-dll] \(directX.title): download failed: \(error.localizedDescription)")
                }
                done.signal()
            }
            _ = done.wait(timeout: .now() + 180)
        }
        guard isCached(directX) else {
            prefetch(directX)
            return "\(program): Microsoft's DirectX runtime is still downloading; Wine's XACT is used this time"
        }
        let fm = FileManager.default
        // Not in syswow64 itself: Madeira links Wine's builtins over that folder at every
        // session start. The folder below is linked over them afterwards (iDeck's patch of
        // WineProcessBridge.m, ideck-vcruntime-wow64.patch).
        let system = nativeXACTFolder
        try? fm.removeItem(at: system)
        try? fm.createDirectory(at: system, withIntermediateDirectories: true)
        var placed: [String] = []
        var why: [String] = []
        for module in nativeXACTModules {
            let source = cacheFolder(directX, machine: 0x014C).appendingPathComponent(module + ".dll")
            let target = system.appendingPathComponent(module + ".dll")
            guard fm.fileExists(atPath: source.path) else { why.append("\(module): not in the cache"); continue }
            guard isValidDLL(source, machine: 0x014C) else { why.append("\(module): cached file is not a valid x86 DLL"); continue }
            if let a = try? Data(contentsOf: source), let b = try? Data(contentsOf: target), a == b {
                placed.append(module)
                continue
            }
            try? fm.removeItem(at: target)
            do {
                try fm.copyItem(at: source, to: target)
                placed.append(module)
            } catch {
                why.append("\(module): copy failed (\(error.localizedDescription))")
            }
        }
        if !why.isEmpty { AppLog.record("[xact] \(program): " + why.joined(separator: "; ")) }
        guard !placed.isEmpty else { return "\(program): Microsoft's XACT could not be placed (" + (why.first ?? "no module") + ")" }
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else {
            return "\(program): Microsoft's XACT placed, but a Windows session is running; Wine prefers it from the next start"
        }
        let key = "Software\\Wine\\AppDefaults\\" + program + "\\DllOverrides"
        let values = placed.map { SteamInstallValue(hive: .user, key: key, name: $0, data: .string("native,builtin"), followsInstall: true) }
        do { _ = try EARegistry.write(values, prefix: prefix) } catch {
            return "\(program): Microsoft's XACT placed, but its DLL overrides were not written (\(error.localizedDescription))"
        }
        return "\(program): Microsoft's \(placed.joined(separator: ", ")) in use (Wine's XACT left the sound silent)"
    }
}
