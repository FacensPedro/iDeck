import SwiftUI

/// A titled group on a game's details page, drawn like an inset grouped
/// section in Settings: a small header, rounded rows, an optional footer.
struct DetailCard<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.footnote)
                .foregroundColor(Color(white: 0.56))
                .padding(.horizontal, 16)
            VStack(spacing: 0) {
                content
            }
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundColor(Color(white: 0.56))
                    .padding(.horizontal, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The colored rounded-square icon used by Settings rows.
struct DetailIcon: View {
    let systemImage: String
    let color: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// One row of a DetailCard: an optional icon and a label on the left, a
/// control or value on the right.
struct DetailRow<Trailing: View>: View {
    let title: String
    var showsDivider = true
    var icon: String? = nil
    var iconColor: Color = .gray
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let icon {
                    DetailIcon(systemImage: icon, color: iconColor)
                }
                Text(title)
                    .foregroundColor(.white)
                    .lineLimit(2)
                Spacer(minLength: 8)
                trailing
            }
            .frame(minHeight: 48)
            .padding(.horizontal, 16)
            if showsDivider {
                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.leading, icon == nil ? 16 : 56)
            }
        }
    }
}

/// A row with a menu picker of plain string choices.
struct DetailPickerRow: View {
    let title: String
    @Binding var selection: String
    let choices: [String]
    var showsDivider = true
    var icon: String? = nil
    var iconColor: Color = .gray
    /// The shown name of a choice; tr(choice) when nil.
    var label: ((String) -> String)? = nil

    var body: some View {
        DetailRow(title: title, showsDivider: showsDivider, icon: icon, iconColor: iconColor) {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.self) { Text(label?($0) ?? tr($0)).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(.gray)
            .labelsHidden()
        }
    }
}

/// A row with a switch.
struct DetailToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var showsDivider = true
    var icon: String? = nil
    var iconColor: Color = .gray

    var body: some View {
        DetailRow(title: title, showsDivider: showsDivider, icon: icon, iconColor: iconColor) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(.green)
        }
    }
}

/// A row showing a read-only value, like LabeledContent in Settings.
struct DetailValueRow: View {
    let title: String
    let value: String
    var showsDivider = true
    var icon: String? = nil
    var iconColor: Color = .gray

    var body: some View {
        DetailRow(title: title, showsDivider: showsDivider, icon: icon, iconColor: iconColor) {
            Text(value)
                .foregroundColor(Color(white: 0.56))
                .lineLimit(1)
        }
    }
}

/// A full-width tappable row, like a Button inside a Settings Form.
struct DetailButtonRow: View {
    let title: String
    var systemImage: String? = nil
    var role: ButtonRole? = nil
    var showsDivider = true
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(role: role, action: action) {
                HStack(spacing: 10) {
                    if let systemImage { Image(systemName: systemImage) }
                    Text(title)
                    Spacer()
                }
                .foregroundColor(role == .destructive ? .red : .blue)
                .frame(minHeight: 48)
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsDivider {
                Divider().background(Color.white.opacity(0.08)).padding(.leading, 16)
            }
        }
    }
}

/// A small status capsule under a game's title.
struct DetailChip: View {
    let text: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

// MARK: - Steam achievements

/// A Steam game's achievements as the Steam store shows them: how many there are and
/// the ones Valve highlights, with their names (in iDeck's language when the game has
/// it) and icons. Read from the store's public app details, no account needed.
struct SteamAchievementSummary: Equatable {
    struct Item: Equatable { let name: String; let icon: URL? }
    let total: Int
    let highlighted: [Item]
}

actor SteamAchievementStore {
    static let shared = SteamAchievementStore()
    private var cache: [String: SteamAchievementSummary?] = [:]

    /// Steam's language name for iDeck's language.
    static var storeLanguage: String {
        switch AppLanguage.currentCode {
        case "pt": return "brazilian"
        case "es": return "latam"
        default: return "english"
        }
    }

    static func parse(_ data: Data, appID: UInt32) -> SteamAchievementSummary? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = root[String(appID)] as? [String: Any], entry["success"] as? Bool == true,
              let details = entry["data"] as? [String: Any],
              let achievements = details["achievements"] as? [String: Any],
              let total = (achievements["total"] as? NSNumber)?.intValue, total > 0 else { return nil }
        let items = (achievements["highlighted"] as? [[String: Any]] ?? []).compactMap { item -> SteamAchievementSummary.Item? in
            guard let name = item["name"] as? String, !name.isEmpty else { return nil }
            return .init(name: name, icon: (item["path"] as? String).flatMap(URL.init(string:)))
        }
        return SteamAchievementSummary(total: total, highlighted: items)
    }

    func summary(appID: UInt32) async -> SteamAchievementSummary? {
        let language = Self.storeLanguage
        let key = "\(appID)-\(language)"
        if let cached = cache[key] { return cached }
        var components = URLComponents(string: "https://store.steampowered.com/api/appdetails")!
        components.queryItems = [URLQueryItem(name: "appids", value: String(appID)),
                                 URLQueryItem(name: "filters", value: "achievements"),
                                 URLQueryItem(name: "l", value: language)]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let summary = Self.parse(data, appID: appID)
        cache[key] = summary
        return summary
    }
}

/// One of a Steam game's achievements on its page, and whether this account has it.
struct SteamPlayerAchievement: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let icon: URL?
    let lockedIcon: URL?
    var unlocked: Bool
}

extension SteamAchievementStore {
    /// Every achievement of the game, from Steam's public list (names in iDeck's
    /// language), marked with the signed-in account's unlocks. nil when Steam did not
    /// give the list. `known` is false when the unlocks could not be read (not signed
    /// in, or the account's game details are hidden and the sign-in was refused).
    func playerAchievements(appID: UInt32) async -> (items: [SteamPlayerAchievement], known: Bool)? {
        var components = URLComponents(string: "https://api.steampowered.com/IPlayerService/GetGameAchievements/v1/")!
        components.queryItems = [URLQueryItem(name: "appid", value: String(appID)),
                                 URLQueryItem(name: "language", value: Self.storeLanguage)]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              var items = Self.parseGameAchievements(data, appID: appID), !items.isEmpty else { return nil }
        guard let unlocked = await unlockedNames(appID: appID) else { return (items, false) }
        for index in items.indices { items[index].unlocked = unlocked.contains(items[index].id.lowercased()) }
        // Unlocked first, each group in the game's order.
        let ordered = items.filter(\.unlocked) + items.filter { !$0.unlocked }
        return (ordered, true)
    }

    static func parseGameAchievements(_ data: Data, appID: UInt32) -> [SteamPlayerAchievement]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let list = response["achievements"] as? [[String: Any]] else { return nil }
        func image(_ name: Any?) -> URL? {
            guard let name = name as? String, !name.isEmpty else { return nil }
            if name.hasPrefix("http") { return URL(string: name) }
            return URL(string: "https://cdn.fastly.steamstatic.com/steamcommunity/public/images/apps/\(appID)/\(name)")
        }
        return list.compactMap { item in
            guard let id = item["internal_name"] as? String, !id.isEmpty else { return nil }
            let name = (item["localized_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            return SteamPlayerAchievement(id: id, name: name, detail: item["localized_desc"] as? String ?? "",
                                          icon: image(item["icon"]), lockedIcon: image(item["icon_gray"]),
                                          unlocked: false)
        }
    }

    /// The API names (lower case) of the achievements the account unlocked, from its
    /// Steam Community stats page, or nil when they could not be read.
    static func parseUnlocked(_ xml: String) -> Set<String>? {
        guard xml.contains("<playerstats>") else { return nil }
        var names = Set<String>()
        for block in xml.components(separatedBy: "<achievement ").dropFirst() {
            guard block.hasPrefix("closed=\"1\""),
                  let start = block.range(of: "<apiname>"), let end = block.range(of: "</apiname>"),
                  start.upperBound <= end.lowerBound else { continue }
            var name = String(block[start.upperBound..<end.lowerBound])
            name = name.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
            names.insert(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        return names
    }

    private func unlockedNames(appID: UInt32) async -> Set<String>? {
        guard let tokens = SteamTokenStore().loadTokens(),
              let steamID = (try? MadeiraDock.subject(tokens.refreshToken)) else { return nil }
        let url = URL(string: "https://steamcommunity.com/profiles/\(steamID)/stats/\(appID)/achievements/?xml=1&l=\(Self.storeLanguage)")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpShouldHandleCookies = false
        // The sign-in opens the account's own page even when its game details are private.
        if let token = await webAccessToken(steamID: steamID, tokens: tokens) {
            request.setValue("steamLoginSecure=\(steamID)%7C%7C\(token)", forHTTPHeaderField: "Cookie")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else {
            AppLog.record("[achievements] unlocks not read for app \(appID)")
            return nil
        }
        return Self.parseUnlocked(text)
    }

    /// The stored access token while it is valid, else a new one from the refresh token.
    private func webAccessToken(steamID: UInt64, tokens: SteamTokenStore.StoredTokens) async -> String? {
        if !tokens.accessToken.isEmpty, let expiry = SteamSignIn.expiry(of: tokens.accessToken),
           expiry > Date().addingTimeInterval(60) {
            return tokens.accessToken
        }
        var request = URLRequest(url: URL(string: "https://api.steampowered.com/IAuthenticationService/GenerateAccessTokenForApp/v1/")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "refresh_token", value: tokens.refreshToken),
                           URLQueryItem(name: "steamid", value: String(steamID))]
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["response"] as? [String: Any],
              let token = body["access_token"] as? String, !token.isEmpty else { return nil }
        return token
    }
}

/// The achievements page of a Steam game: every achievement, with a trophy on the
/// right of the ones this account unlocked (3.3.1). Only the highlighted ones, with
/// no unlocks, when Steam does not give the full list.
struct SteamAchievementsCard: View {
    let appID: UInt32
    /// On the achievements page: say so when the game has none, instead of hiding.
    var showsEmpty = false
    @State private var list: [SteamPlayerAchievement]?
    @State private var known = false
    @State private var summary: SteamAchievementSummary?
    @State private var loaded = false
    @State private var finished = false

    var body: some View {
        Group {
            if let list {
                DetailCard(title: tr("Achievements"), footer: footer(list)) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                        row(item, last: index == list.count - 1)
                    }
                }
            } else if let summary {
                DetailCard(title: tr("Achievements"),
                           footer: tr("%d achievements in this game. The highlighted ones are shown.", summary.total)) {
                    ForEach(Array(summary.highlighted.enumerated()), id: \.offset) { index, item in
                        row(SteamPlayerAchievement(id: String(index), name: item.name, detail: "", icon: item.icon,
                                                   lockedIcon: nil, unlocked: false),
                            last: index == summary.highlighted.count - 1)
                    }
                    if summary.highlighted.isEmpty {
                        DetailRow(title: tr("%d achievements", summary.total), showsDivider: false) { EmptyView() }
                    }
                }
            } else if showsEmpty && finished {
                DetailCard(title: tr("Achievements")) {
                    DetailRow(title: tr("This game has no achievements on Steam."), showsDivider: false) { EmptyView() }
                }
            } else if showsEmpty {
                // The page used to stay blank while Steam answered.
                DetailCard(title: tr("Achievements")) {
                    DetailRow(title: tr("Loading achievements..."), showsDivider: false) { ProgressView() }
                }
            }
        }
        .task(id: appID) {
            guard !loaded else { return }
            loaded = true
            if let result = await SteamAchievementStore.shared.playerAchievements(appID: appID) {
                list = result.items
                known = result.known
            } else {
                summary = await SteamAchievementStore.shared.summary(appID: appID)
            }
            finished = true
        }
    }

    private func footer(_ list: [SteamPlayerAchievement]) -> String {
        guard known else { return tr("Sign in to Steam, with your game details public, to see which ones you unlocked.") }
        return tr("%d of %d unlocked.", list.filter(\.unlocked).count, list.count)
    }

    private func row(_ item: SteamPlayerAchievement, last: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AsyncImage(url: item.unlocked || !known ? item.icon : (item.lockedIcon ?? item.icon)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color(white: 0.2)
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .foregroundColor(.white)
                        .lineLimit(2)
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .font(.footnote)
                            .foregroundColor(Color(white: 0.56))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if item.unlocked {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.yellow)
                        .accessibilityLabel(tr("Unlocked"))
                }
            }
            .frame(minHeight: 52)
            .padding(.horizontal, 16)
            if !last {
                Divider().background(Color.white.opacity(0.08)).padding(.leading, 64)
            }
        }
    }
}

/// "Game language" on a game's page: Automatic (iDeck's language) or one of the
/// languages the store lists for the game. Steam says per language whether it has
/// voices and subtitles, and the choice shows it ("Audio + subtitles"). A store that
/// lists no languages offers the usual set. The store installs or passes that one
/// language; the game uses it for voices and subtitles when it has them.
struct GameLanguageCard: View {
    let profileID: String
    /// BCP 47 tags the store lists for the game; nil when it lists none.
    let available: [String]?
    var audio: Set<String> = []
    var subtitles: Set<String> = []
    /// Called after a new choice is saved, so the store can fetch that language's files.
    var onChosen: ((String?) -> Void)? = nil
    @State private var selection = "automatic"

    /// Portuguese (Brazil), Spanish and English only, and only those the game has: a
    /// language the store does not list is not offered (Fallout: New Vegas has no
    /// Portuguese). With no list from the store, only English.
    private var tags: [String] {
        let offered = GameLanguage.supported
        guard let available, !available.isEmpty else { return ["en-US"] }
        let listed = Set(available.map { $0.lowercased() })
        return offered.filter { tag in
            let lower = tag.lowercased()
            return listed.contains(lower) || listed.contains(String(lower.prefix(2)))
                || listed.contains { $0.hasPrefix(String(lower.prefix(2)) + "-") }
        }
    }

    /// The saved choice when it is still offered, else Automatic: a tag the menu does not
    /// list left the menu with no title.
    private func savedSelection() -> String {
        guard let saved = GameLanguage.choice(profileID) else { return "automatic" }
        return tags.first { $0.lowercased() == saved.lowercased() } ?? "automatic"
    }

    private func label(_ tag: String) -> String {
        let name = GameLanguage.name(tag)
        guard !audio.isEmpty || !subtitles.isEmpty else { return name }
        let lower = tag.lowercased()
        let hasAudio = audio.contains { $0.lowercased() == lower }
        let hasSubtitles = subtitles.contains { $0.lowercased() == lower }
        switch (hasAudio, hasSubtitles) {
        case (true, true): return name + " — " + tr("Audio + subtitles")
        case (true, false): return name + " — " + tr("Audio")
        case (false, true): return name + " — " + tr("Subtitles")
        default: return name + " — " + tr("Interface")
        }
    }

    var body: some View {
        DetailCard(title: tr("Game language")) {
            DetailRow(title: tr("Language"), showsDivider: false, icon: "globe", iconColor: .blue) {
                Picker(tr("Language"), selection: $selection) {
                    Text(tr("Automatic")).tag("automatic")
                    ForEach(tags, id: \.self) { Text(label($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(.gray)
                .labelsHidden()
            }
        }
        .task(id: profileID + "|" + tags.joined(separator: ",")) { selection = savedSelection() }
        .onChange(of: selection) { _, chosen in
            let tag = chosen == "automatic" ? nil : chosen
            guard tag != GameLanguage.choice(profileID) else { return }
            GameLanguage.choose(profileID, tag)
            onChosen?(tag)
        }
    }
}
