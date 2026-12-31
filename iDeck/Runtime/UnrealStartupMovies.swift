// UnrealStartupMovies.swift
// Skips the start-up movies of Unreal Engine 4 games whose intro video stops them.

import Foundation

/// Spyro Reignited Trilogy stays on its Activision logo, drawn as four tiles with a grey band:
/// the video's frames are read with the wrong line width by the runtime's Media Foundation,
/// and the game never moves past them. Unreal Engine reads Saved/Config/WindowsNoEditor/Game.ini
/// from the user's profile on top of the game's own settings, so the start-up movies are cleared
/// there (a game that has the lines already is left alone; delete them to get the movies back).
enum UnrealStartupMovies {
    /// Steam apps whose start-up movies are skipped.
    static let steamAppIDs: Set<UInt32> = [996580]

    static let section = "[/Script/MoviePlayer.MoviePlayerSettings]"
    static let lines = ["!StartupMovies=ClearArray", "bWaitForMoviesToComplete=False", "bMoviesAreSkippable=True"]

    /// The Game.ini text with the movie settings added; nil when it already has them.
    static func merged(_ existing: String) -> String? {
        if existing.contains(section) && existing.contains(lines[0]) { return nil }
        var text = existing
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        if !text.isEmpty { text += "\n" }
        return text + ([section] + lines).joined(separator: "\n") + "\n"
    }

    /// Spyro's levels also show hard-edged black blocks over the picture. No shader or GPU error
    /// is logged, so this is a best guess: Unreal's screen-space and tiled compute effects, which
    /// are the usual source of such blocks, are turned off in Saved/Config/.../Engine.ini.
    static let renderSection = "[SystemSettings]"
    static let renderLines = [
        "r.TiledDeferredShading=0", "r.BloomQuality=0", "r.EyeAdaptationQuality=0",
        "r.AmbientOcclusionLevels=0", "r.SSR.Quality=0",
        "r.DistanceFieldAO=0", "r.DistanceFieldShadowing=0", "r.ContactShadows=0",
        "r.VolumetricFog=0", "r.LightShaftQuality=0", "r.HZBOcclusion=0",
        // Speed: the busy scenes are limited by the GPU (14 to 24 fps with it nearly full),
        // so the 3D picture is drawn at 70% and stretched, with lighter shadows and grass.
        "r.ScreenPercentage=70", "r.MotionBlurQuality=0", "r.DepthOfFieldQuality=0",
        "r.SceneColorFringeQuality=0", "r.MaxAnisotropy=4", "grass.DensityScale=0.5",
        // Black blocks stayed around characters with all of the above off: skin shading and
        // heat-haze are the passes drawn around them that were still on.
        "r.SSS.Scale=0", "r.DisableDistortion=1", "r.RefractionQuality=0",
        // Black dots on the ground: the pattern of a surface whose depth-only pass and
        // colour pass disagree. Without the depth-only pass there is nothing to disagree with.
        "r.EarlyZPass=0", "r.EarlyZPassMovable=0",
    ]

    /// Lines written by earlier builds that are taken out again. With the anti-aliasing off the
    /// game's dithering showed as black dots, and the low shadow settings could do the same.
    static let retiredLines: Set<String> = [
        "r.PostProcessAAQuality=0", "r.ShadowQuality=1", "r.Shadow.MaxResolution=512",
        "r.Shadow.CSM.MaxCascades=1",
    ]

    /// The same settings as one command-line switch, which Unreal applies over every ini file.
    /// The Engine.ini in the user's profile is not proven to be read by this game (its
    /// Game.ini sibling did not stop the movies), so the effects are also named at the start.
    static var iniSwitch: String {
        "-ini:Engine:" + renderLines.map { "\(renderSection):\($0)" }.joined(separator: ",")
    }

    /// `arguments` with the switch for the games above; the player's own "-ini:Engine:" wins.
    static func withRenderSwitch(_ arguments: String, steamAppID: UInt32?) -> String {
        guard let steamAppID, steamAppIDs.contains(steamAppID),
              !arguments.lowercased().contains("-ini:engine:") else { return arguments }
        SteamLog.event("[unreal] screen effects also turned off on the command line")
        return arguments.isEmpty ? iniSwitch : arguments + " " + iniSwitch
    }

    /// The Engine.ini text with the effects turned off and the retired lines taken out; nil
    /// when there is nothing to change.
    static func mergedEngine(_ existing: String) -> String? {
        let all = existing.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let kept = all.filter { !retiredLines.contains($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let present = Set(kept.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        let missing = renderLines.filter { !present.contains($0) }
        if missing.isEmpty && kept.count == all.count { return nil }
        var text = kept.joined(separator: "\n")
        if missing.isEmpty { return text }
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        if !text.isEmpty { text += "\n" }
        return text + ([renderSection] + missing).joined(separator: "\n") + "\n"
    }

    /// The Unreal project folder: the one beside Engine that holds Binaries/Win64 and Content.
    static func projectName(in installFolder: URL) -> String? {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: installFolder.path)) ?? []
        return names.first { name in
            name != "Engine"
                && fm.fileExists(atPath: installFolder.appendingPathComponent(name + "/Binaries/Win64").path)
                && fm.fileExists(atPath: installFolder.appendingPathComponent(name + "/Content").path)
        }
    }

    static let movieExtensions: Set<String> = ["mp4", "mov", "webm", "wmv", "avi", "mkv", "bk2", "usm"]
    static let skippedFolder = "_skipped_by_ideck"

    /// The video files in `names` that are set aside. Pure, for tests.
    static func movieFiles(_ names: [String]) -> [String] {
        names.filter { movieExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
    }

    /// The runtime's video decoder draws these videos four times side by side with a grey band
    /// (Spyro Reignited Trilogy stays on them), and the Game.ini lines did not stop them. The
    /// files in Content/Movies are moved into a folder beside them, which Unreal Engine skips
    /// like any missing start-up movie; moving them back (or verifying the game's files in
    /// Steam) restores them. The names are logged so a later log shows what the game ships.
    static func setAsideMovies(installFolder: URL, project: String) {
        let fm = FileManager.default
        let movies = installFolder.appendingPathComponent("\(project)/Content/Movies", isDirectory: true)
        let names = (try? fm.contentsOfDirectory(atPath: movies.path)) ?? []
        let files = movieFiles(names)
        guard !files.isEmpty else {
            SteamLog.event("[unreal] \(project): Content/Movies holds " + (names.isEmpty ? "no files" : names.prefix(12).joined(separator: ", ")))
            return
        }
        let target = movies.appendingPathComponent(skippedFolder, isDirectory: true)
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            for name in files {
                try fm.moveItem(at: movies.appendingPathComponent(name), to: target.appendingPathComponent(name))
            }
            SteamLog.event("[unreal] \(project): \(files.count) video(s) set aside: " + files.prefix(12).joined(separator: ", "))
        } catch {
            SteamLog.event("[unreal] \(project): videos not set aside (\(error.localizedDescription))")
        }
    }

    static func ensure(steamAppID: UInt32?, installFolder: URL?, prefix: URL) {
        guard let steamAppID, steamAppIDs.contains(steamAppID), let installFolder,
              let project = projectName(in: installFolder) else { return }
        setAsideMovies(installFolder: installFolder, project: project)
        let fm = FileManager.default
        let users = prefix.appendingPathComponent("drive_c/users", isDirectory: true)
        var names = ((try? fm.contentsOfDirectory(atPath: users.path)) ?? [])
            .filter { $0 != "Public" && !$0.hasPrefix(".") }
        // The Windows user is "mobile"; its folder may not exist before the first start.
        if !names.contains(where: { $0.lowercased() == "mobile" }) { names.append("mobile") }
        for user in names {
            let config = users.appendingPathComponent(user, isDirectory: true)
                .appendingPathComponent("AppData/Local/\(project)/Saved/Config/WindowsNoEditor", isDirectory: true)
            let edits: [(name: String, merge: (String) -> String?, done: String)] = [
                ("Game.ini", merged, "start-up movies skipped"),
                ("Engine.ini", mergedEngine, "screen effects turned off"),
            ]
            for edit in edits {
                let file = config.appendingPathComponent(edit.name)
                let current = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                guard let text = edit.merge(current) else { continue }
                do {
                    try fm.createDirectory(at: config, withIntermediateDirectories: true)
                    try text.write(to: file, atomically: true, encoding: .utf8)
                    SteamLog.event("[unreal] \(project): \(edit.done) for \(user) (\(edit.name))")
                } catch {
                    SteamLog.event("[unreal] \(project): \(edit.name) not written (\(error.localizedDescription))")
                }
            }
        }
    }
}

/// What applies to any Unreal Engine 4 or 5 game, not only the ones listed above.
enum UnrealEngine {
    /// The project folder's shipping program behind an Unreal game's small starter program:
    /// `<install>/<Project>.exe` starts `<install>/<Project>/Binaries/Win64/<...>-Win64-Shipping.exe`.
    /// Started directly it is one x64 program less to translate, and the graphics APIs, missing
    /// DLLs and engine switches are read from the game itself. nil unless the layout is exact.
    static func shippingProgram(behind starter: URL) -> URL? {
        let fm = FileManager.default
        let root = starter.deletingLastPathComponent()
        let stem = starter.deletingPathExtension().lastPathComponent.lowercased()
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: root.appendingPathComponent("Engine").path, isDirectory: &isFolder), isFolder.boolValue,
              let project = UnrealStartupMovies.projectName(in: root), project.lowercased() == stem else { return nil }
        let folder = root.appendingPathComponent(project + "/Binaries/Win64", isDirectory: true)
        let programs = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.lowercased().hasSuffix("-win64-shipping.exe") }
        guard programs.count == 1 else { return nil }
        return folder.appendingPathComponent(programs[0])
    }


}

/// "Save memory in Unreal games", a per-game choice: what is outside the view or far
/// away costs less. Unreal Engine already leaves out what the camera cannot see; these
/// settings also test for hidden objects, draw less far and keep less texture data in
/// memory. It does not delete the game's objects (only a game's own code could).
enum UnrealSaving {
    static let lines = [
        "r.AllowOcclusionQueries=1", "r.HZBOcclusion=1", "r.ViewDistanceScale=0.7",
        "r.Streaming.LimitPoolSizeToVRAM=1", "r.Streaming.PoolSize=600",
        "foliage.DensityScale=0.7", "foliage.LODDistanceScale=0.7", "grass.DensityScale=0.7",
        "r.SkeletalMeshLODBias=1",
    ]

    private static let prefix = "-ini:engine:"

    private static func entry(_ line: String) -> String { UnrealStartupMovies.renderSection + ":" + line }

    /// `ours` with the lines whose setting it does not name already.
    private static func merged(into ours: String) -> String {
        let missing = lines.filter { line -> Bool in
            let name = String(line.prefix { $0 != "=" })
            return !ours.contains(":" + name + "=")
        }
        return ([ours] + missing.map(entry)).joined(separator: ",")
    }

    /// The launch arguments with the settings. iDeck's own switch is extended (a game's
    /// line there wins); a player's own "-ini:Engine:" is left alone.
    static func adding(to arguments: [String]) -> [String] {
        var result = arguments
        if let index = result.firstIndex(where: { $0.lowercased().hasPrefix(prefix) }) {
            if result[index].hasPrefix(UnrealStartupMovies.iniSwitch) { result[index] = merged(into: result[index]) }
        } else {
            result.append("-ini:Engine:" + lines.map(entry).joined(separator: ","))
        }
        return result
    }

    /// The same for the one-string arguments of a start through Steam.
    static func adding(to arguments: String) -> String {
        let own = UnrealStartupMovies.iniSwitch
        if arguments.contains(own) { return arguments.replacingOccurrences(of: own, with: merged(into: own)) }
        if arguments.lowercased().contains(prefix) { return arguments }
        let added = "-ini:Engine:" + lines.map(entry).joined(separator: ",")
        return arguments.isEmpty ? added : arguments + " " + added
    }

    /// An Unreal game's folder: Engine beside the project's Binaries and Content.
    static func isUnrealFolder(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("Engine").path)
            && UnrealStartupMovies.projectName(in: folder) != nil
    }
}
