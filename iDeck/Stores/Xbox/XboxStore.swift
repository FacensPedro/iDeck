// XboxStore.swift
// The Xbox tab: the signed-in account's PC games (those it has played) and the PC
// Game Pass catalog. Listing only: iDeck cannot download or start Xbox packages.

import Combine
import Foundation
import Security
import SwiftUI
import WebKit

struct XboxGame: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let cover: URL?
}

/// Microsoft's own sign-in and Xbox Live endpoints, with the Xbox app's public client id.
enum XboxAPI {
    static let clientID = "000000004C12AE6F"
    static let redirect = "https://login.live.com/oauth20_desktop.srf"
    static let scope = "service::user.auth.xboxlive.com::MBI_SSL"
    /// Game Pass "All PC Games".
    static let pcGamePassList = "fdd9e2a7-0fee-49f6-ad69-4354098401ff"

    static var signInURL: URL {
        var parts = URLComponents(string: "https://login.live.com/oauth20_authorize.srf")!
        parts.queryItems = [.init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
                            .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: scope)]
        return parts.url!
    }

    struct Token: Decodable, Sendable { let access_token: String; let refresh_token: String }
    struct Session: Sendable { let authorization: String; let xuid: String; let gamertag: String }

    static func token(_ fields: [String: String]) async throws -> Token {
        var request = URLRequest(url: URL(string: "https://login.live.com/oauth20_token.srf")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = (fields.merging(["client_id": clientID, "redirect_uri": redirect, "scope": scope]) { value, _ in value })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        // "+" means a space in a form body, so a literal one is escaped.
        request.httpBody = body.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return try JSONDecoder().decode(Token.self, from: try await send(request))
    }

    static func session(accessToken: String) async throws -> Session {
        let user = try await post("https://user.auth.xboxlive.com/user/authenticate", [
            "RelyingParty": "http://auth.xboxlive.com", "TokenType": "JWT",
            "Properties": ["AuthMethod": "RPS", "SiteName": "user.auth.xboxlive.com", "RpsTicket": accessToken],
        ])
        guard let userToken = user["Token"] as? String else { throw URLError(.userAuthenticationRequired) }
        let xsts = try await post("https://xsts.auth.xboxlive.com/xsts/authorize", [
            "RelyingParty": "http://xboxlive.com", "TokenType": "JWT",
            "Properties": ["UserTokens": [userToken], "SandboxId": "RETAIL"],
        ])
        guard let token = xsts["Token"] as? String,
              let claims = ((xsts["DisplayClaims"] as? [String: Any])?["xui"] as? [[String: Any]])?.first,
              let hash = claims["uhs"] as? String, let xuid = claims["xid"] as? String
        else { throw URLError(.userAuthenticationRequired) }
        return Session(authorization: "XBL3.0 x=\(hash);\(token)", xuid: xuid, gamertag: claims["gtg"] as? String ?? "Xbox")
    }

    /// The PC games in the account's title history.
    static func played(_ session: Session) async throws -> [XboxGame] {
        var request = URLRequest(url: URL(string: "https://titlehub.xboxlive.com/users/xuid(\(session.xuid))/titles/titlehistory/decoration/image?maxItems=1000")!)
        for (field, value) in ["Authorization": session.authorization, "x-xbl-contract-version": "2",
                               "x-xbl-client-name": "XboxApp", "x-xbl-client-type": "UWA",
                               "Accept-Language": Locale.preferredLanguages.first ?? "en-US"] {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let json = try object(try await send(request))
        return (json["titles"] as? [[String: Any]] ?? []).compactMap { title in
            guard title["type"] as? String == "Game", (title["devices"] as? [String])?.contains("PC") == true,
                  let id = title["titleId"] as? String, let name = title["name"] as? String else { return nil }
            return XboxGame(id: id, title: name, cover: secure(title["displayImage"] as? String))
        }
    }

    /// The public PC Game Pass catalog; no account is needed.
    static func gamePass() async throws -> [XboxGame] {
        let language = Locale.preferredLanguages.first ?? "en-US"
        let market = Locale.current.region?.identifier ?? "US"
        let list = URL(string: "https://catalog.gamepass.com/sigls/v2?id=\(pcGamePassList)&language=\(language)&market=\(market)")!
        let entries = try JSONSerialization.jsonObject(with: try await send(URLRequest(url: list))) as? [[String: Any]] ?? []
        let ids = entries.compactMap { $0["id"] as? String }
        var games: [XboxGame] = []
        for start in stride(from: 0, to: ids.count, by: 20) {
            let chunk = ids[start..<min(start + 20, ids.count)].joined(separator: ",")
            let url = URL(string: "https://displaycatalog.mp.microsoft.com/v7.0/products?bigIds=\(chunk)&market=\(market)&languages=\(language)")!
            let json = try object(try await send(URLRequest(url: url)))
            for product in json["Products"] as? [[String: Any]] ?? [] {
                guard let id = product["ProductId"] as? String,
                      let properties = (product["LocalizedProperties"] as? [[String: Any]])?.first,
                      let title = properties["ProductTitle"] as? String else { continue }
                let images = properties["Images"] as? [[String: Any]] ?? []
                let poster = images.first { $0["ImagePurpose"] as? String == "Poster" } ?? images.first
                games.append(XboxGame(id: id, title: title, cover: secure(poster?["Uri"] as? String)))
            }
        }
        return games
    }

    /// Store image addresses come without a scheme, or as plain http.
    static func secure(_ address: String?) -> URL? {
        guard var address else { return nil }
        if address.hasPrefix("//") { address = "https:" + address }
        if address.hasPrefix("http://") { address = "https://" + address.dropFirst(7) }
        return URL(string: address)
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return json
    }

    private static func post(_ address: String, _ body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "x-xbl-contract-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try object(try await send(request))
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 400 || http.statusCode == 401 { throw URLError(.userAuthenticationRequired) }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}

/// Only the refresh token is kept, in the Keychain.
private enum XboxKeychain {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "ideck.xbox.login", kSecAttrAccount: "refresh"]
    }
    static func save(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData] = Data(token.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
    static func load() -> String? {
        var item = query
        item[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}

@MainActor final class XboxLibraryModel: ObservableObject {
    static let shared = XboxLibraryModel()

    @Published private(set) var signedIn = XboxKeychain.load() != nil
    @Published private(set) var gamertag = ""
    @Published private(set) var played: [XboxGame] = []
    @Published private(set) var gamePass: [XboxGame] = []
    @Published private(set) var loading = false
    @Published var error: String?

    private init() {}

    func finishSignIn(code: String) {
        load { try await XboxAPI.token(["grant_type": "authorization_code", "code": code]) }
    }

    func refresh() {
        if let token = XboxKeychain.load() {
            load { try await XboxAPI.token(["grant_type": "refresh_token", "refresh_token": token]) }
        } else {
            load(nil)
        }
    }

    func signOut() {
        XboxKeychain.clear()
        signedIn = false
        gamertag = ""
        played = []
    }

    private func load(_ token: (@Sendable () async throws -> XboxAPI.Token)?) {
        guard !loading else { return }
        loading = true
        error = nil
        Task {
            do {
                if let token {
                    let value = try await token()
                    XboxKeychain.save(value.refresh_token)
                    signedIn = true
                    let session = try await XboxAPI.session(accessToken: value.access_token)
                    gamertag = session.gamertag
                    played = try await XboxAPI.played(session)
                }
                if gamePass.isEmpty { gamePass = try await XboxAPI.gamePass() }
            } catch {
                self.error = error.localizedDescription
                AppLog.record("[xbox] library failed: \(error.localizedDescription)")
            }
            loading = false
        }
    }
}

/// Microsoft's sign-in page; iDeck only reads the code it returns.
private struct XboxSignInWebView: UIViewRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Delegate { Delegate(onCode: onCode) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: XboxAPI.signInURL))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Delegate: NSObject, WKNavigationDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.absoluteString.hasPrefix(XboxAPI.redirect),
                  let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            onCode(code)
        }
    }
}

struct XboxStoreView: View {
    @ObservedObject private var model = XboxLibraryModel.shared
    @State private var search = ""
    @State private var signingIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "xbox.logo").font(.title2).foregroundStyle(.green)
                Text(model.signedIn ? model.gamertag : "Xbox").font(.headline)
                Spacer()
                if model.signedIn {
                    Button(tr("Sign out"), role: .destructive) { model.signOut() }
                } else {
                    Button(tr("Sign in")) { signingIn = true }.buttonStyle(.borderedProminent).tint(.green)
                }
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.loading)
                    .accessibilityLabel(tr("Refresh"))
            }
            Text(tr("Xbox games are listed only: iDeck cannot download or start them."))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(tr("Search your games"), text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            if model.loading { ProgressView().tint(.white) }
            if let error = model.error { Text(error).font(.caption).foregroundStyle(.orange) }
            if model.signedIn { section(tr("Played on this account"), model.played) }
            section("PC Game Pass", model.gamePass)
        }
        .task { if model.gamePass.isEmpty { model.refresh() } }
        .sheet(isPresented: $signingIn) {
            NavigationStack {
                XboxSignInWebView { code in
                    signingIn = false
                    model.finishSignIn(code: code)
                }
                .ignoresSafeArea(edges: .bottom)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { signingIn = false } }
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ games: [XboxGame]) -> some View {
        let shown = games.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if !shown.isEmpty {
            Text(title).font(.title3.weight(.bold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 14)], spacing: 16) {
                ForEach(shown) { game in
                    VStack(spacing: 6) {
                        Color.white.opacity(0.07)
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .overlay {
                                AsyncImage(url: game.cover) { image in image.resizable().scaledToFill() }
                                    placeholder: { Image(systemName: "xbox.logo").foregroundStyle(.secondary) }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(game.title).font(.caption.weight(.semibold)).lineLimit(2, reservesSpace: true)
                            .multilineTextAlignment(.center)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
