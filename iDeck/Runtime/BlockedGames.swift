// BlockedGames: games iDeck does not start. Those of Necrosoft Games and of House
// House (Untitled Goose Game). A game is recognised by its Steam App ID, by the
// name of its program or folder, or by the company a Unity game names in
// <program>_Data/app.info.

import Foundation

enum BlockedGames {
    static let companies = ["Necrosoft Games", "Necrosoft", "House House"]

    static let steamAppIDs: Set<UInt32> = [
        // Necrosoft Games
        704110,   // Gunhouse
        1663250,  // Hyper Gunsport
        1900250,  // Demonschool
        4820500,  // Demonschool - Puzzle Killers
        // House House
        362380,   // Push Me Pull You
        837470,   // Untitled Goose Game
        1478500,  // Big Walk
    ]

    /// Compared whole, without case, spaces or punctuation.
    static let titles = ["Gunhouse", "Hyper Gunsport", "Demonschool", "Oh, Deer!", "Oh Deer Diamond",
                         "November Reign", "Those Who Dwell In Shadows", "Push Me Pull You",
                         "Untitled Goose Game", "Goose Game", "Big Walk"]

    static let message = "iDeck does not run games by Necrosoft Games or House House."

    private static func plain(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
    }

    static func blocks(program: URL?, folder: URL? = nil, steamAppID: UInt32? = nil) -> Bool {
        if let steamAppID, steamAppIDs.contains(steamAppID) { return true }
        let blocked = Set(titles.map(plain))
        var names = folder?.pathComponents.suffix(2).map { $0 } ?? []
        if let program {
            names.append(program.deletingPathExtension().lastPathComponent)
            names += program.deletingLastPathComponent().pathComponents.suffix(4)
        }
        if names.contains(where: { blocked.contains(plain($0)) }) { return true }
        return program.map(namesBlockedCompany) ?? false
    }

    /// Unity writes the company and product names on the first two lines of app.info.
    private static func namesBlockedCompany(_ program: URL) -> Bool {
        let info = program.deletingLastPathComponent()
            .appendingPathComponent(program.deletingPathExtension().lastPathComponent + "_Data")
            .appendingPathComponent("app.info")
        guard let text = try? String(contentsOf: info, encoding: .utf8),
              let company = text.split(whereSeparator: \.isNewline).first else { return false }
        return companies.map(plain).contains(plain(String(company)))
    }
}
