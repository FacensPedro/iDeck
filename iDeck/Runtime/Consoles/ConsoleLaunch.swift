// ConsoleLaunch.swift
// Xbox 360 games run natively, inside iDeck's process, without Wine, with XeniaCore and
// iDeck's JIT permission. (0.4.0: the original Xbox, DukeX's core, was removed.)

import Foundation
import Metal
import QuartzCore
import SwiftUI
import UIKit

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
