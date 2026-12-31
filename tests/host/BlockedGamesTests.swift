import Foundation

@main
struct BlockedGamesTests {
    static func main() throws {
        precondition(BlockedGames.blocks(program: nil, steamAppID: 837470))
        precondition(!BlockedGames.blocks(program: nil, steamAppID: 440))
        precondition(BlockedGames.blocks(program: URL(fileURLWithPath: "/games/Untitled Goose Game/Untitled.exe")))
        precondition(BlockedGames.blocks(program: URL(fileURLWithPath: "/games/x/hypergunsport.exe")))
        precondition(!BlockedGames.blocks(program: URL(fileURLWithPath: "/games/Big Walker/Game.exe")))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Untitled_Data"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let program = root.appendingPathComponent("Untitled.exe")
        precondition(!BlockedGames.blocks(program: program))
        try "House House\nUntitled".write(to: root.appendingPathComponent("Untitled_Data/app.info"), atomically: true, encoding: .utf8)
        precondition(BlockedGames.blocks(program: program))
        print("PASS: blocked games")
    }
}
