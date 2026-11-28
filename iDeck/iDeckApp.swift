import SwiftUI
import SQLite3

@main
struct iDeckApp: App {
    @UIApplicationDelegateAdaptor(IDeckAppDelegate.self) private var appDelegate
    @StateObject private var coordinator = SystemCoordinator()

    init() {
        ISOStamp.warmUp()
        // No shared URL cache: every response through URLSession.shared and the
        // default configurations was kept in RAM and in CFNetwork's Cache.db
        // (sqlite). Downloads write to disk themselves, and artwork has its own cache.
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, directory: nil)
        // SQLite's page caches are process-wide: DXMT's shader cache and the system
        // frameworks share them. A 32 MB soft limit makes SQLite reuse pages
        // instead of growing with every database it opens.
        sqlite3_soft_heap_limit64(32 << 20)
        // Take the executable window [0x140000000,+128MB) now if Madeira's image-load
        // constructor did not: downloads before the first game let malloc grow into it.
        StikJITHelper.holdExecutableWindowAtLaunch()
        // As MadeiraApp.init: host pads as Windows.Gaming.Input gamepads, and no
        // Metal HUD insights; madeira.cfg values exported later win.
        setenv("MTL_HUD_INSIGHTS_ENABLED", "0", 0)
        setenv("MADEIRA_WGI_HOST_PADS", "1", 0)
        // MP4/MOV video (Media Foundation's source on winegstreamer: FFmpeg,
        // VideoToolbox) for 64-bit games too; Madeira gives them only WMA by
        // default, so a game's intro videos failed (0xc00d36bb).
        // madeira.cfg env.MADEIRA_WG_64BIT = 0 turns it off again.
        setenv("MADEIRA_WG_64BIT", "1", 0)
        // A previous install without a matching normal exit might indicate
        // an OS termination, force quit, restart or power interruption.
        // Report the interruption, never assume Jetsam or discard game files.
        let diagnostics = UserDefaults.standard
        FullCodeChecksAuto.checkAfterAppRestart(sessionWasRunning: SystemCoordinator.SessionOutcome.isRunning)
        MemoryGuard.checkAfterAppRestart(sessionWasRunning: SystemCoordinator.SessionOutcome.isRunning)
        SystemCoordinator.SessionOutcome.noteAppRestart()
        SystemCoordinator.noteFreshInstanceAfterRelaunch()
        if let inFlight = diagnostics.string(forKey: "diagnostics.installInFlight"), !inFlight.isEmpty {
            AppLog.record("[startup] warning: previous Steam installation did not finish normally: \(inFlight); cause undetermined")
            diagnostics.removeObject(forKey: "diagnostics.installInFlight")
        }
        // The prefix is Documents/wine (Madeira's); earlier builds' moves first.
        MadeiraDock.linkPrefix()
        JITPoolList.ensureFile()
        // iOS crash reports (MetricKit) for wineserver and loader crashes in-process.
        IOSCrashDiagnostics.shared.start()
        GameOrientationLock.install()
        NSLog("[iDeck startup] SwiftUI App initialized without native runtime setup")
    }

    var body: some Scene {
        WindowGroup {
            MainView(coordinator: coordinator)
                .preferredColorScheme(.dark)
                // Remembered for launches prepared off the main thread (MetalFX size).
                .onAppear { WindowsEnvironment.readScreenPixels() }
                // Store sign-ins happen in Safari; EA's end-of-login address comes back here.
                .onOpenURL { url in _ = EALibrary.handleSignInRedirect(url) }
        }
    }
}

/// The orientations iDeck allows: every one in the library, landscape only while a game
/// runs (3.1).
final class IDeckAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        GameOrientationLock.landscapeOnly ? .landscape : .all
    }
}

/// While a game is launching or running the screen stays in landscape: the game,
/// Wine's windows and iDeck's overlays are laid out for one shape, with no rotation
/// to follow mid-game. The library turns freely again once the session ends.
@MainActor
enum GameOrientationLock {
    static var landscapeOnly = false

    nonisolated static func install() {
        SessionLifecycle.shared.observe { _, next in
            let lock = next == .launching || next == .running || next == .closing
            DispatchQueue.main.async { MainActor.assumeIsolated { set(lock) } }
        }
    }

    static func set(_ lock: Bool) {
        guard lock != landscapeOnly else { return }
        landscapeOnly = lock
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if lock {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
                    AppLog.record("[orientation] landscape not applied: \(error.localizedDescription)")
                }
            }
        }
        AppLog.record(lock ? "[orientation] game session: landscape only" : "[orientation] library: every orientation")
    }
}

