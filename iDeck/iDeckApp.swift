import SwiftUI
import SQLite3

@main
struct iDeckApp: App {
    @UIApplicationDelegateAdaptor(IDeckAppDelegate.self) private var appDelegate
    @StateObject private var coordinator = SystemCoordinator()

    init() {
        ISOStamp.warmUp()
        JITMethod.migrateStoredChoice()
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
        GraphicsConfig.applyPerformanceHUD()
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
        AutomaticCompatibilityFixes.forgetCodeCheckTrialsFromAudioCrash()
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
        SystemCoordinator.removeLegacyFailedWineLog()
        if JailbreakEnvironment.isJailbroken || JailbreakEnvironment.isTrollStore {
            AppLog.record("[jailbreak] \(JailbreakEnvironment.summary): StikDebug and GetMoreRam are not needed when the system grants them")
        }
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

/// iDeck turns with the device in the library, the stores and Settings; a game (a
/// Windows session, or a console core's window) is drawn for one shape, so it keeps
/// landscape while it launches, runs and closes.
final class IDeckAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        GameOrientationLock.mask
    }
}

@MainActor
enum GameOrientationLock {
    /// True while a console core owns the screen (set by the console launchers).
    nonisolated(unsafe) static var nativeCoreActive = false

    nonisolated static var gameActive: Bool {
        if nativeCoreActive { return true }
        switch SessionLifecycle.shared.state {
        case .launching, .running, .closing: return true
        default: return false
        }
    }

    /// Landscape during a game; otherwise every way up the device supports.
    nonisolated static var mask: UIInterfaceOrientationMask {
        if gameActive { return .landscape }
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    /// Applies the mask now: turns to landscape when a game starts, and lets the screen
    /// follow the device again when it ends. Also called once at launch.
    nonisolated static func refresh() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                for scene in scenes {
                    for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
                    if gameActive {
                        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
                            AppLog.record("[orientation] landscape not applied: \(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }

    /// Follows the session state: landscape for a game, free again afterwards.
    nonisolated static func install() {
        SessionLifecycle.shared.observe { _, _ in refresh() }
        refresh()
    }
}
