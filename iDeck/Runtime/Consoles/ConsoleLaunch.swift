// ConsoleLaunch.swift
// Original Xbox runs through xemu under Wine. Xbox 360 runs only through the
// native XeniOSCore framework and uses iDeck's process-level JIT permission.

import Foundation

enum ConsoleLaunch {
    enum Failure: LocalizedError {
        case missing(GameConsole, [ConsoleGames.SystemFile])
        case xemuGeometryShaders
        var errorDescription: String? {
            switch self {
            case .xemuGeometryShaders:
                return tr("xemu needs geometry shaders to draw the Xbox's graphics, and the GPU on iOS (Metal, through MoltenVK) does not have them: xemu stops on its first shader with OpenGL and with Vulkan alike. Original Xbox games cannot run with this version of xemu.")
            case .missing(let console, let files):
                return tr("Add your %@'s system files first in Settings › Consoles › BIOS: %@.",
                          console.title, files.map { tr($0.title) }.joined(separator: ", "))
            }
        }
    }

    /// 3.4: set once xemu stopped for want of geometry shaders on this device; tried again
    /// after 30 days, as with Xenia.
    static let xemuRefusedKey = "consoles.xemuGeometryShaders.v2"

    /// Whether xemu's log says it stopped on a geometry shader the GPU cannot run (its
    /// OpenGL renderer probes one at start even when Vulkan is chosen, and the Vulkan
    /// renderer needs them too; MoltenVK has none).
    nonisolated static func xemuLacksGeometryShaders() -> Bool {
        let log = ConsoleEmulator.of(.xbox).folder.appendingPathComponent("xemu.log")
        guard let data = try? Data(contentsOf: log) else { return false }
        let text = String(decoding: data.suffix(64 * 1024), as: UTF8.self)
        return text.contains("GL_MAX_GEOMETRY_OUTPUT_VERTICES")
    }

    /// The system files the game needs, or why it cannot start yet.
    @MainActor
    static func check(_ console: GameConsole) throws {
        if console == .xbox, let refused = UserDefaults.standard.object(forKey: xemuRefusedKey) as? Date,
           Date().timeIntervalSince(refused) < 30 * 86_400 { throw Failure.xemuGeometryShaders }
        let missing = ConsoleGames.shared.missingFiles(console)
        guard !missing.isEmpty else { return }
        throw Failure.missing(console, missing)
    }

    /// The emulator folder of the console game started last, for its log at the session's end.
    nonisolated(unsafe) static var lastEmulatorFolder: URL?

    /// When an xemu session ends, its log is copied into iDeck's diagnostics.
    nonisolated static func install() {
        SessionLifecycle.shared.observe { _, next in
            guard next == .idle || next == .failed, let folder = lastEmulatorFolder else { return }
            lastEmulatorFolder = nil
            recordEmulatorLog(folder)
        }
    }

    nonisolated static func recordEmulatorLog(_ folder: URL) {
        let names = ["xemu.log"]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in walker {
            if walker.level > 3 { walker.skipDescendants(); continue }
            guard names.contains(where: { url.lastPathComponent.caseInsensitiveCompare($0) == .orderedSame }),
                  let data = try? Data(contentsOf: url) else { continue }
            let text = String(decoding: data.suffix(48 * 1024), as: UTF8.self)
            let lines = text.split(separator: "\n").suffix(150)
            AppLog.record("[emulator-log] \(url.lastPathComponent), last \(lines.count) lines:")
            for line in lines { AppLog.record("[emulator-log] " + line.prefix(400)) }
        }
    }

    /// Writes the emulator's settings beside `exe` and returns its command line.
    static func prepare(_ game: ConsoleGame, exe: URL) -> String {
        let folder = exe.deletingLastPathComponent()
        lastEmulatorFolder = folder
        let path = game.windowsPath
        switch game.console {
        case .xbox:
            return "-dvd_path \"\(path)\""
        case .xbox360:
            touch(folder.appendingPathComponent("portable.txt"))
            return "\"\(path)\""
        }
    }

    private static func touch(_ file: URL) {
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        FileManager.default.createFile(atPath: file.path, contents: Data())
    }
}

/// 3.4: XeniOS (Xenia for iOS) built into iDeck as XeniOSCore.framework (release
/// "xenios-ideck", .github/workflows/xenios.yml). Xbox 360 games run with it natively,
/// as in the XeniOS app. There is deliberately no Windows Xenia fallback under Wine.
enum XeniOSCore {
    typealias StartFunction = @convention(c) (UnsafePointer<CChar>, (@convention(c) () -> Void)?) -> Int32

    static var path: String { Bundle.main.bundlePath + "/Frameworks/XeniOSCore.framework/XeniOSCore" }
    static var available: Bool { FileManager.default.fileExists(atPath: path) }

    nonisolated(unsafe) private static var handle: UnsafeMutableRawPointer?
    /// Called on the main thread when the game exits and XeniOS's window hides.
    nonisolated(unsafe) static var onExit: (() -> Void)?

    /// Starts the game; nil when it started, else why not.
    @MainActor
    static func start(_ game: URL) -> String? {
        guard ideck_process_has_jit_permission() || JailbreakEnvironment.providesJIT else {
            AppLog.record("[xenios] launch refused: iDeck process has no JIT permission")
            return "XeniOS requires JIT to be enabled for iDeck. Enable JIT and try again."
        }
        if handle == nil { handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) }
        guard let handle else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown"
            AppLog.record("[xenios] XeniOSCore could not be loaded: \(reason)")
            return reason
        }
        guard let symbol = dlsym(handle, "xenios_embed_start") else { return "xenios_embed_start missing" }
        let start = unsafeBitCast(symbol, to: StartFunction.self)
        let result = game.path.withCString { start($0, { DispatchQueue.main.async { XeniOSCore.onExit?() } }) }
        AppLog.record("[xenios] \(game.lastPathComponent): XeniOS start returned \(result)")
        return result == 0 ? nil : "XeniOS could not start (\(result))"
    }
}
