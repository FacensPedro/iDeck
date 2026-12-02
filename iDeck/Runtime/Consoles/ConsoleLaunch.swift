// ConsoleLaunch.swift
// 3.3: how each console's emulator is set up and started under Wine.
// - Every emulator runs portable: its settings, memory cards, save states and game
//   saves stay beside it, and ConsoleEmulator.kept keeps them when it is downloaded
//   again.
// - Automatic saves: DuckStation (PS1) and PCSX2 (PS2) save the game's state when it
//   closes and the next start resumes from it; xemu keeps saves on the Xbox hard disk
//   image, Xenia Canary in its content folder and RPCS3 in dev_hdd0, all kept.
// - Controls: the virtual controller (or a real one) reaches each emulator as an
//   XInput pad; DuckStation's pad is a DualShock with the sticks on (analog), PCSX2's
//   a DualShock 2, RPCS3's an XInput pad.

import Foundation

enum ConsoleLaunch {
    enum Failure: LocalizedError {
        case missing(GameConsole, [ConsoleGames.SystemFile])
        case firmware
        case xeniaMemory
        case xemuGeometryShaders
        var errorDescription: String? {
            switch self {
            case .xemuGeometryShaders:
                return tr("xemu needs geometry shaders to draw the Xbox's graphics, and the GPU on iOS (Metal, through MoltenVK) does not have them: xemu stops on its first shader with OpenGL and with Vulkan alike. Original Xbox games cannot run with this version of xemu.")
            case .xeniaMemory:
                return tr("Xenia could not place the Xbox 360's memory: it needs it at a fixed address (4, 8, 16 GB and so on) and iOS reserves all of those for itself on this device. Xbox 360 games cannot run with this version of Xenia.")
            case .missing(let console, let files):
                return tr("Add your %@'s system files first in Settings › Consoles › BIOS: %@.",
                          console.title, files.map { tr($0.title) }.joined(separator: ", "))
            case .firmware:
                return tr("Download the PlayStation 3 system software first in Settings › Consoles › BIOS.")
            }
        }
    }

    /// 3.4: set once Xenia's memory was refused on this device (the session's end found it);
    /// tried again after 30 days, when a newer Xenia build may place it elsewhere.
    static let xeniaRefusedKey = "consoles.xeniaMemoryRefused.v1"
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
        // The same answer at once, instead of starting Xenia to fail again after 20 s.
        if console == .xbox360, !XeniOSCore.available,
           let refused = UserDefaults.standard.object(forKey: xeniaRefusedKey) as? Date,
           Date().timeIntervalSince(refused) < 30 * 86_400 { throw Failure.xeniaMemory }
        if console == .xbox, let refused = UserDefaults.standard.object(forKey: xemuRefusedKey) as? Date,
           Date().timeIntervalSince(refused) < 30 * 86_400 { throw Failure.xemuGeometryShaders }
        let missing = ConsoleGames.shared.missingFiles(console)
        guard !missing.isEmpty else { return }
        if console == .ps3 { throw Failure.firmware }
        throw Failure.missing(console, missing)
    }

    /// Whether this start installs the PS3 system software instead of the game.
    static func installsPS3Firmware(_ console: GameConsole) -> Bool {
        console == .ps3 && !ConsoleGames.SystemFile.ps3FirmwareInstalled
            && FileManager.default.fileExists(atPath: ConsoleGames.SystemFile.ps3Firmware.url.path)
    }

    /// The emulator folder of the console game started last, for its log at the session's end.
    nonisolated(unsafe) static var lastEmulatorFolder: URL?

    /// 3.3: when a console game's session ends, the emulator's own log (xenia.log, the
    /// one that says why Xenia stopped) goes into iDeck's log, for Bugs & logs.
    nonisolated static func install() {
        SessionLifecycle.shared.observe { _, next in
            guard next == .idle || next == .failed, let folder = lastEmulatorFolder else { return }
            lastEmulatorFolder = nil
            recordEmulatorLog(folder)
        }
    }

    nonisolated static func recordEmulatorLog(_ folder: URL) {
        let names = ["xenia.log", "xemu.log", "duckstation.log", "emulog.txt", "RPCS3.log"]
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
        case .ps1:
            touch(folder.appendingPathComponent("portable.txt"))
            var values: [(String, String, String)] = [
                ("Main", "SetupWizardIncomplete", "false"), ("Main", "SaveStateOnExit", "true"),
                ("Main", "ConfirmPowerOff", "false"), ("Main", "StartFullscreen", "true"),
                ("AutoUpdater", "CheckAtStartup", "false"), ("BIOS", "SearchDirectory", "bios"),
                ("InputSources", "XInput", "true"),
            ]
            let pad = padBindings(type: "AnalogController") + [("Pad1", "ForceAnalogOnReset", "true")]
            values += pad
            mergeINI(folder.appendingPathComponent("settings.ini"), values,
                     keepSection: hasSection(folder.appendingPathComponent("settings.ini"), "Pad1") ? "Pad1" : nil)
            var arguments = "-batch -fullscreen"
            if let serial = game.titleID, resumeState(folder.appendingPathComponent("savestates"),
                                                      matching: serial, suffix: "_resume.sav") != nil {
                arguments += " -resume"
            }
            return arguments + " -- \"\(path)\""
        case .ps2:
            touch(folder.appendingPathComponent("portable.ini"))
            touch(folder.appendingPathComponent("portable.txt"))
            let ini = folder.appendingPathComponent("inis/PCSX2.ini")
            let values: [(String, String, String)] = [
                ("UI", "SetupWizardIncomplete", "false"), ("UI", "ConfirmShutdown", "false"),
                ("UI", "StartFullscreen", "true"), ("AutoUpdater", "CheckAtStartup", "false"),
                ("EmuCore", "SaveStateOnShutdown", "true"), ("Folders", "Bios", "bios"),
                ("Filenames", "BIOS", "ps2-bios.bin"), ("InputSources", "XInput", "true"),
            ] + padBindings(type: "DualShock2")
            mergeINI(ini, values, keepSection: hasSection(ini, "Pad1") ? "Pad1" : nil)
            var arguments = "-batch -fullscreen"
            if let serial = game.titleID,
               let state = resumeState(folder.appendingPathComponent("sstates"), matching: serial, suffix: ".resume.p2s") {
                arguments += " -statefile \"C:\\iDeck\\Emulators\\PS2\\sstates\\\(state)\""
            }
            return arguments + " -- \"\(path)\""
        case .ps3:
            writeRPCS3Input(folder)
            if installsPS3Firmware(.ps3) {
                return "--installfw \"\(ConsoleGames.SystemFile.ps3Firmware.windowsPath)\""
            }
            return "--no-gui \"\(path)\""
        }
    }

    /// DuckStation's and PCSX2's binding names for the first XInput pad.
    private static func padBindings(type: String) -> [(String, String, String)] {
        let pad = "XInput-0/"
        let bindings: [(String, String)] = [
            ("Up", "DPadUp"), ("Right", "DPadRight"), ("Down", "DPadDown"), ("Left", "DPadLeft"),
            ("Triangle", "Y"), ("Circle", "B"), ("Cross", "A"), ("Square", "X"),
            ("Select", "Back"), ("Start", "Start"), ("L1", "LeftShoulder"), ("R1", "RightShoulder"),
            ("L2", "+LeftTrigger"), ("R2", "+RightTrigger"), ("L3", "LeftStick"), ("R3", "RightStick"),
            ("LLeft", "-LeftX"), ("LRight", "+LeftX"), ("LDown", "+LeftY"), ("LUp", "-LeftY"),
            ("RLeft", "-RightX"), ("RRight", "+RightX"), ("RDown", "+RightY"), ("RUp", "-RightY"),
            ("Analog", "Guide"),
        ]
        return [("Pad1", "Type", type)] + bindings.map { ("Pad1", $0.0, pad + $0.1) }
    }

    /// RPCS3's first player on the XInput pad, unless its input settings exist already.
    private static func writeRPCS3Input(_ folder: URL) {
        let yaml = """
        Player 1 Input:
          Handler: XInput
          Device: XInput Pad #1

        """
        for relative in ["config/input_configs/global/Default.yml", "input_configs/global/Default.yml"] {
            let file = folder.appendingPathComponent(relative)
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? yaml.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    /// The newest save state in `folder` whose name has the game's serial and `suffix`.
    static func resumeState(_ folder: URL, matching serial: String, suffix: String) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let compact = serial.replacingOccurrences(of: "-", with: "").uppercased()
        return names.filter { name in
            let upper = name.uppercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
            return name.lowercased().hasSuffix(suffix.lowercased()) && upper.contains(compact)
        }.max { a, b in
            let da = (try? folder.appendingPathComponent(a).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let db = (try? folder.appendingPathComponent(b).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return da < db
        }
    }

    private static func touch(_ file: URL) {
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        FileManager.default.createFile(atPath: file.path, contents: Data())
    }

    static func hasSection(_ file: URL, _ section: String) -> Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text.components(separatedBy: .newlines).contains { $0.trimmingCharacters(in: .whitespaces) == "[\(section)]" }
    }

    /// Sets keys in an INI file, keeping every other line. Keys of `keepSection` are
    /// left as they are when the section exists (the player's own control mapping).
    static func mergeINI(_ file: URL, _ values: [(String, String, String)], keepSection: String? = nil) {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var sections: [(name: String, lines: [String])] = [("", [])]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
                sections.append((String(trimmed.dropFirst().dropLast()), []))
            } else {
                sections[sections.count - 1].lines.append(line)
            }
        }
        for (section, key, value) in values where section != keepSection {
            var index = sections.firstIndex { $0.name == section }
            if index == nil { sections.append((section, [])); index = sections.count - 1 }
            let i = index!
            if let line = sections[i].lines.firstIndex(where: {
                $0.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) == key
            }) {
                sections[i].lines[line] = "\(key) = \(value)"
            } else {
                // Before the section's trailing blank lines.
                var at = sections[i].lines.count
                while at > 0, sections[i].lines[at - 1].trimmingCharacters(in: .whitespaces).isEmpty { at -= 1 }
                sections[i].lines.insert("\(key) = \(value)", at: at)
            }
        }
        var out: [String] = []
        for (name, lines) in sections {
            if !name.isEmpty {
                if let last = out.last, !last.isEmpty { out.append("") }
                out.append("[\(name)]")
            }
            out += lines.reversed().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }.reversed()
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (out.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}

extension ConsoleGames {
    /// Downloads the PS3 system software from Sony's update server (the file Sony
    /// offers on playstation.com) into RPCS3's folder; RPCS3 installs it on the next
    /// PS3 start.
    func downloadPS3Firmware() async throws {
        installingSystem = "PS3UPDAT.PUP"
        defer { installingSystem = nil }
        var url: URL?
        for scheme in ["https", "http"] {
            guard let list = URL(string: "\(scheme)://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt"),
                  let (data, response) = try? await ConsoleDownload.data(URLRequest(url: list)),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let text = String(data: data, encoding: .utf8),
                  let range = text.range(of: #"CDN=(https?://[^;\s]+\.PUP)"#, options: .regularExpression) else { continue }
            url = URL(string: String(text[range].dropFirst(4)))
            break
        }
        guard let url else { throw FirmwareError.list }
        var temporary: URL?
        for candidate in [url.absoluteString.replacingOccurrences(of: "http://", with: "https://"), url.absoluteString] {
            guard let address = URL(string: candidate),
                  let (file, response) = try? await ConsoleDownload.file(address),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            temporary = file
            break
        }
        guard let temporary else { throw FirmwareError.download }
        let target = SystemFile.ps3Firmware.url
        let fm = FileManager.default
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: temporary, to: target)
        AppLog.record("[consoles] PS3 system software downloaded from Sony's update server")
        objectWillChange.send()
    }

    enum FirmwareError: LocalizedError {
        case list, download
        var errorDescription: String? {
            switch self {
            case .list: return tr("Sony's update server did not answer. Try again later.")
            case .download: return tr("The PS3 system software could not be downloaded. Try again later.")
            }
        }
    }
}

/// 3.4: XeniOS (Xenia for iOS) built into iDeck as XeniOSCore.framework (release
/// "xenios-ideck", .github/workflows/xenios.yml). Xbox 360 games run with it natively,
/// as in the XeniOS app, instead of Xenia's Windows build under Wine (whose memory
/// layout iOS refuses). Without the framework in the IPA, Xenia under Wine is used.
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
