import Foundation

@main
struct SteamGameProcessTests {
    static func main() throws {
        let log = #"""
        0024:err:process:NtCreateUserProcess NtCreateUserProcess: image=L"C:\\windows\\system32\\dockhost.exe" cmdline=L""
        NtCreateUserProcess: image=L"\\??\\C:\\Program Files (x86)\\Steam\\steamapps\\common\\Spyro\\Spyro.exe" cmdline=L""
        NtCreateUserProcess: image=L"C:\\Program Files (x86)\\Steam\\steamapps\\common\\Spyro\\Falcon\\Binaries\\Win64\\Spyro-Win64-Shipping.exe" cmdline=L""
        NtCreateUserProcess: image=L"C:\\Program Files (x86)\\Steam\\steamapps\\common\\Spyro\\CrashReportClient.exe" cmdline=L""
        NtCreateUserProcess: image=L"C:\\Program Files (x86)\\Steam\\steamapps\\common\\Cut"...
        """#
        let images = SteamGameProcess.images(inLog: log)
        precondition(images.count == 4)
        precondition(images[0] == #"C:\windows\system32\dockhost.exe"#)
        precondition(images[1].hasPrefix(#"C:\Program"#))
        precondition(SteamGameProcess.gameImage(images, gameFolderName: "spyro")
            == ["Falcon", "Binaries", "Win64", "Spyro-Win64-Shipping.exe"])
        precondition(SteamGameProcess.gameImage(Array(images.prefix(2)), gameFolderName: "Spyro") == ["Spyro.exe"])
        precondition(SteamGameProcess.gameImage(images, gameFolderName: "Other") == nil)
        precondition(SteamGameProcess.relativePath(#"C:\steamapps\common\A\..\b.exe"#, gameFolderName: "A") == nil)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Spyro")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Bin"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: folder.appendingPathComponent("Bin/Game.exe"))
        let program = SteamGameProcess.resolve(["bin", "game.exe"], in: folder)!
        precondition(program.lastPathComponent == "Game.exe")
        let defaults = UserDefaults(suiteName: "SteamGameProcessTests")!
        SteamGameProcess.remember(program, folder: folder, profileID: "steam:1", defaults: defaults)
        precondition(SteamGameProcess.remembered(folder: folder, profileID: "steam:1", defaults: defaults)?.lastPathComponent == "Game.exe")
        precondition(SteamGameProcess.remembered(folder: folder, profileID: "steam:2", defaults: defaults) == nil)
        defaults.removePersistentDomain(forName: "SteamGameProcessTests")
        print("PASS: Steam game process")
    }
}
