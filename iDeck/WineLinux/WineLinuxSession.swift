// SPDX-License-Identifier: GPL-3.0-only
// Starts a game on the Wine Linux engine. Ported to iDeck from Madeira's ObeliskLinux.swift
// (Wine Linux engine by @twentyrru, on Zagrios's Obelisk and Voile).
// One engine per app process: after a Linux game iDeck has to be closed and opened again.

import SwiftUI
import UIKit
import QuartzCore

struct WineLinuxGame: Sendable {
    /// Stable name of the game's Linux prefix.
    let key: String
    let title: String
    /// The game's folder, mounted read-only at /opt/game.
    let folder: URL
    /// The program inside that folder, with "/" separators.
    let program: String
    let arguments: [String]

    /// The game's folder is the install folder, not only the program's: engines keep their
    /// data beside or above the program's folder.
    static func locate(_ executable: URL) -> (folder: URL, program: String) {
        let parts = executable.resolvingSymlinksInPath().pathComponents
        var cut = parts.count - 1
        if let drive = parts.lastIndex(of: "drive_c") {
            let inside = Array(parts[(drive + 1)...])
            if let common = inside.firstIndex(of: "common"), common + 2 < inside.count {
                cut = drive + 1 + common + 2
            } else if inside.count > 2, ["Program Files", "Program Files (x86)", "GOG Games", "Games", "Epic Games"].contains(inside[0]) {
                cut = drive + 3
            }
        }
        cut = min(cut, parts.count - 1)
        let folder = URL(fileURLWithPath: NSString.path(withComponents: Array(parts[..<cut])), isDirectory: true)
        return (folder, parts[cut...].joined(separator: "/"))
    }

    static func key(for id: String) -> String {
        // FNV-1a: the same game keeps its prefix from one start to the next.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in id.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(format: "game-%016llx", hash)
    }
}

@MainActor
final class WineLinuxSession: ObservableObject {
    static let shared = WineLinuxSession()

    /// Whether this IPA carries the engine (the Wine Linux variant).
    nonisolated static var bundled: Bool {
        WineLinuxCore.framework("ObeliskCore") != nil && WineLinuxCore.framework("DXMTNative") != nil
    }

    @Published private(set) var status = ""
    @Published private(set) var running = false
    private weak var screen: UIViewController?
    /// Set by the first start: no other engine can run in this process afterwards.
    nonisolated(unsafe) static var used = false
    private(set) var title = ""
    let desktopSize = CGSize(width: 1280, height: 720)

    private(set) var core: WineLinuxCore?
    private var input: WineLinuxInput?
    private var stopFile: URL?

    private static let jitPoolBytes = 768 << 20
    private static let codeCacheBytes = 192 << 20

    /// Why this program cannot start on Wine Linux, or nil.
    func blockReason(executable: URL) -> String? {
        if !Self.bundled { return "This IPA has no Wine Linux engine. Install the iDeck Wine Linux IPA." }
        if Self.used { return "Close iDeck and open it again before starting another game." }
        if !WineLinuxRuntimeModel.isInstalled { return "Install Wine Linux first, in Settings › System." }
        if WindowsEnvironment.sessionsThisRun > 0 || StikJITHelper.poolTaken || ideck_wineprocess_running() || ideck_wineserver_running() {
            return "Close iDeck and open it again: Wine has already run since iDeck was opened."
        }
        // PE32 programs need WoW64, which this engine's Wine does not have.
        if WindowsEnvironment.isPE32WindowsExecutable(executable) { return "Wine Linux runs 64-bit games only." }
        return nil
    }

    /// Call on the main thread, with JIT validated.
    func start(_ game: WineLinuxGame) -> String? {
        let loaded: WineLinuxCore
        do { loaded = try WineLinuxCore() } catch { return error.localizedDescription }
        guard let renderer = WineLinuxCore.framework("DXMTNative") else { return "DXMTNative.framework is missing from this IPA." }
        core = loaded
        Self.used = true
        running = true
        title = game.title
        status = "Preparing \(game.title)…"
        do {
            guard loaded.hostMode() == 0 else { throw WineLinuxCore.Failure(message: "The Linux controller server is already in use.") }
            let sockets = try Self.socketDirectory()
            var code = sockets.withCString { loaded.displayStart($0, Int32(desktopSize.width), Int32(desktopSize.height)) }
            guard code == 0 else { throw WineLinuxCore.Failure(message: "The Linux window server failed to start (\(code)).") }
            loaded.metalCountersInstall()
            code = sockets.withCString { folder in renderer.path.withCString { loaded.renderStart(folder, $0) } }
            guard code == 0 else { throw WineLinuxCore.Failure(message: "The Linux renderer failed to start (\(code)).") }
            code = sockets.withCString { loaded.inputStart($0) }
            guard code == 0 else { throw WineLinuxCore.Failure(message: "The Linux controller server failed to start (\(code)).") }
            input = WineLinuxInput(core: loaded, desktop: desktopSize)
            input?.start()
            presentGame()
            GameOrientationLock.nativeCoreActive = true
            GameOrientationLock.refresh()
            UIApplication.shared.isIdleTimerDisabled = true
            stopFile = WineLinuxFiles.home(game.key).appendingPathComponent(".obelisk-stop")
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try Self.launch(game, core: loaded, sockets: sockets)
                } catch {
                    let message = error.localizedDescription
                    DispatchQueue.main.async { MainActor.assumeIsolated { WineLinuxSession.shared.failed(message) } }
                }
            }
        } catch {
            running = false
            return error.localizedDescription + " Close iDeck and open it again."
        }
        return nil
    }

    /// The game screen is presented over whatever is showing (a game's page, the launch
    /// screen), once a screen that is closing has gone.
    private func presentGame() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.screen == nil else { return }
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first { $0.isKeyWindow }
            var top = window?.rootViewController
            while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
            let screen = UIHostingController(rootView: WineLinuxGameView())
            screen.modalPresentationStyle = .fullScreen
            top?.present(screen, animated: true)
            self.screen = screen
        }
    }

    func closeScreen() {
        screen?.dismiss(animated: true)
    }

    private static func socketDirectory() throws -> String {
        // A Unix socket path holds about 100 characters: the app's temporary folder is short enough.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wl", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return url.path
    }

    private nonisolated static func launch(_ game: WineLinuxGame, core: WineLinuxCore, sockets: String) throws {
        let prepared = try WineLinuxFiles.prepare(game)
        for path in [prepared.wine.path, prepared.home.path, game.folder.path, sockets]
        where path.contains(";") || path.contains("=") {
            throw WineLinuxCore.Failure(message: "A folder name has a character Wine Linux cannot mount: \(path)")
        }
        setenv("FEXDARWIN_BIND", "/opt/wine=\(prepared.wine.path):ro;/home/user=\(prepared.home.path);/opt/game=\(game.folder.path):ro;/run/obelisk=\(sockets)", 1)
        // The engine settings Madeira uses for games (ObeliskLinux.applyGameEnvironment).
        for (name, value) in [("LKD_SWAP_MIN_MB", "1"), ("LKD_RAM_BUDGET_MB", "4500"), ("OBH_RAM_BUDGET_MENU_MB", "0"),
                              ("OBH_JIT_PARK_FUTEX", "1"), ("OBH_CONTEXT_CAPS", "4"), ("OBH_GAME_GENERATION", "1"),
                              ("OBH_LOOKUP_VM_GB", "4"), ("OBH_FEX_CONFIG", "MULTIBLOCK=1"), ("OBH_MULTIBLOCK_GAME_ONLY", "1"),
                              ("OBH_SMC_GAME_NONE", "1"), ("OBH_JIT_PARK_LAZY", "1"), ("OBH_JIT_PARK_NTSYNC", "1"),
                              ("LKD_FS_CACHE", "1"), ("FEXDARWIN_ROOT_RO", "1"), ("FEXDARWIN_TRACE", "0")] {
            setenv(name, value, 1)
        }
        for name in ["OBH_PROFILE", "LKD_FS_STATS", "LKD_SWAP_DONOR", "OBH_NO_ARENA", "OBH_TRACE_SIGNALS", "FEXDARWIN_PROFILE"] {
            unsetenv(name)
        }

        guard let pool = StikJITHelper.allocatePool(poolSize: jitPoolBytes) else {
            throw WineLinuxCore.Failure(message: StikJITHelper.poolFailure ?? "The JIT pool could not be allocated.")
        }
        guard StikJITHelper.poolHole == nil, StikJITHelper.poolHole2 == nil else {
            throw WineLinuxCore.Failure(message: "Wine Linux needs one contiguous JIT pool.")
        }
        // Code does not run from a pool at or above 64 GB.
        guard UInt(bitPattern: pool.rx) < 0x10_0000_0000 else {
            throw WineLinuxCore.Failure(message: "The JIT pool landed too high in memory.")
        }
        var details = [CChar](repeating: 0, count: 1024)
        if let error = core.arena(pool.rx, pool.size, &details, details.count) {
            throw WineLinuxCore.Failure(message: String(cString: error) + ": " + String(cString: details))
        }
        StikJITHelper.detachDebugger()
        guard core.probe(pool.rx, pool.rw) == 42 else { throw WineLinuxCore.Failure(message: "The JIT test failed.") }
        core.setCodeCacheMax(codeCacheBytes)

        DispatchQueue.main.async {
            MainActor.assumeIsolated { WineLinuxSession.shared.status = "Starting \(game.title)…" }
        }
        let arguments = ["/bin/sh", "/home/user/.obelisk-launch", "/opt/game/" + game.program].map { strdup($0)! }
        defer { arguments.forEach { free($0) } }
        var argv: [UnsafePointer<CChar>?] = arguments.map { UnsafePointer($0) }
        argv.append(nil)
        let result = prepared.root.path.withCString { root in
            prepared.log.path.withCString { log in
                argv.withUnsafeBufferPointer { buffer in
                    core.run(root, log, buffer.baseAddress, Int32(swapMiB()), { _, status in
                        DispatchQueue.main.async { MainActor.assumeIsolated { WineLinuxSession.shared.finished(status) } }
                    }, nil)
                }
            }
        }
        guard result == 0 else { throw WineLinuxCore.Failure(message: "The Linux engine refused to start (\(result)).") }
    }

    /// The largest swap file the free space allows, with 4 GB left over.
    private nonisolated static func swapMiB() -> Int {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let free = (attributes?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        return [8, 4, 2].first { free >= Int64($0 + 4) << 30 }.map { $0 * 1024 } ?? 0
    }

    /// Asks the guest to stop Wine; if it has not ended 20 s later, iDeck closes itself.
    func requestStop() {
        guard running, let stopFile else { return }
        FileManager.default.createFile(atPath: stopFile.path, contents: nil)
        status = "Stopping \(title)…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            guard self.running else { return }
            AppLog.record("[wine-linux] the game did not stop in 20 s: closing iDeck")
            exit(0)
        }
    }

    private func end() {
        running = false
        input?.stop()
        input = nil
        GameOrientationLock.nativeCoreActive = false
        GameOrientationLock.refresh()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func failed(_ message: String) {
        AppLog.record("[wine-linux] start failed: \(message)")
        end()
        status = message + " Close iDeck and open it again."
    }

    private func finished(_ code: Int32) {
        AppLog.record("[wine-linux] \(title) ended with status \(code)")
        end()
        status = "\(title) ended (status \(code)). Close iDeck and open it again to play another game."
    }
}
