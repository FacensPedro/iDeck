// ConsoleLaunch.swift
// Console games run natively, inside iDeck's process, without Wine: original Xbox
// with DukeX's core, Xbox 360 with XeniaCore. Both use iDeck's JIT permission.

import Foundation
import Metal
import QuartzCore
import SwiftUI
import UIKit

enum ConsoleLaunch {
    enum Failure: LocalizedError {
        case missing(GameConsole, [ConsoleGames.SystemFile])
        var errorDescription: String? {
            switch self {
            case .missing(let console, let files):
                return tr("Add your %@'s system files first in Settings › Consoles › BIOS: %@.",
                          console.title, files.map { tr($0.title) }.joined(separator: ", "))
            }
        }
    }

    /// The system files the game needs, or why it cannot start yet.
    @MainActor
    static func check(_ console: GameConsole) throws {
        let missing = ConsoleGames.shared.missingFiles(console)
        guard !missing.isEmpty else { return }
        throw Failure.missing(console, missing)
    }
}

/// DukeX's emulation core (https://github.com/MaftyManicEMU/DukeX, xemu for iOS, GPL-2.0),
/// built as libxemu-ios-core.dylib (.github/workflows/dukex.yml). None of DukeX's app is
/// used: iDeck gives the core a Metal layer in its own window, with one button to leave.
/// 0.4.0: leaving a console game closes iDeck. The cores keep the process's main thread,
/// JIT region and address space, so returning to the library is not a clean state.
@MainActor
enum ConsoleCoreExit {
    /// `startedAt` is when the game started: a core that stops within seconds failed, and
    /// its message stays on screen instead.
    static func closeIDeck(after startedAt: Date, core: String) {
        guard Date().timeIntervalSince(startedAt) > 4 else {
            AppLog.record("[\(core)] the core stopped within 4 s: iDeck stays open to show why")
            return
        }
        AppLog.record("[\(core)] game closed: closing iDeck")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { exit(0) }
    }
}

/// An original Xbox disc image. xemu reads the plain game partition ("XISO", the XDVDFS
/// volume descriptor at 0x10000). A Redump dump has the 387 MB video partition in front
/// of it; the Xbox then shows its green "Your Xbox requires service" screen.
enum XboxDisc {
    private static let redumpOffset: UInt64 = 0x18300000
    private static let magic = Data("MICROSOFT*XBOX*MEDIA".utf8)

    enum Layout: String { case xiso, redump, unknown }

    static func layout(of url: URL) -> Layout {
        guard let file = try? FileHandle(forReadingFrom: url) else { return .unknown }
        defer { try? file.close() }
        func hasMagic(at offset: UInt64) -> Bool {
            guard (try? file.seek(toOffset: offset)) != nil,
                  let data = try? file.read(upToCount: magic.count) else { return false }
            return data == magic
        }
        if hasMagic(at: 0x10000) { return .xiso }
        if hasMagic(at: redumpOffset + 0x10000) { return .redump }
        return .unknown
    }

    /// The image the core can read: the file itself, or a copy of its game partition
    /// (made once, kept in the Xbox folder). nil when the copy failed.
    static func playableURL(for url: URL, progress: @escaping (Int) -> Void) -> URL? {
        let layout = layout(of: url)
        AppLog.record("[dukex] disc image \(url.lastPathComponent): \(layout.rawValue) layout")
        guard layout == .redump else { return url }
        let folder = ConsoleEmulator.of(.xbox).folder.appendingPathComponent("xiso", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".iso")
        let sourceSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { UInt64($0) } ?? 0
        let wanted = sourceSize > redumpOffset ? sourceSize - redumpOffset : 0
        let have = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { UInt64($0) } ?? 0
        if have == wanted, wanted > 0 { return target }
        FileManager.default.createFile(atPath: target.path, contents: nil)
        guard let input = try? FileHandle(forReadingFrom: url),
              let output = try? FileHandle(forWritingTo: target) else { return nil }
        defer { try? input.close(); try? output.close() }
        do {
            try input.seek(toOffset: redumpOffset)
            var done: UInt64 = 0
            var lastPercent = -1
            while let chunk = try input.read(upToCount: 8 << 20), !chunk.isEmpty {
                try output.write(contentsOf: chunk)
                done += UInt64(chunk.count)
                let percent = wanted > 0 ? Int(done * 100 / wanted) : 0
                if percent != lastPercent { lastPercent = percent; progress(percent) }
            }
        } catch {
            AppLog.record("[dukex] could not make the game partition copy: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: target)
            return nil
        }
        AppLog.record("[dukex] Redump image: game partition copied to \(target.lastPathComponent)")
        return target
    }
}

enum DukeXCore {
    private typealias Main = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
    private typealias SetLayer = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias Shutdown = @convention(c) () -> Void

    static var path: String { Bundle.main.bundlePath + "/Frameworks/libxemu-ios-core.dylib" }
    static var available: Bool { FileManager.default.fileExists(atPath: path) }
    static var folder: URL { ConsoleEmulator.of(.xbox).folder }

    /// The core (QEMU) can start only once in a process.
    @MainActor private static var started = false
    /// Called on the main thread when the core returns, with its exit status.
    @MainActor static var onExit: ((Int32) -> Void)?

    /// Starts the game; nil when it is starting, else why not.
    @MainActor
    static func start(_ game: URL) -> String? {
        guard SystemCoordinator.nativeCoreCanStart() else {
            AppLog.record("[dukex] launch refused: no JIT debugger attached")
            return tr("Enable JIT for iDeck and try again.")
        }
        guard !started else { return tr("To play another original Xbox game, close iDeck completely and open it again.") }
        // The Wine JIT pool made when iDeck opened (560 MB counted against iOS's memory
        // limit) is of no use to a native core; hand it back before the core allocates.
        // 3.4: also the placeholders made at launch (the Windows runtime's executable
        // window and early window), as for the Xbox 360 core: the core maps its own JIT
        // region and translation cache and can stop on the logo when the address space
        // below 8 GB is still held.
        let freed = StikJITHelper.releaseLaunchReservationsForNativeCore()
        if freed > 0 { AppLog.record("[dukex] released \(freed) MB of launch reservations before the core loads") }
        if let pool = MadeiraWinePool.release() {
            AppLog.record("[dukex] released the \(pool) MB Wine JIT pool before the core loads")
        }
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown"
            AppLog.record("[dukex] the core could not be loaded: \(reason)")
            return reason
        }
        guard let mainSymbol = dlsym(handle, "xemu_ios_main"),
              let layerSymbol = dlsym(handle, "xemu_ios_set_external_metal_layer"),
              let shutdownSymbol = dlsym(handle, "xemu_ios_request_shutdown") else {
            return "DukeX core symbols are missing"
        }
        let main = unsafeBitCast(mainSymbol, to: Main.self)
        let setLayer = unsafeBitCast(layerSymbol, to: SetLayer.self)
        let shutdown = unsafeBitCast(shutdownSymbol, to: Shutdown.self)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return "No window to draw in"
        }
        let universalJIT = isDebuggerAttached()
        let config = folder.appendingPathComponent("dukex.toml")
        do {
            try writeConfig(config, game: game)
        } catch {
            return error.localizedDescription
        }
        configureEnvironment(universalJIT: universalJIT)
        var accel = "tcg,thread=single,tb-size=64"
        if !universalJIT { accel += ",split-wx=on" }
        let arguments = ["xemu-ios", "-accel", accel, "-config_path", config.path]
        let screen = DukeXScreen(scene: scene) { shutdown() }
        setLayer(screen.layerPointer)
        started = true
        GraphicsConfig.applyPerformanceHUD()
        GameOrientationLock.nativeCoreActive = true
        GameOrientationLock.refresh()
        AppLog.record("[dukex] starting \(game.lastPathComponent), universal JIT \(universalJIT)")
        // 3.4: a game that stays on the logo leaves nothing in the app log (the core keeps
        // running), so what the core has printed so far is copied after 20 and 60 seconds.
        for delay in [20.0, 75.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard GameOrientationLock.nativeCoreActive else { return }
                AppLog.record("[dukex] still running after \(Int(delay)) s")
                recordLog()
            }
        }
        // Not a block on the main dispatch queue: the core keeps the main thread for the
        // whole game and runs the run loop itself, which must still drain that queue.
        let launched = Date()
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                let status = run(main, arguments: arguments)
                setLayer(nil)
                screen.close()
                recordLog()
                AppLog.record("[dukex] core returned \(status)")
                GameOrientationLock.nativeCoreActive = false
                GameOrientationLock.refresh()
                onExit?(status)
                if status == 0 { ConsoleCoreExit.closeIDeck(after: launched, core: "dukex") }
            }
        }
        return nil
    }

    /// Runs the core with its output in dukex.log, then gives iDeck its own output and
    /// signal handlers back (the core installs its own).
    @MainActor
    private static func run(_ main: Main, arguments: [String]) -> Int32 {
        let signals = [SIGABRT, SIGSEGV, SIGILL, SIGFPE, SIGBUS, SIGTRAP]
        let handlers = signals.map { number -> sigaction in
            var old = sigaction()
            sigaction(number, nil, &old)
            return old
        }
        fflush(stdout)
        fflush(stderr)
        let output = dup(STDOUT_FILENO), errors = dup(STDERR_FILENO)
        let log = open(logURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if log >= 0 {
            dup2(log, STDOUT_FILENO)
            dup2(log, STDERR_FILENO)
            close(log)
        }
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        let status = argv.withUnsafeMutableBufferPointer { main(Int32(arguments.count), $0.baseAddress) }
        fflush(stdout)
        fflush(stderr)
        if output >= 0 { dup2(output, STDOUT_FILENO); close(output) }
        if errors >= 0 { dup2(errors, STDERR_FILENO); close(errors) }
        for (number, handler) in zip(signals, handlers) {
            var old = handler
            sigaction(number, &old, nil)
        }
        return status
    }

    static var logURL: URL { folder.appendingPathComponent("dukex.log") }

    private static func recordLog() {
        guard let data = try? Data(contentsOf: logURL) else { return }
        // 3.4: the start of the log too (JIT and boot lines come first; the last 150 lines
        // alone began after them), and its size, to tell a silent core from a busy one.
        let all = String(decoding: data.prefix(256 * 1024), as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
        let head = all.filter { !$0.hasPrefix("\t") && !$0.hasPrefix("VK_") }.prefix(60)
        AppLog.record("[emulator-log] dukex.log is \(data.count) bytes; its first \(head.count) lines (extension lists left out):")
        for line in head { AppLog.record("[emulator-log] " + line.prefix(300)) }
        let lines = String(decoding: data.suffix(48 * 1024), as: UTF8.self).split(separator: "\n").suffix(100)
        AppLog.record("[emulator-log] dukex.log, last \(lines.count) lines:")
        for line in lines { AppLog.record("[emulator-log] " + line.prefix(400)) }
    }

    private static func writeConfig(_ url: URL, game: URL) throws {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let eeprom = folder.appendingPathComponent("system/eeprom.bin")
        let eepromLine = FileManager.default.fileExists(atPath: eeprom.path)
            ? "eeprom_path = \(quoted(eeprom.path))\n        " : ""
        let toml = """
        [general]
        show_welcome = false
        skip_boot_anim = false

        [display]
        renderer = "VULKAN"

        [display.ui]
        show_menubar = false
        hide_cursor = true

        [perf]
        cache_shaders = true

        [input]
        auto_bind = true
        background_input_capture = true

        [sys]
        mem_limit = "64"
        avpack = "hdtv"

        [sys.files]
        bootrom_path = \(quoted(ConsoleGames.SystemFile.bootROM.url.path))
        flashrom_path = \(quoted(ConsoleGames.SystemFile.flash.url.path))
        hdd_path = \(quoted(ConsoleGames.SystemFile.hardDisk.url.path))
        \(eepromLine)        dvd_path = \(quoted(game.path))

        """
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try toml.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The core's settings, as DukeX's app sets them for its Metal presenter.
    private static func configureEnvironment(universalJIT: Bool) {
        let shaders = folder.appendingPathComponent("shaders", isDirectory: true)
        try? FileManager.default.createDirectory(at: shaders, withIntermediateDirectories: true)
        let values = [
            "XEMU_IOS_JIT_MODE": universalJIT ? "universal-js" : "wx-reprotection",
            "XEMU_IOS_UNIVERSAL_JIT": universalJIT ? "1" : "0",
            "XEMU_IOS_VK_SWAPCHAIN": "1",
            "XEMU_IOS_NATIVE_METAL_PRESENTER": "1",
            "XEMU_IOS_PRESENTER_ASPECT": "auto",
            "XEMU_IOS_PRESENTER_LINEAR_FILTER": "1",
            "XEMU_IOS_PRESENTER_FLIP_X": "0",
            "XEMU_IOS_PRESENTER_FLIP_Y": "1",
            "XEMU_IOS_VK_PRESENT_FPS": "60",
            "XEMU_IOS_VK_PRESENT_MODE": "fifo",
            "XEMU_IOS_DISPLAY_SYNC": "1",
            "XEMU_IOS_NOMINAL_FPS": "60",
            "XEMU_IOS_DEPTH_CLAMP": "1",
            "XEMU_IOS_DISABLE_SHADER_DEPTH": "1",
            "XEMU_IOS_FALLBACK_GENERATION_FILTER": "1",
            "XEMU_IOS_SKIP_GL_FINISH": "1",
            "XEMU_IOS_TCG_WATCHDOG": "off",
            "XEMU_IOS_COROUTINE_PRIME_COUNT": "640",
            // A file, not the folder: the core reads and writes the cache there ("Is a directory" before).
            "XEMU_IOS_VK_PIPELINE_CACHE_PATH": shaders.appendingPathComponent("xbox-vulkan-pipeline.bin").path,
            "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS": "0",
        ]
        for (name, value) in values { setenv(name, value, 1) }
        // As DukeX's own app: the debugger detaches once the core's JIT region is prepared
        // (the core's default). Keeping it attached (3.4) sent every code copy through the
        // debugger, which leaves the guest on the Xbox logo. One core runs per process and
        // quitting it closes iDeck, so nothing else needs this attach.
        unsetenv("XEMU_IOS_UNIVERSAL_JIT_DETACH")
        for name in ["XEMU_IOS_TCG_MAX_INSNS", "XEMU_IOS_TCG_IRQ_INSNS", "XEMU_IOS_TCG_NOCHAIN", "XEMU_IOS_DIRECT_RWX_COPY"] {
            unsetenv(name)
        }
    }
}

private final class DukeXMetalView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal = layer as? CAMetalLayer else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
    }
}

/// The game's window: the picture, and a button that asks to leave the game.
@MainActor
private final class DukeXScreen {
    private final class Controller: UIViewController {
        let picture = DukeXMetalView()
        var leave: () -> Void = {}

        override var prefersStatusBarHidden: Bool { true }
        override var prefersHomeIndicatorAutoHidden: Bool { true }
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            picture.frame = view.bounds
            picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            (picture.layer as? CAMetalLayer)?.device = MTLCreateSystemDefaultDevice()
            view.addSubview(picture)
            let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in self?.confirmLeaving() })
            button.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
            button.tintColor = UIColor.white.withAlphaComponent(0.45)
            button.accessibilityLabel = tr("Exit game")
            button.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(button)
            NSLayoutConstraint.activate([
                button.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
                button.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 4),
                button.widthAnchor.constraint(equalToConstant: 44),
                button.heightAnchor.constraint(equalToConstant: 44),
            ])
        }

        private func confirmLeaving() {
            let alert = UIAlertController(title: tr("Exit game"), message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: tr("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: tr("Exit game"), style: .destructive) { [weak self] _ in self?.leave() })
            present(alert, animated: true)
        }
    }

    private let window: UIWindow
    private let controller = Controller()

    init(scene: UIWindowScene, leave: @escaping () -> Void) {
        window = UIWindow(windowScene: scene)
        // Above the window SDL, inside the core, opens for itself.
        window.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 10)
        controller.leave = leave
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        controller.view.layoutIfNeeded()
        controller.picture.layoutIfNeeded()
    }

    var layerPointer: UnsafeMutableRawPointer { Unmanaged.passUnretained(controller.picture.layer).toOpaque() }

    func close() {
        controller.dismiss(animated: false)
        window.isHidden = true
        window.rootViewController = nil
    }
}

/// iDeck's on-screen controller in a window of its own above Xenia's: touches that miss
/// a control pass through to the game.
@MainActor
enum XeniaPadWindow {
    private final class PassThroughWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard VirtualPadState.shared.contains(windowPoint: point) else { return nil }
            return super.hitTest(point, with: event)
        }
    }

    static func make() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return nil }
        let window = PassThroughWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 5)
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: VirtualXboxPad())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        return window
    }
}

/// 3.4: Xenia built into iDeck as XeniaCore.framework, from the XeniOS fork for iOS
/// (release "xenia-ideck", .github/workflows/xenia.yml). Xbox 360 games run with it natively. There is deliberately no Windows Xenia fallback under Wine.
enum XeniaCore {
    typealias StartFunction = @convention(c) (UnsafePointer<CChar>, (@convention(c) () -> Void)?) -> Int32

    static var path: String { Bundle.main.bundlePath + "/Frameworks/XeniaCore.framework/XeniaCore" }
    static var available: Bool { FileManager.default.fileExists(atPath: path) }

    nonisolated(unsafe) private static var handle: UnsafeMutableRawPointer?
    /// Called on the main thread when the game exits and Xenia's window hides.
    nonisolated(unsafe) static var onExit: (() -> Void)?
    @MainActor private static var padWindow: UIWindow?
    @MainActor private static var launchedAt = Date()
    @MainActor private static var padUse: (@convention(c) (Int32) -> Void)?

    /// Takes iDeck's pad off the screen when the game exits.
    @MainActor
    static func closePad() {
        VirtualPadState.shared.sink = nil
        VirtualPadState.shared.reset()
        padWindow?.isHidden = true
        padWindow = nil
        padUse?(0)
        padUse = nil
    }

    /// Starts the game; nil when it started, else why not.
    @MainActor
    static func start(_ game: URL) -> String? {
        guard SystemCoordinator.nativeCoreCanStart() else {
            AppLog.record("[xenia] launch refused: no JIT debugger attached")
            return "Xenia requires JIT to be enabled for iDeck. Enable JIT and try again."
        }
        GraphicsConfig.applyPerformanceHUD()
        GameOrientationLock.nativeCoreActive = true
        GameOrientationLock.refresh()
        var started = false
        defer { if !started { GameOrientationLock.nativeCoreActive = false; GameOrientationLock.refresh(); closePad() } }
        if handle == nil {
            // Loading the core makes it claim 512 MB below 8 GB for its JIT code.
            let freed = StikJITHelper.releaseLaunchReservationsForNativeCore()
            AppLog.record("[xenia] released \(freed) MB held below 8 GB for the core's JIT code")
            // The Wine JIT pool is prepared when iDeck opens with the debugger attached. It
            // sits in [4 GB, 8 GB) (e.g. 0x119aac000 +560 MB), exactly where the core
            // needs its own 512 MB, and no Windows session is running to use it.
            if let pool = MadeiraWinePool.release() {
                AppLog.record("[xenia] released the \(pool) MB Wine JIT pool so the core can take its JIT room")
            }
            let room = StikJITHelper.largestFreeRunBelow8GB()
            AppLog.record(String(format: "[xenia] largest free run in [4 GB, 8 GB): %d MB at 0x%llx (the core needs 512 MB)", room.mb, room.base))
            // No run of 512 MB at all: the core cannot succeed wherever it asks.
            // (A run that is not on a 256 MB step may still work: the kernel then picks
            // the address itself, so this only logs it.)
            AppLog.record("[xenia] a 512 MB block on the core's 256 MB steps: \(StikJITHelper.coreRoomBelow8GB() ? "yes" : "no")")
            if room.mb < 512 {
                AppLog.record("[xenia] no 512 MB run is free in [4 GB, 8 GB): the core would stop with its \"no room for JIT memory\" alert")
                return "JIT is on, but iDeck's memory below 8 GB has no free 512 MB block left for Xbox 360 games. Close iDeck completely, open it again and start the Xbox 360 game before any Windows game."
            }
            handle = dlopen(path, RTLD_NOW | RTLD_LOCAL)
        }
        guard let handle else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown"
            AppLog.record("[xenia] XeniaCore could not be loaded: \(reason)")
            return reason
        }
        guard let symbol = dlsym(handle, "xenia_embed_start") else { return "xenia_embed_start missing" }
        let start = unsafeBitCast(symbol, to: StartFunction.self)
        // 3.4: iDeck's own on-screen controller instead of XeniOS's overlay, when this
        // build of the core has the hook (patches/xenia/xenia-ideck-pad.patch) and no
        // hardware controller is connected.
        if let useSymbol = dlsym(handle, "xenia_embed_use_external_pad"),
           let setSymbol = dlsym(handle, "xenia_embed_set_pad") {
            typealias Use = @convention(c) (Int32) -> Void
            typealias SetPad = @convention(c) (UInt16, Int16, Int16, Int16, Int16, UInt8, UInt8) -> Void
            let use = unsafeBitCast(useSymbol, to: Use.self)
            let setPad = unsafeBitCast(setSymbol, to: SetPad.self)
            use(1)
            VirtualPadState.shared.reset()
            VirtualPadState.shared.sink = { setPad($0, $1, $2, $3, $4, $5, $6) }
            padWindow = XeniaPadWindow.make()
            padUse = use
        } else {
            AppLog.record("[xenia] this core has no external pad hook: XeniOS's own touch controls stay")
        }
        launchedAt = Date()
        let result = game.path.withCString {
            start($0, { DispatchQueue.main.async {
                GameOrientationLock.nativeCoreActive = false
                GameOrientationLock.refresh()
                XeniaCore.closePad()
                XeniaCore.onExit?()
                MainActor.assumeIsolated { ConsoleCoreExit.closeIDeck(after: XeniaCore.launchedAt, core: "xenia") }
            } })
        }
        started = result == 0
        AppLog.record("[xenia] \(game.lastPathComponent): Xenia start returned \(result)")
        return result == 0 ? nil : "Xenia could not start (\(result))"
    }
}
