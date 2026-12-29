import Foundation
import Combine
import UIKit
import ImageIO

struct WindowsGameRuntimeSettings: Codable, Equatable {
    var wineBuildID: String = "bundled"
    var fexOptions: [String: String] = [:]
    var dllOverrides: [String: String] = [:]
    var additionalLibraries: [String] = []
    var memoryLimitMiB: Int = 0
    var detectedArchitecture: String = "unknown"
    var detectedGraphicsAPIs: [String] = []
    var detectedDirectX: String = "automatic"
    var selectedGraphicsBackend: String = "automatic"
    var missingDependencies: [String] = []
    var graphicsBackendPreference: String = "Automatic"
    static let graphicsBackendChoices = ["Automatic", "DXMT", "WineD3D", "Madeira D3D12", "VKD3D-Proton"]
    static func detectionKey(_ field: String, profileID: String) -> String {
        "windows.runtime.detected.\(field)." + profileID
    }

    private enum CodingKeys: String, CodingKey {
        case wineBuildID, fexOptions, dllOverrides, additionalLibraries, memoryLimitMiB
        case detectedArchitecture, detectedGraphicsAPIs, detectedDirectX, selectedGraphicsBackend, missingDependencies
        case graphicsBackendPreference
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wineBuildID = (try? values.decode(String.self, forKey: .wineBuildID)) ?? "bundled"
        fexOptions = (try? values.decode([String: String].self, forKey: .fexOptions)) ?? [:]
        dllOverrides = (try? values.decode([String: String].self, forKey: .dllOverrides)) ?? [:]
        additionalLibraries = (try? values.decode([String].self, forKey: .additionalLibraries)) ?? []
        memoryLimitMiB = max(0, (try? values.decode(Int.self, forKey: .memoryLimitMiB)) ?? 0)
        detectedArchitecture = (try? values.decode(String.self, forKey: .detectedArchitecture)) ?? "unknown"
        detectedGraphicsAPIs = (try? values.decode([String].self, forKey: .detectedGraphicsAPIs)) ?? []
        detectedDirectX = (try? values.decode(String.self, forKey: .detectedDirectX)) ?? "automatic"
        selectedGraphicsBackend = (try? values.decode(String.self, forKey: .selectedGraphicsBackend)) ?? "automatic"
        missingDependencies = (try? values.decode([String].self, forKey: .missingDependencies)) ?? []
        let savedBackend = (try? values.decode(String.self, forKey: .graphicsBackendPreference)) ?? "Automatic"
        graphicsBackendPreference = Self.graphicsBackendChoices.contains(savedBackend) ? savedBackend : "Automatic"
    }

    private static let allowedFEXKeys: Set<String> = [
        "FEX_X87REDUCEDPRECISION", "FEX_SMCCHECKS",
        "MADEIRA_CPU_COUNT"
    ]

    var validatedFEXOptions: [String: String] {
        fexOptions.filter { key, value in
            guard Self.allowedFEXKeys.contains(key),
                  value.range(of: #"^[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil else { return false }
            switch key {
            case "MADEIRA_CPU_COUNT":
                guard let count = Int(value) else { return false }
                return (1..<64).contains(count)
            case "FEX_X87REDUCEDPRECISION", "FEX_SMCCHECKS":
                return value == "0" || value == "1"
            default:
                return false
            }
        }
    }

    var validatedDLLOverrides: [String: String] {
        dllOverrides.reduce(into: [:]) { result, item in
            let name = item.key.lowercased()
            let mode = item.value.lowercased()
            guard name.range(of: #"^[a-z0-9_.-]+$"#, options: .regularExpression) != nil,
                  ["native", "builtin", "native,builtin", "builtin,native"].contains(mode) else { return }
            result[name] = mode
        }
    }

    var fexOptionsText: String {
        get { fexOptions.keys.sorted().map { "\($0)=\(fexOptions[$0] ?? "")" }.joined(separator: "\n") }
        set { fexOptions = Self.parseAssignments(newValue) }
    }

    var dllOverridesText: String {
        get { dllOverrides.keys.sorted().map { "\($0)=\(dllOverrides[$0] ?? "")" }.joined(separator: "\n") }
        set { dllOverrides = Self.parseAssignments(newValue) }
    }

    private static func parseAssignments(_ text: String) -> [String: String] {
        Dictionary(text.split(whereSeparator: \.isNewline).compactMap { line -> (String, String)? in
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return (parts[0].trimmingCharacters(in: .whitespaces),
                    parts[1].trimmingCharacters(in: .whitespaces))
        }, uniquingKeysWith: { _, newest in newest })
    }
}

struct WindowsGameProfile: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var arguments: String = ""
    var resolution: String = "1280x720"
    /// 2 since 1280x720 became the default. Profiles saved before it still
    /// hold the old 960x540 default and are moved to 1280x720 once.
    var resolutionDefaults: Int = 2
    var surfaceScaling: String = "fit"
    /// Always "Automatic": Direct3D 11 and 12 are chosen per game at launch
    /// (WindowsEnvironment.prepareGraphicsAPI). Kept so saved profiles load.
    var graphicsAPI: String = "Automatic"

    /// Profiles from before the automatic choice may hold another value.
    static func normalizedGraphicsAPI(_ stored: String?) -> String { "Automatic" }
    var controllerAPI: String = "Automatic"
    /// "Automatic" (on when the x64 executable references vulkan-1.dll), "On" or "Off".
    var vulkanMode: String = "Automatic"
    /// "Automatic" (desktop OpenGL through Zink when bundled), "Desktop OpenGL" or "OpenGL ES".
    var openGLBackend: String = "Automatic"
    /// Direct3D 12 renderer: "Madeira D3D12" (Metal, default) or "VKD3D-Proton"
    /// (vkd3d-proton on Vulkan/MoltenVK, Madeira's `d3d12 = vkd3d`; x64 only).
    var d3d12Renderer: String = "Madeira D3D12"
    // Madeira's per-game choices (LibraryEntry, applied by applyEnvironment).
    /// "Reduced-precision x87": FEX_X87REDUCEDPRECISION.
    var reducedX87: Bool = false
    /// CPU cores the game sees (MADEIRA_CPU_COUNT); 0 = all.
    var cpuCount: Int = 0
    /// This game's Wine JIT pool in MB; 0 follows Settings.
    var jitPoolMiB: Int = 0
    static let jitPoolChoices = [0, 336, 448, 560, 624, 768]
    static let cpuCounts = [0, 2, 4, 6, 8]
    /// Direct3D 9 anisotropic filtering limit (DXMT_D9_ANISO_LIMIT); 0 = the game's.
    var anisotropyLimit: Int = 0
    static let anisotropyLimits = [0, 1, 2, 4, 8]
    /// MADEIRA_FRAMEGEN.
    var frameGeneration: Bool = false
    /// "Report an NVIDIA GPU": DXMT's vendor extension and monitor/mode table.
    var reportNVIDIA: Bool = false
    /// Fastsync for this game (with the Fastsync engine); off exports 0.
    var fastSync: Bool = true
    static let d3d12Renderers = ["Madeira D3D12", "VKD3D-Proton"]
    var metalFXEnabled: Bool = false
    /// MetalFX at its performance scale (the game renders at half the screen) instead
    /// of quality (two thirds).
    var metalFXPerformance: Bool = false

    /// One MetalFX setting for upscaling and frame generation (MADEIRA_FRAMEGEN).
    static let metalFXModes = ["Off", "Quality", "Performance", "Frame generation",
                               "Quality + frame generation", "Performance + frame generation"]
    /// Devices with 8 GB of RAM or more (6 GB models report under 7 GiB).
    static let metalFXAllowed = ProcessInfo.processInfo.physicalMemory > 7 << 30

    var metalFXMode: String {
        get {
            let scale = metalFXPerformance ? "Performance" : "Quality"
            switch (metalFXEnabled, frameGeneration) {
            case (false, false): return "Off"
            case (false, true): return "Frame generation"
            case (true, false): return scale
            case (true, true): return scale + " + frame generation"
            }
        }
        set {
            metalFXEnabled = newValue.hasPrefix("Quality") || newValue.hasPrefix("Performance")
            metalFXPerformance = newValue.hasPrefix("Performance")
            frameGeneration = newValue.lowercased().contains("frame generation")
        }
    }
    var fpsLimit: String = "30"
    /// The frame-rate limits a game can use; "Auto" lets Madeira's power
    /// governor move the cap between 60 and 20 fps.
    static let fpsLimits = ["Auto", "30", "40", "60", "Uncapped"]
    var avxEnabled: Bool = false
    var keepChildProcessesRunning: Bool = false
    /// Writes the recommended config lines of a recognised game at launch.
    var useRecommended: Bool = true
    /// Steam games: start through Valve's Windows client (Madeira Dock).
    var launchThroughSteam: Bool = false
    /// FEX code-change checks: "Automatic" (full for Unity/Mono games),
    /// "Fast" (page tracking) or "Compatible" (full, slower).
    var codeChecks: String = "Automatic"
    static let codeCheckModes = ["Automatic", "Fast", "Compatible"]
    var artworkFilename: String? = nil
    var updatedAt: Date = Date()
    var runtime: WindowsGameRuntimeSettings = WindowsGameRuntimeSettings()

    private enum CodingKeys: String, CodingKey {
        case id, title, arguments, resolution, surfaceScaling, graphicsAPI, controllerAPI, metalFXEnabled, fpsLimit, avxEnabled, keepChildProcessesRunning, artworkFilename, updatedAt, vulkanMode, openGLBackend, useRecommended, launchThroughSteam, codeChecks, d3d12Renderer, reducedX87, cpuCount, jitPoolMiB, anisotropyLimit, frameGeneration, metalFXPerformance, reportNVIDIA, fastSync, resolutionDefaults, runtime
    }

    static let vulkanModes = ["Automatic", "On", "Off"]
    static let openGLBackends = ["Automatic", "Desktop OpenGL", "OpenGL ES"]

    init(id: String, title: String, arguments: String = "", resolution: String = "1280x720", surfaceScaling: String = "fit", graphicsAPI: String = "Automatic", controllerAPI: String = "Automatic", metalFXEnabled: Bool = false, fpsLimit: String = "30", avxEnabled: Bool = false, keepChildProcessesRunning: Bool = false, artworkFilename: String? = nil, updatedAt: Date = Date(), vulkanMode: String = "Automatic", openGLBackend: String = "Automatic") {
        self.id = id
        self.title = title
        self.arguments = arguments
        self.resolution = resolution
        self.surfaceScaling = ["fit", "fill", "stretch", "aspect"].contains(surfaceScaling) ? surfaceScaling : "fit"
        self.graphicsAPI = graphicsAPI
        self.controllerAPI = controllerAPI
        self.metalFXEnabled = metalFXEnabled
        self.fpsLimit = fpsLimit
        self.avxEnabled = avxEnabled
        self.keepChildProcessesRunning = keepChildProcessesRunning
        self.artworkFilename = artworkFilename
        self.updatedAt = updatedAt
        self.vulkanMode = Self.vulkanModes.contains(vulkanMode) ? vulkanMode : "Automatic"
        self.openGLBackend = Self.openGLBackends.contains(openGLBackend) ? openGLBackend : "Automatic"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        arguments = try values.decodeIfPresent(String.self, forKey: .arguments) ?? ""
        let savedResolution = try values.decodeIfPresent(String.self, forKey: .resolution) ?? "1280x720"
        let savedDefaults = (try? values.decodeIfPresent(Int.self, forKey: .resolutionDefaults)) ?? nil
        resolution = savedDefaults == nil && savedResolution == "960x540" ? "1280x720" : savedResolution
        resolutionDefaults = 2
        surfaceScaling = {
            let saved = (try? values.decodeIfPresent(String.self, forKey: .surfaceScaling)) ?? "fit"
            return ["fit", "fill", "stretch", "aspect"].contains(saved) ? saved : "fit"
        }()
        graphicsAPI = Self.normalizedGraphicsAPI(try values.decodeIfPresent(String.self, forKey: .graphicsAPI))
        controllerAPI = try values.decodeIfPresent(String.self, forKey: .controllerAPI) ?? "Automatic"
        metalFXEnabled = try values.decodeIfPresent(Bool.self, forKey: .metalFXEnabled) ?? false
        fpsLimit = try values.decodeIfPresent(String.self, forKey: .fpsLimit) ?? "60"
        avxEnabled = try values.decodeIfPresent(Bool.self, forKey: .avxEnabled) ?? false
        keepChildProcessesRunning = try values.decodeIfPresent(Bool.self, forKey: .keepChildProcessesRunning) ?? false
        useRecommended = (try? values.decodeIfPresent(Bool.self, forKey: .useRecommended)) ?? true
        launchThroughSteam = (try? values.decodeIfPresent(Bool.self, forKey: .launchThroughSteam)) ?? false
        let savedChecks = (try? values.decodeIfPresent(String.self, forKey: .codeChecks)) ?? "Automatic"
        codeChecks = Self.codeCheckModes.contains(savedChecks) ? savedChecks : "Automatic"
        artworkFilename = try values.decodeIfPresent(String.self, forKey: .artworkFilename)
        updatedAt = try values.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        let savedVulkan = (try? values.decodeIfPresent(String.self, forKey: .vulkanMode)) ?? "Automatic"
        vulkanMode = Self.vulkanModes.contains(savedVulkan) ? savedVulkan : "Automatic"
        let savedGL = (try? values.decodeIfPresent(String.self, forKey: .openGLBackend)) ?? "Automatic"
        openGLBackend = Self.openGLBackends.contains(savedGL) ? savedGL : "Automatic"
        let savedD3D12 = (try? values.decodeIfPresent(String.self, forKey: .d3d12Renderer)) ?? "Madeira D3D12"
        d3d12Renderer = Self.d3d12Renderers.contains(savedD3D12) ? savedD3D12 : "Madeira D3D12"
        reducedX87 = (try? values.decodeIfPresent(Bool.self, forKey: .reducedX87)) ?? false
        let savedCPU = (try? values.decodeIfPresent(Int.self, forKey: .cpuCount)) ?? 0
        cpuCount = Self.cpuCounts.contains(savedCPU) ? savedCPU : 0
        let savedPool = (try? values.decodeIfPresent(Int.self, forKey: .jitPoolMiB)) ?? 0
        jitPoolMiB = Self.jitPoolChoices.contains(savedPool) ? savedPool : 0
        let savedAniso = (try? values.decodeIfPresent(Int.self, forKey: .anisotropyLimit)) ?? 0
        anisotropyLimit = Self.anisotropyLimits.contains(savedAniso) ? savedAniso : 0
        frameGeneration = (try? values.decodeIfPresent(Bool.self, forKey: .frameGeneration)) ?? false
        metalFXPerformance = (try? values.decodeIfPresent(Bool.self, forKey: .metalFXPerformance)) ?? false
        reportNVIDIA = (try? values.decodeIfPresent(Bool.self, forKey: .reportNVIDIA)) ?? false
        fastSync = (try? values.decodeIfPresent(Bool.self, forKey: .fastSync)) ?? true
        runtime = (try? values.decodeIfPresent(WindowsGameRuntimeSettings.self, forKey: .runtime)) ?? WindowsGameRuntimeSettings()
    }
}

@MainActor
final class WindowsLibraryStore: ObservableObject {
    @Published private(set) var executableURLs: [URL] = []
    @Published private(set) var profiles: [String: WindowsGameProfile] = [:]
    /// Installed program path (lowercased) -> the name of the shortcut its installer created.
    @Published private(set) var shortcutNames: [String: String] = [:]
    /// Programs whose icon was already looked for, so a refresh does not read them again.
    private var iconLookups: Set<String> = []

    private let fileManager = FileManager.default

    private var profileURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iDeck-game-profiles.json")
    }

    /// Posted after any store saves a profile, so other stores reload it.
    static let profilesChanged = Notification.Name("WindowsLibraryStore.profilesChanged")
    private var observer: NSObjectProtocol?

    init() {
        loadProfiles()
        observer = NotificationCenter.default.addObserver(
            forName: Self.profilesChanged, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, note.object as AnyObject? !== self else { return }
                self.loadProfiles()
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refresh(prefixPath: URL?) {
        guard let prefixPath else {
            executableURLs = []
            return
        }

        let directory = prefixPath.appendingPathComponent("drive_c/WindowsDownloads", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            executableURLs = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey]
            )
            .filter { ["exe", "msi"].contains($0.pathExtension.lowercased()) }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
        } catch {
            executableURLs = []
        }
        // Programs a setup (.exe installer) put in the prefix: the shortcuts it
        // created in the Start Menu and on the Desktop name their executables.
        let drive = prefixPath.appendingPathComponent("drive_c", isDirectory: true)
        let known = Set(executableURLs.map { $0.standardizedFileURL.path.lowercased() })
        let shortcuts = WindowsShortcutScanner.shortcuts(in: drive)
            .filter { !known.contains($0.exe.standardizedFileURL.path.lowercased()) }
        let installed = shortcuts.map(\.exe)
        var names: [String: String] = [:]
        for shortcut in shortcuts { names[shortcut.exe.standardizedFileURL.path.lowercased()] = shortcut.name }
        if names != shortcutNames { shortcutNames = names }
        // An installer that installed something leaves the list: only what it
        // installed is shown. It comes back if all of that is gone again.
        let installedPaths = Set(installed.map { $0.standardizedFileURL.path.lowercased() })
        Self.settleInstaller(installedNow: installedPaths)
        var hidden = Self.hiddenInstallers
        for (file, programs) in hidden where !programs.contains(where: installedPaths.contains) {
            hidden[file] = nil
        }
        if hidden != Self.hiddenInstallers { Self.hiddenInstallers = hidden }
        executableURLs = executableURLs.filter { hidden[$0.lastPathComponent.lowercased()] == nil }
        executableURLs += installed
        // The EA app and Ubisoft Connect open only from their page in Settings: their
        // shortcuts do not put them next to the stores and games.
        executableURLs = executableURLs.filter { SystemCoordinator.StoreClient.displayName(for: $0) == nil }
        // A program installed while iDeck runs gets its cover (its own icon) now, not
        // at the next start of iDeck.
        let pending = executableURLs.filter { iconLookups.insert($0.standardizedFileURL.path.lowercased()).inserted }
        if !pending.isEmpty {
            Task { [weak self] in
                for executable in pending { await self?.importEmbeddedIcon(for: executable) }
            }
        }
    }

    /// The program's name: its installer's shortcut name ("Tor Browser"), otherwise
    /// the file name without .exe.
    func displayName(for url: URL) -> String {
        shortcutNames[url.standardizedFileURL.path.lowercased()] ?? url.deletingPathExtension().lastPathComponent
    }

    /// The program's profile. One saved with the file name as its title (an icon
    /// import used to save "firefox" for Tor Browser) takes the shortcut's name.
    func profile(forExecutable url: URL) -> WindowsGameProfile {
        let fileTitle = url.deletingPathExtension().lastPathComponent
        let stableID = profileID(for: url)
        var saved: WindowsGameProfile
        if let current = profiles[stableID] {
            saved = current
        } else {
            // Migrate profiles written by older versions, which keyed every
            // executable only by filename. The new path identity prevents future collisions.
            let legacyID = "windows:" + url.lastPathComponent.lowercased()
            if var legacy = profiles[legacyID] {
                legacy.id = stableID
                saved = legacy
            } else {
                saved = WindowsGameProfile(id: stableID, title: displayName(for: url))
            }
        }
        overlayRuntimeDetection(on: &saved)
        if saved.title.caseInsensitiveCompare(fileTitle) == .orderedSame { saved.title = displayName(for: url) }
        return saved
    }

    // MARK: Installers replaced by what they installed

    nonisolated private static let pendingInstallerKey = "windows.pendingInstaller"
    nonisolated private static let hiddenInstallersKey = "windows.hiddenInstallers"

    /// Installer file name (lowercased) -> the programs it installed (paths, lowercased).
    nonisolated static var hiddenInstallers: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: hiddenInstallersKey) as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: hiddenInstallersKey) }
    }

    /// Called when a program from WindowsDownloads starts: remembers which installed
    /// programs existed before it, to tell afterwards what it installed.
    nonisolated static func noteLaunch(of url: URL) {
        let folder = url.standardizedFileURL.deletingLastPathComponent()
        guard folder.lastPathComponent.lowercased() == "windowsdownloads",
              folder.deletingLastPathComponent().lastPathComponent.lowercased() == "drive_c" else { return }
        let drive = folder.deletingLastPathComponent()
        let before = WindowsShortcutScanner.programs(in: drive).map { $0.standardizedFileURL.path.lowercased() }
        UserDefaults.standard.set(["file": url.lastPathComponent.lowercased(), "before": before.joined(separator: "\n"),
                                   "drive": drive.path],
                                  forKey: pendingInstallerKey)
    }

    /// What installers leave behind once they end: the files they unpack into the
    /// Windows Temp folders (setup payloads, often hundreds of MB) and the WinINet
    /// download cache. Only runs with no Wine process alive.
    nonisolated static func cleanInstallerCaches(drive: URL) {
        guard !ideck_wineprocess_running() else { return }
        let fm = FileManager.default
        var folders = [drive.appendingPathComponent("windows/temp", isDirectory: true)]
        if let users = try? fm.contentsOfDirectory(atPath: drive.appendingPathComponent("users").path) {
            for user in users {
                let local = drive.appendingPathComponent("users/\(user)/AppData/Local", isDirectory: true)
                folders.append(local.appendingPathComponent("Temp", isDirectory: true))
                folders.append(local.appendingPathComponent("Microsoft/Windows/INetCache", isDirectory: true))
            }
        }
        var freed: Int64 = 0
        for folder in folders {
            guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                if let walker = fm.enumerator(at: item, includingPropertiesForKeys: [.fileAllocatedSizeKey]) {
                    for case let file as URL in walker {
                        freed += Int64((try? file.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize) ?? 0)
                    }
                }
                freed += Int64((try? item.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize) ?? 0)
                try? fm.removeItem(at: item)
            }
        }
        if freed > 0 { AppLog.record("[windows-library] installer caches removed: \(freed >> 20) MB") }
    }

    /// After the session: programs that appeared since the installer started were
    /// installed by it, and the installer is hidden.
    nonisolated private static func settleInstaller(installedNow: Set<String>) {
        guard !ideck_wineprocess_running(),
              let pending = UserDefaults.standard.dictionary(forKey: pendingInstallerKey) as? [String: String],
              let file = pending["file"] else { return }
        let before = Set((pending["before"] ?? "").split(separator: "\n").map(String.init))
        let added = installedNow.subtracting(before)
        UserDefaults.standard.removeObject(forKey: pendingInstallerKey)
        if let drive = pending["drive"] { cleanInstallerCaches(drive: URL(fileURLWithPath: drive)) }
        guard !added.isEmpty else { return }
        var hidden = hiddenInstallers
        hidden[file] = Array(added)
        hiddenInstallers = hidden
        AppLog.record("[windows-library] \(file) installed \(added.count) program(s); the installer is hidden")
    }

    func profileID(for url: URL) -> String {
        // Use the canonical executable path, not only its basename: two unrelated
        // games commonly ship Game.exe and must never share a profile.
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        let token = Data(path.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        return "windows:" + token
    }

    private func overlayRuntimeDetection(on profile: inout WindowsGameProfile) {
        let defaults = UserDefaults.standard
        let id = profile.id
        if let value = defaults.string(forKey: WindowsGameRuntimeSettings.detectionKey("architecture", profileID: id)) {
            profile.runtime.detectedArchitecture = value
        }
        if let value = defaults.stringArray(forKey: WindowsGameRuntimeSettings.detectionKey("apis", profileID: id)) {
            profile.runtime.detectedGraphicsAPIs = value
        }
        if let value = defaults.string(forKey: WindowsGameRuntimeSettings.detectionKey("directx", profileID: id)) {
            profile.runtime.detectedDirectX = value
        }
        if let value = defaults.string(forKey: WindowsGameRuntimeSettings.detectionKey("backend", profileID: id)) {
            profile.runtime.selectedGraphicsBackend = value
        }
        let detected = defaults.stringArray(forKey: DependencyCheck.profileKey(id)) ?? []
        if !detected.isEmpty { profile.runtime.missingDependencies = detected }
    }

    func profile(for id: String, title: String) -> WindowsGameProfile {
        var profile = profiles[id] ?? WindowsGameProfile(id: id, title: title)
        overlayRuntimeDetection(on: &profile)
        return profile
    }

    func artworkURL(for profile: WindowsGameProfile) -> URL? {
        guard let filename = profile.artworkFilename,
              filename.range(of: #"^[A-Za-z0-9._-]{1,120}$"#, options: .regularExpression) != nil else {
            return nil
        }
        let url = artworkDirectory.appendingPathComponent(filename)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func setArtwork(from source: URL, for profileID: String) throws -> String {
        let hasScope = source.startAccessingSecurityScopedResource()
        defer { if hasScope { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "heic"].contains(ext) else {
            throw WindowsLibraryError.unsupportedArtwork
        }
        try fileManager.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        let safeID = String(Data(profileID.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "=", with: "").prefix(80))
        let filename = safeID + "." + ext
        let destination = artworkDirectory.appendingPathComponent(filename)
        let temporary = artworkDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try fileManager.copyItem(at: source, to: temporary)
        if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
        try fileManager.moveItem(at: temporary, to: destination)
        return filename
    }

    private var artworkDirectory: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iDeck/GameArt", isDirectory: true)
    }

    func save(_ profile: WindowsGameProfile) {
        var updated = profile
        updated.updatedAt = Date()
        profiles[updated.id] = updated
        do {
            let data = try JSONEncoder().encode(profiles)
            try data.write(to: profileURL, options: .atomic)
            NotificationCenter.default.post(name: Self.profilesChanged, object: self)
        } catch {
            NSLog("iDeck: unable to save game profile: %@", error.localizedDescription)
        }
    }

    func importEmbeddedIcon(for executable: URL) async {
        let profileID = profileID(for: executable)
        let current = profile(forExecutable: executable)
        guard artworkURL(for: current) == nil else { return }
        let data = await Task.detached(priority: .utility) {
            WindowsPEIcon.pngData(from: executable)
        }.value
        guard let data, !data.isEmpty, data.count <= 16 * 1024 * 1024 else { return }
        do {
            try fileManager.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
            let safeID = Data(profileID.utf8).base64EncodedString()
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "=", with: "")
            let name = String(safeID.prefix(80)) + "-extracted.png"
            try data.write(to: artworkDirectory.appendingPathComponent(name), options: .atomic)
            var profile = current
            profile.artworkFilename = name
            save(profile)
        } catch {
            NSLog("iDeck: unable to extract icon: %@", error.localizedDescription)
        }
    }

    func importExecutable(from source: URL, prefixPath: URL) throws -> URL {
        let hasScope = source.startAccessingSecurityScopedResource()
        defer { if hasScope { source.stopAccessingSecurityScopedResource() } }

        let fileExtension = source.pathExtension.lowercased()
        guard fileExtension == "exe" || fileExtension == "msi" else {
            throw WindowsLibraryError.unsupportedExecutable
        }

        let directory = prefixPath.appendingPathComponent("drive_c/WindowsDownloads", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let safeName = source.lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        var destination = directory.appendingPathComponent(safeName)
        if fileManager.fileExists(atPath: destination.path) {
            let name = destination.deletingPathExtension().lastPathComponent
            let suffix = UUID().uuidString.prefix(8)
            destination = directory.appendingPathComponent("\(name)-\(suffix).\(fileExtension)")
        }

        try fileManager.copyItem(at: source, to: destination)
        refresh(prefixPath: prefixPath)
        return destination
    }

    func uninstallExecutable(at url: URL, prefixPath: URL) throws {
        let directory = prefixPath.appendingPathComponent("drive_c/WindowsDownloads", isDirectory: true).standardizedFileURL
        let target = url.standardizedFileURL
        // A program an installer put in the prefix (Tor Browser in Program Files or
        // on the Desktop): its install folder and its shortcuts go.
        if target.deletingLastPathComponent() != directory {
            try uninstallInstalledProgram(at: target, prefixPath: prefixPath)
            return
        }
        guard target.deletingLastPathComponent() == directory,
              ["exe", "msi"].contains(target.pathExtension.lowercased()),
              target.resolvingSymlinksInPath().deletingLastPathComponent() == directory.resolvingSymlinksInPath() else {
            throw WindowsLibraryError.unsafePath
        }
        let id = profileID(for: target)
        if let artworkFilename = profiles[id]?.artworkFilename {
            let artwork = artworkDirectory.appendingPathComponent(artworkFilename).standardizedFileURL
            if artwork.deletingLastPathComponent() == artworkDirectory.standardizedFileURL {
                try? fileManager.removeItem(at: artwork)
            }
        }
        try fileManager.removeItem(at: target)
        profiles.removeValue(forKey: id)
        persistProfiles()
        refresh(prefixPath: prefixPath)
    }

    /// Folders under drive_c that hold many programs (or Windows itself): never
    /// removed whole; the program's own folder is the one inside them.
    nonisolated static let sharedFolders: Set<String> = [
        "program files", "program files (x86)", "programdata", "users", "windows", "windowsdownloads",
        "ideck", "external", "common files", "internet explorer", "windows nt", "windows media player",
        "microsoft", "appdata", "local", "roaming", "locallow", "desktop", "documents", "downloads",
        "start menu", "programs", "public", "electronic arts", "ea games", "origin games", "ubisoft",
        "ubisoft game launcher", "epic games", "steam", "steamapps", "common", "gog games", "gog galaxy",
        "games", "temp", "microsoft.net", "dotnet", "mono",
    ]

    /// The program's own folder: the first folder on the way from C:\ to the .exe
    /// that is not a shared one (C:\Program Files\Tor Browser, ...\Desktop\Tor Browser).
    /// nil when the .exe sits directly in a shared folder or outside drive_c.
    nonisolated static func installFolder(of exe: URL, drive: URL) -> URL? {
        let drivePath = drive.resolvingSymlinksInPath().standardizedFileURL.path
        let exePath = exe.resolvingSymlinksInPath().standardizedFileURL.path
        guard exePath.hasPrefix(drivePath + "/") else { return nil }
        let parts = exePath.dropFirst(drivePath.count + 1).split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var folder = URL(fileURLWithPath: drivePath, isDirectory: true)
        for (index, part) in parts.dropLast().enumerated() {
            folder.appendPathComponent(part, isDirectory: true)
            let name = part.lowercased()
            // users\<name> is a user's home, not a program.
            let isUserHome = index == 1 && parts[0].lowercased() == "users"
            if !sharedFolders.contains(name) && !isUserHome { return folder }
        }
        return nil
    }

    private func uninstallInstalledProgram(at target: URL, prefixPath: URL) throws {
        let drive = prefixPath.appendingPathComponent("drive_c", isDirectory: true)
        guard !ideck_wineprocess_running(),
              ["exe"].contains(target.pathExtension.lowercased()),
              let folder = Self.installFolder(of: target, drive: drive) else {
            throw WindowsLibraryError.unsafePath
        }
        // Its shortcuts first, while they can still be matched to the folder.
        let folderPath = folder.standardizedFileURL.path.lowercased() + "/"
        for link in WindowsShortcutScanner.shortcutFiles(in: drive)
        where link.exe.resolvingSymlinksInPath().standardizedFileURL.path.lowercased().hasPrefix(folderPath) {
            try? fileManager.removeItem(at: link.file)
        }
        let id = profileID(for: target)
        if let artworkFilename = profiles[id]?.artworkFilename {
            let artwork = artworkDirectory.appendingPathComponent(artworkFilename).standardizedFileURL
            if artwork.deletingLastPathComponent() == artworkDirectory.standardizedFileURL {
                try? fileManager.removeItem(at: artwork)
            }
        }
        try fileManager.removeItem(at: folder)
        profiles.removeValue(forKey: id)
        persistProfiles()
        AppLog.record("[uninstall] removed \(folder.lastPathComponent) and its shortcuts")
        refresh(prefixPath: prefixPath)
    }

    func removeProfile(for id: String) {
        profiles.removeValue(forKey: id)
        for field in ["architecture", "apis", "directx", "backend"] {
            UserDefaults.standard.removeObject(forKey: WindowsGameRuntimeSettings.detectionKey(field, profileID: id))
        }
        UserDefaults.standard.removeObject(forKey: DependencyCheck.profileKey(id))
        persistProfiles()
    }

    private func loadProfiles() {
        guard let data = try? Data(contentsOf: profileURL),
              let decoded = try? JSONDecoder().decode([String: WindowsGameProfile].self, from: data) else {
            profiles = [:]
            return
        }
        profiles = decoded
    }

    private func persistProfiles() {
        do {
            let data = try JSONEncoder().encode(profiles)
            try data.write(to: profileURL, options: .atomic)
        } catch {
            NSLog("iDeck: unable to save game profile: %@", error.localizedDescription)
        }
    }
}

enum WindowsLibraryError: LocalizedError {
    case unsupportedExecutable
    case unsafePath
    case unsupportedArtwork

    var errorDescription: String? {
        switch self {
        case .unsupportedExecutable:
            return "Choose a Windows .exe or .msi file."
        case .unsafePath:
            return tr("iDeck could not find this program's own folder, or a Windows program is still running. Close it and try again.")
        case .unsupportedArtwork:
            return "Choose a PNG, JPG, JPEG or HEIC image for the cover."
        }
    }
}

struct SelectedLibraryURL: Identifiable {
    let url: URL
    var id: String { url.standardizedFileURL.path }
}

struct SelectedSteamGame: Identifiable {
    let game: SteamAppInfo
    var id: UInt32 { game.appID }
}

enum WindowsPEIcon {
    static func pngData(from url: URL) -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 128, size <= 1024 * 1024 * 1024,
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }

        func word(_ offset: Int) -> Int? {
            guard offset >= 0, offset <= bytes.count - 2 else { return nil }
            return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
        }
        func dword(_ offset: Int) -> Int? {
            guard offset >= 0, offset <= bytes.count - 4 else { return nil }
            return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 |
                   Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
        }
        guard word(0) == 0x5A4D, let peOffset = dword(0x3C),
              peOffset >= 64, peOffset <= bytes.count - 256,
              dword(peOffset) == 0x00004550,
              let sectionCount = word(peOffset + 6), sectionCount > 0, sectionCount <= 96,
              let optionalSize = word(peOffset + 20),
              let optionalMagic = word(peOffset + 24),
              optionalMagic == 0x10B || optionalMagic == 0x20B else { return nil }

        let optional = peOffset + 24
        let dataDirectories = optional + (optionalMagic == 0x20B ? 112 : 96)
        guard optionalSize >= (optionalMagic == 0x20B ? 128 : 112),
              let resourceRVA = dword(dataDirectories + 16),
              resourceRVA > 0 else { return nil }

        struct Section {
            var rva: Int
            var rawSize: Int
            var rawOffset: Int
        }
        let sectionHeaders = optional + optionalSize
        var sections: [Section] = []
        for index in 0..<sectionCount {
            let offset = sectionHeaders + index * 40
            guard let rva = dword(offset + 12),
                  let rawSize = dword(offset + 16),
                  let rawOffset = dword(offset + 20),
                  rawOffset <= bytes.count,
                  rawSize <= bytes.count - rawOffset else { return nil }
            sections.append(Section(rva: rva, rawSize: rawSize, rawOffset: rawOffset))
        }
        func fileOffset(_ rva: Int, length: Int = 1) -> Int? {
            guard rva >= 0, length >= 0 else { return nil }
            for section in sections {
                guard rva >= section.rva else { continue }
                let relative = rva - section.rva
                guard relative <= section.rawSize, length <= section.rawSize - relative else { continue }
                return section.rawOffset + relative
            }
            return nil
        }
        guard fileOffset(resourceRVA, length: 16) != nil else { return nil }
        func relativeOffset(_ value: Int, length: Int = 1) -> Int? {
            guard value >= 0, value <= 32 * 1024 * 1024 else { return nil }
            return fileOffset(resourceRVA + value, length: length)
        }
        func directoryEntry(_ relative: Int, id: Int?) -> Int? {
            guard let base = relativeOffset(relative, length: 16),
                  let named = word(base + 12), let numbered = word(base + 14),
                  named + numbered <= 2048,
                  let entries = relativeOffset(relative + 16, length: (named + numbered) * 8)
            else { return nil }
            for index in 0..<(named + numbered) {
                let offset = entries + index * 8
                guard let name = dword(offset), let value = dword(offset + 4) else { continue }
                if id == nil || (name & 0x8000_0000 == 0 && name == id) {
                    return value
                }
            }
            return nil
        }
        func child(_ value: Int) -> Int? {
            guard value & 0x8000_0000 != 0 else { return nil }
            return value & 0x7FFF_FFFF
        }
        func resource(type: Int, id: Int?) -> Data? {
            guard let typeEntry = directoryEntry(0, id: type),
                  let typeDirectory = child(typeEntry),
                  let itemEntry = directoryEntry(typeDirectory, id: id),
                  let itemDirectory = child(itemEntry),
                  let languageEntry = directoryEntry(itemDirectory, id: nil),
                  languageEntry & 0x8000_0000 == 0,
                  let metadata = relativeOffset(languageEntry, length: 16),
                  let dataRVA = dword(metadata),
                  let size = dword(metadata + 4), size > 0, size <= 16 * 1024 * 1024,
                  let offset = fileOffset(dataRVA, length: size)
            else { return nil }
            return bytes.subdata(in: offset..<(offset + size))
        }

        guard let group = resource(type: 14, id: nil), group.count >= 20 else { return nil }
        func groupWord(_ offset: Int) -> Int {
            Int(group[offset]) | Int(group[offset + 1]) << 8
        }
        let count = groupWord(4)
        guard groupWord(2) == 1, count > 0, count <= 128,
              count <= (group.count - 6) / 14 else { return nil }
        let sorted = (0..<count).sorted { first, second in
            let a = 6 + first * 14, b = 6 + second * 14
            let dimensionA = (group[a] == 0 ? 256 : Int(group[a])) *
                             (group[a + 1] == 0 ? 256 : Int(group[a + 1]))
            let dimensionB = (group[b] == 0 ? 256 : Int(group[b])) *
                             (group[b + 1] == 0 ? 256 : Int(group[b + 1]))
            return dimensionA > dimensionB
        }

        func little16(_ value: Int) -> [UInt8] {
            [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
        }
        func little32(_ value: Int) -> [UInt8] {
            [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
             UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
        }

        for index in sorted {
            let offset = 6 + index * 14
            let iconID = groupWord(offset + 12)
            guard let image = resource(type: 3, id: iconID), image.count <= 8 * 1024 * 1024 else { continue }
            let pngSignature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
            if image.starts(with: pngSignature), let decoded = UIImage(data: image),
               let output = decoded.pngData() { return output }

            var ico = Data([0, 0, 1, 0, 1, 0])
            ico.append(contentsOf: [group[offset], group[offset + 1],
                                     group[offset + 2], group[offset + 3]])
            ico.append(contentsOf: little16(groupWord(offset + 4)))
            ico.append(contentsOf: little16(groupWord(offset + 6)))
            ico.append(contentsOf: little32(image.count))
            ico.append(contentsOf: little32(22))
            ico.append(image)
            if let source = CGImageSourceCreateWithData(ico as CFData, nil),
               let graphic = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return UIImage(cgImage: graphic).pngData()
            }
        }
        return nil
    }
}

struct SelectedEpicGame: Identifiable {
    let id: String
}


/// Executables named by Windows shortcuts (.lnk) in the prefix's Start Menu and
/// Desktop folders: what an installer leaves for the programs it installed.
enum WindowsShortcutScanner {
    static func programs(in drive: URL) -> [URL] {
        shortcuts(in: drive).map(\.exe)
    }

    /// Each program a shortcut names, with the shortcut's own name ("Tor Browser"
    /// for Tor Browser's firefox.exe): the name the installer gave the program.
    static func shortcuts(in drive: URL) -> [(exe: URL, name: String)] {
        let fm = FileManager.default
        var roots = ["ProgramData/Microsoft/Windows/Start Menu/Programs", "users/Public/Desktop"]
        if let users = try? fm.contentsOfDirectory(atPath: drive.appendingPathComponent("users").path) {
            for user in users {
                roots.append("users/\(user)/AppData/Roaming/Microsoft/Windows/Start Menu/Programs")
                roots.append("users/\(user)/Desktop")
            }
        }
        var found: [String: (exe: URL, name: String)] = [:]
        for root in roots {
            guard let walker = fm.enumerator(at: drive.appendingPathComponent(root, isDirectory: true),
                                             includingPropertiesForKeys: nil) else { continue }
            var count = 0
            while let item = walker.nextObject() as? URL, count < 2000 {
                count += 1
                guard item.pathExtension.lowercased() == "lnk",
                      let target = target(of: item), let exe = hostURL(target, drive: drive) else { continue }
                let file = exe.lastPathComponent.lowercased()
                guard !file.hasPrefix("unins"), !file.contains("uninstall"), file != "winhlp32.exe",
                      !exe.path.lowercased().contains("/windows/") else { continue }
                let key = exe.standardizedFileURL.path.lowercased()
                let name = item.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespaces)
                // The first shortcut wins (Start Menu before Desktop); a shorter name of
                // the same program replaces a longer one ("Tor Browser" over "Start Tor Browser").
                if let previous = found[key], previous.name.count <= name.count || name.isEmpty { continue }
                found[key] = (exe, name.isEmpty ? exe.deletingPathExtension().lastPathComponent : name)
            }
        }
        return found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Every Start Menu and Desktop shortcut with the program it opens.
    static func shortcutFiles(in drive: URL) -> [(file: URL, exe: URL)] {
        let fm = FileManager.default
        var roots = ["ProgramData/Microsoft/Windows/Start Menu/Programs", "users/Public/Desktop"]
        if let users = try? fm.contentsOfDirectory(atPath: drive.appendingPathComponent("users").path) {
            for user in users {
                roots.append("users/\(user)/AppData/Roaming/Microsoft/Windows/Start Menu/Programs")
                roots.append("users/\(user)/Desktop")
            }
        }
        var links: [(file: URL, exe: URL)] = []
        for root in roots {
            guard let walker = fm.enumerator(at: drive.appendingPathComponent(root, isDirectory: true),
                                             includingPropertiesForKeys: nil) else { continue }
            var count = 0
            while let item = walker.nextObject() as? URL, count < 2000 {
                count += 1
                guard item.pathExtension.lowercased() == "lnk",
                      let target = target(of: item), let exe = hostURL(target, drive: drive) else { continue }
                links.append((item, exe))
            }
        }
        return links
    }

    /// C:\... -> the file under drive_c, matched without case; nil when missing or not an .exe.
    static func hostURL(_ windowsPath: String, drive: URL) -> URL? {
        let path = windowsPath.replacingOccurrences(of: "\\", with: "/")
        guard path.lowercased().hasPrefix("c:/"), path.lowercased().hasSuffix(".exe"), !path.contains("..") else { return nil }
        let relative = String(path.dropFirst(3))
        let direct = drive.appendingPathComponent(relative)
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        return SteamInstallFiles.resolveLaunchPath(relative, root: drive, executable: true)
    }

    /// The target path of a Shell Link ([MS-SHLLINK]): LinkInfo's local base
    /// path, otherwise the working directory joined with the relative path.
    static func target(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count > 0x4C, data.count < 1 << 20 else { return nil }
        let bytes = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 2 <= bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard u32(0) == 0x4C else { return nil }
        let flags = u32(0x14)
        var offset = 0x4C
        if flags & 0x1 != 0 { offset += 2 + u16(offset) }
        if flags & 0x2 != 0 {
            let start = offset, size = u32(start)
            let base = u32(start + 16)
            if base > 0, start + base < bytes.count {
                var end = start + base
                while end < bytes.count, bytes[end] != 0 { end += 1 }
                if let text = String(bytes: bytes[(start + base)..<end], encoding: .windowsCP1252), !text.isEmpty { return text }
            }
            offset = start + size
        }
        // StringData: name, relative path, working directory (counted strings).
        let unicode = flags & 0x80 != 0
        var strings: [Int: String] = [:]
        for (bit, key) in [(0x4, 0), (0x8, 1), (0x10, 2)] where flags & bit != 0 {
            let count = u16(offset); offset += 2
            let length = unicode ? count * 2 : count
            guard offset + length <= bytes.count else { return nil }
            let slice = Data(bytes[offset..<(offset + length)])
            strings[key] = String(data: slice, encoding: unicode ? .utf16LittleEndian : .windowsCP1252)
            offset += length
        }
        guard let relative = strings[1], let directory = strings[2] else { return nil }
        let name = relative.split(separator: "\\").last.map(String.init) ?? relative
        return directory.hasSuffix("\\") ? directory + name : directory + "\\" + name
    }
}

/// Games that need Easy Anti-Cheat online. Its kernel/user-mode client does not run in
/// Wine on iOS and these games refuse to start or ban without it, so iDeck does not
/// download them. Matched by Steam App ID or by title, whatever the store.
enum AntiCheatPolicy {
    static let steamAppIDs: Set<UInt32> = [
        252950,   // Rocket League
        1097150,  // Fall Guys
        1222730,  // STAR WARS: Squadrons
        1172470,  // Apex Legends
        381210,   // Dead by Daylight
        2073850,  // THE FINALS
        386360,   // SMITE
        444090,   // Paladins
        594650,   // Hunt: Showdown
    ]
    /// Normalized titles (lowercase letters and digits only).
    static let titles: Set<String> = [
        "fortnite", "rocketleague", "fallguys", "starwarssquadrons", "apexlegends",
        "deadbydaylight", "thefinals", "smite", "smite2", "paladins", "huntshowdown",
        "huntshowdown1896",
    ]

    /// 3.4: Capcom's games with the Enigma Protector DRM, matched on the whole title only:
    /// "residentevil" alone must not catch Resident Evil 4 or Village. Store spellings
    /// (with and without the year, the subtitle or "Remastered") are listed.
    static let enigmaTitles: Set<String> = [
        "residentevil1996", "residentevildirectorscut",
        "residentevil21998", "residentevil2original",
        "residentevil3nemesis", "residentevil3nemesis1999",
        "residentevil5", "residentevil5goldedition",
        "dinocrisis", "dinocrisis2",
        "monsterhunterrise", "monsterhunterstories", "monsterhunterstories2", "monsterhunterstories2wingsofruin",
        "ghosttrick", "ghosttrickphantomdetective",
        "deadrisingdeluxeremaster",
        "onimushawarlords", "onimusha2", "onimusha2samuraisdestiny",
        "streetfighter30thanniversarycollection",
        "megamanzerozxlegacycollection",
        "megamanbattlenetworklegacycollectionvol1", "megamanbattlenetworklegacycollectionvol2",
        "megamanstarforcelegacycollection",
        "apollojusticeaceattorneytrilogy", "aceattorneyinvestigationscollection",
        "marvelvscapcomfightingcollectionarcadeclassics",
        "capcomarcadestadium", "capcomarcade2ndstadium", "capcomfightingcollection2",
        "strider", "breathoffireiv", "breathoffire4",
    ]

    /// The classic Resident Evil 1, 2 and 3 are sold on GOG under the plain names that
    /// Steam uses for the 2002 remaster and the 2019/2020 remakes (no Enigma): blocked
    /// only for a GOG game.
    static let enigmaGOGOnlyTitles: Set<String> = ["residentevil", "residentevil2", "residentevil3"]

    static func normalized(_ title: String) -> String {
        String(title.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
    }

    /// Epic Games Store app names (the catalog id iDeck keys Epic games on).
    static let epicAppNames: Set<String> = [
        "fortnite",                            // Fortnite
        "sugar",                               // Rocket League
        "0a2d9f6403244d12969e11da6713137b",    // Fall Guys
    ]

    /// A store title often carries an edition after the name ("Fall Guys: Ultimate
    /// Knockout", "Dead by Daylight - Deluxe"): a title that starts with a listed
    /// name is matched too.
    static func isBlocked(title: String, steamAppID: UInt32? = nil, epicAppName: String? = nil, gog: Bool = false) -> Bool {
        if let steamAppID, steamAppIDs.contains(steamAppID) || EnigmaCurator.appIDs.contains(steamAppID) { return true }
        if let epicAppName, epicAppNames.contains(epicAppName.lowercased()) { return true }
        let name = normalized(title)
        guard !name.isEmpty else { return false }
        if titles.contains(name) || enigmaTitles.contains(name) { return true }
        if gog, enigmaGOGOnlyTitles.contains(name) { return true }
        // Short names (smite) only match exactly, so another game is not caught.
        return titles.contains { $0.count >= 8 && name.hasPrefix($0) }
    }

    /// From a library profile id ("steam:<id>", "epic:<app>", "gog:<id>", "ea:<id>").
    static func isBlocked(profileID: String, title: String) -> Bool {
        if profileID.hasPrefix("steam:"), let id = UInt32(profileID.dropFirst(6)) {
            return isBlocked(title: title, steamAppID: id)
        }
        if profileID.hasPrefix("epic:") { return isBlocked(title: title, epicAppName: String(profileID.dropFirst(5))) }
        if profileID.hasPrefix("gog:") { return isBlocked(title: title, gog: true) }
        return isBlocked(title: title)
    }

    static let message = "This game needs Easy Anti-Cheat or the Enigma Protector DRM, which do not run on iDeck. It cannot be installed."
    static let shortMessage = "Anti-cheat or DRM: cannot be installed"
}


/// 3.4: the Steam curator "Enigma Protector" (45127428) lists the games that ship with the
/// Enigma Protector DRM. iDeck reads its list from Steam (the store's own curator feed),
/// keeps the app ids for a week, and blocks those games as it blocks the fixed list.
enum EnigmaCurator {
    static let key = "antiCheat.enigmaCurator.v1"
    static let dateKey = "antiCheat.enigmaCurator.date.v1"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: Set<UInt32>?

    static var appIDs: Set<UInt32> {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        let list = Set((UserDefaults.standard.array(forKey: key) as? [Int] ?? []).map { UInt32($0) })
        cached = list
        return list
    }

    /// Reads the curator's list again when the kept one is older than a week.
    static func refresh() async {
        if let date = UserDefaults.standard.object(forKey: dateKey) as? Date, Date().timeIntervalSince(date) < 7 * 86_400 { return }
        var found = Set<UInt32>()
        var start = 0
        while start < 2000 {
            guard let url = URL(string: "https://store.steampowered.com/curator/45127428/ajaxgetfilteredrecommendations/render/?query=&start=\(start)&count=100&tagids=&sort=recent&types=0"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let html = json["results_html"] as? String else { break }
            let ids = html.matches(#"data-ds-appid="(\d+)""#).compactMap { UInt32($0) }
            found.formUnion(ids)
            let total = (json["total_count"] as? Int) ?? 0
            start += 100
            if ids.isEmpty || start >= total { break }
        }
        guard !found.isEmpty else { return }
        UserDefaults.standard.set(found.map { Int($0) }, forKey: key)
        UserDefaults.standard.set(Date(), forKey: dateKey)
        lock.withLock { cached = found }
        AppLog.record("[enigma] \(found.count) game(s) with the Enigma Protector DRM, from Steam's Enigma Protector curator")
    }
}
