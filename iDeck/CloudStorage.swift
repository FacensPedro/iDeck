import AuthenticationServices
import CryptoKit
import Foundation
import Security
import SwiftUI
import UIKit

enum CloudDownloadMode: String, CaseIterable, Identifiable {
    case device
    case cloud

    var id: String { rawValue }
    var title: String {
        switch self {
        case .device: return tr("Download on this device")
        case .cloud: return tr("Download to cloud storage only")
        }
    }
}

enum CloudStorageProvider: String, CaseIterable, Identifiable {
    case dropbox
    case googleDrive = "google-drive"
    case oneDrive = "onedrive"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dropbox: return "Dropbox"
        case .googleDrive: return "Google Drive"
        case .oneDrive: return "OneDrive"
        }
    }

    var symbol: String {
        switch self {
        case .dropbox: return "shippingbox"
        case .googleDrive: return "g.circle"
        case .oneDrive: return "cloud"
        }
    }

    var callbackScheme: String {
        switch self {
        case .dropbox: return "ideck-dropbox"
        case .googleDrive: return CloudOAuthConfiguration.googleCallbackScheme
        case .oneDrive: return "msauth.com.ideck.ideck"
        }
    }

    var redirectURI: String {
        switch self {
        case .dropbox: return "ideck-dropbox://oauth2redirect"
        case .googleDrive: return CloudOAuthConfiguration.googleRedirectURI
        case .oneDrive: return "msauth.com.ideck.ideck://auth"
        }
    }
}

struct CloudOAuthTokens: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var accountName: String
}

private enum CloudOAuthConfiguration {
    private static func value(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func infoKey(_ provider: CloudStorageProvider) -> String {
        switch provider {
        case .dropbox: return "IDECKCloudDropboxAppKey"
        case .googleDrive: return "IDECKCloudGoogleClientID"
        case .oneDrive: return "IDECKCloudMicrosoftClientID"
        }
    }

    /// The ID the build carries wins; without one, the ID pasted in Settings.
    static func storedKey(_ provider: CloudStorageProvider) -> String { "cloud.clientID." + provider.rawValue }

    static func isInBuild(_ provider: CloudStorageProvider) -> Bool { !value(infoKey(provider)).isEmpty }

    private static func identifier(_ provider: CloudStorageProvider) -> String {
        let built = value(infoKey(provider))
        if !built.isEmpty { return built }
        return (UserDefaults.standard.string(forKey: storedKey(provider)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var dropboxAppKey: String { identifier(.dropbox) }
    static var googleClientID: String { identifier(.googleDrive) }
    static var googleRedirectURI: String {
        let scheme = googleCallbackScheme
        return scheme.isEmpty ? "" : "\(scheme):/oauth2redirect"
    }
    static var googleCallbackScheme: String {
        // The reversed client ID, as scripts/build_ipa.sh derives it. The sign-in
        // sheet catches this scheme itself, so a pasted ID needs no Info.plist entry.
        let suffix = ".apps.googleusercontent.com"
        let client = googleClientID
        guard client.hasSuffix(suffix), client.count > suffix.count else { return "" }
        return "com.googleusercontent.apps." + client.dropLast(suffix.count)
    }
    static var microsoftClientID: String { identifier(.oneDrive) }

    static func isConfigured(_ provider: CloudStorageProvider) -> Bool {
        switch provider {
        case .dropbox:
            return !dropboxAppKey.isEmpty
        case .googleDrive:
            return !googleClientID.isEmpty && !googleRedirectURI.isEmpty &&
                !googleCallbackScheme.isEmpty
        case .oneDrive:
            return !microsoftClientID.isEmpty
        }
    }

    static func clientID(_ provider: CloudStorageProvider) -> String {
        switch provider {
        case .dropbox: return dropboxAppKey
        case .googleDrive: return googleClientID
        case .oneDrive: return microsoftClientID
        }
    }
}

private enum CloudTokenStore {
    private static let service = "com.ideck.cloud-storage"

    static func load(_ provider: CloudStorageProvider) -> CloudOAuthTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(CloudOAuthTokens.self, from: data)
    }

    @discardableResult
    static func save(_ tokens: CloudOAuthTokens, for provider: CloudStorageProvider) -> Bool {
        guard let data = try? JSONEncoder().encode(tokens) else { return false }
        delete(provider)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ provider: CloudStorageProvider) {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue
        ] as CFDictionary)
    }
}

private enum CloudOAuthError: LocalizedError {
    case notConfigured
    case cancelled
    case callback
    case invalidResponse
    case http(Int)
    case tokenNotSaved
    case accountUnavailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return tr("This cloud provider is not configured in this iDeck build.")
        case .cancelled:
            return tr("Cloud sign-in was cancelled.")
        case .callback:
            return tr("The cloud provider returned an invalid sign-in response.")
        case .invalidResponse:
            return tr("The cloud provider returned an unexpected response.")
        case .http(let status):
            return tr("Cloud provider request failed (HTTP %d).", status)
        case .tokenNotSaved:
            return tr("The cloud account was connected, but iDeck could not save its token in Keychain.")
        case .accountUnavailable:
            return tr("The cloud account is unavailable. Sign in again.")
        }
    }
}

@MainActor
private final class CloudOAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = CloudOAuthSession()
    private var session: ASWebAuthenticationSession?

    func authorize(url: URL, callbackScheme: String) async throws -> URL {
        session?.cancel()
        return try await withCheckedThrowingContinuation { continuation in
            let authentication = ASWebAuthenticationSession(
                url: url,
                callback: .customScheme(callbackScheme)
            ) { [weak self] callbackURL, error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.session = nil
                        if let callbackURL {
                            continuation.resume(returning: callbackURL)
                        } else if let authError = error as? ASWebAuthenticationSessionError,
                                  authError.code == .canceledLogin {
                            continuation.resume(throwing: CloudOAuthError.cancelled)
                        } else {
                            continuation.resume(throwing: error ?? CloudOAuthError.cancelled)
                        }
                    }
                }
            }
            authentication.presentationContextProvider = self
            authentication.prefersEphemeralWebBrowserSession = false
            session = authentication
            guard authentication.start() else {
                session = nil
                continuation.resume(throwing: CloudOAuthError.callback)
                return
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        }
    }
}

@MainActor
final class CloudStorageManager: ObservableObject {
    static let shared = CloudStorageManager()

    static let modeKey = "downloads.storageMode"
    static let providerKey = "downloads.cloudProvider"

    @Published var downloadMode: CloudDownloadMode {
        didSet { UserDefaults.standard.set(downloadMode.rawValue, forKey: Self.modeKey) }
    }
    @Published var selectedProvider: CloudStorageProvider {
        didSet { UserDefaults.standard.set(selectedProvider.rawValue, forKey: Self.providerKey) }
    }
    @Published private(set) var accountNames: [String: String] = [:]
    @Published private(set) var connectingProvider: CloudStorageProvider?
    @Published var lastError: String?

    private var tokens: [CloudStorageProvider: CloudOAuthTokens] = [:]

    private init() {
        downloadMode = CloudDownloadMode(rawValue:
            UserDefaults.standard.string(forKey: Self.modeKey) ?? "") ?? .device
        let savedProvider = UserDefaults.standard.string(forKey: Self.providerKey) ?? ""
        selectedProvider = CloudStorageProvider(rawValue: savedProvider) ?? .dropbox
        if savedProvider == "icloud" {
            UserDefaults.standard.set(CloudStorageProvider.dropbox.rawValue, forKey: Self.providerKey)
        }
        for provider in CloudStorageProvider.allCases {
            if let tokens = CloudTokenStore.load(provider) {
                self.tokens[provider] = tokens
                accountNames[provider.rawValue] = tokens.accountName
            }
        }
    }

    func isConfigured(_ provider: CloudStorageProvider) -> Bool {
        CloudOAuthConfiguration.isConfigured(provider)
    }

    func hasBuiltInClientID(_ provider: CloudStorageProvider) -> Bool {
        CloudOAuthConfiguration.isInBuild(provider)
    }

    func enteredClientID(_ provider: CloudStorageProvider) -> String {
        UserDefaults.standard.string(forKey: CloudOAuthConfiguration.storedKey(provider)) ?? ""
    }

    func setClientID(_ value: String, for provider: CloudStorageProvider) {
        objectWillChange.send()
        UserDefaults.standard.set(value.trimmingCharacters(in: .whitespacesAndNewlines),
                                  forKey: CloudOAuthConfiguration.storedKey(provider))
    }

    /// The address to register with the provider (Google derives it from the ID).
    func redirectURIToRegister(_ provider: CloudStorageProvider) -> String? {
        provider == .googleDrive ? nil : provider.redirectURI
    }

    func isConnected(_ provider: CloudStorageProvider) -> Bool {
        tokens[provider] != nil
    }

    func accountName(_ provider: CloudStorageProvider) -> String? {
        accountNames[provider.rawValue]
    }

    func hasCloudFolder(_ provider: CloudStorageProvider) -> Bool {
        ExternalDrives.shared.hasCloudInstallDestination(provider: provider.rawValue)
    }

    func cloudFolderName(_ provider: CloudStorageProvider) -> String? {
        ExternalDrives.shared.cloudInstallFolder(provider: provider.rawValue)?.name
    }

    func isReadyForCloudDownloads(_ provider: CloudStorageProvider) -> Bool {
        isConnected(provider) && hasCloudFolder(provider)
    }

    func connect(_ provider: CloudStorageProvider) async {
        guard isConfigured(provider) else {
            lastError = CloudOAuthError.notConfigured.localizedDescription
            return
        }
        guard connectingProvider == nil else { return }
        connectingProvider = provider
        lastError = nil
        defer { connectingProvider = nil }

        do {
            let state = try Self.randomURLSafe(count: 32)
            let verifier = try Self.randomURLSafe(count: 32)
            let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            let callbackScheme = provider.callbackScheme
            let redirectURI = provider.redirectURI
            guard let authorizationURL = Self.authorizationURL(
                    provider: provider, state: state, verifierChallenge: challenge
                  ) else {
                throw CloudOAuthError.notConfigured
            }

            let callback = try await CloudOAuthSession.shared.authorize(
                url: authorizationURL, callbackScheme: callbackScheme
            )
            let callbackParts = URLComponents(url: callback, resolvingAgainstBaseURL: false)
            guard callback.scheme == callbackScheme,
                  callbackParts?.queryItems?.first(where: { $0.name == "state" })?.value == state,
                  let code = callbackParts?.queryItems?.first(where: { $0.name == "code" })?.value,
                  !code.isEmpty else {
                throw CloudOAuthError.callback
            }

            var tokens = try await Self.exchangeCode(
                provider: provider, code: code, verifier: verifier, redirectURI: redirectURI
            )
            tokens.accountName = try await Self.fetchAccountName(provider: provider, accessToken: tokens.accessToken)
            guard CloudTokenStore.save(tokens, for: provider) else { throw CloudOAuthError.tokenNotSaved }
            self.tokens[provider] = tokens
            accountNames[provider.rawValue] = tokens.accountName
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnect(_ provider: CloudStorageProvider) {
        CloudTokenStore.delete(provider)
        tokens.removeValue(forKey: provider)
        accountNames.removeValue(forKey: provider.rawValue)
        lastError = nil
        if selectedProvider == provider && downloadMode == .cloud {
            downloadMode = .device
        }
    }

    func prepareCloudInstallDestination(prefix: URL) throws -> CloudStorageProvider? {
        guard downloadMode == .cloud else { return nil }
        let provider = selectedProvider
        guard isConnected(provider) else { throw CloudOAuthError.accountUnavailable }
        ExternalDrives.shared.mountAll(prefix: prefix)
        guard ExternalDrives.shared.installRoot(provider: provider.rawValue) != nil else {
            throw ExternalStorageError.unavailable
        }
        return provider
    }

    private static func authorizationURL(provider: CloudStorageProvider, state: String,
                                         verifierChallenge: String) -> URL? {
        var components = URLComponents()
        switch provider {
        case .dropbox:
            components = URLComponents(string: "https://www.dropbox.com/oauth2/authorize")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: CloudOAuthConfiguration.dropboxAppKey),
                URLQueryItem(name: "redirect_uri", value: provider.redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "token_access_type", value: "offline"),
                URLQueryItem(name: "scope", value: "account_info.read files.content.write"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: verifierChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
        case .googleDrive:
            components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: CloudOAuthConfiguration.googleClientID),
                URLQueryItem(name: "redirect_uri", value: CloudOAuthConfiguration.googleRedirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "openid email profile https://www.googleapis.com/auth/drive.file"),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: verifierChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
        case .oneDrive:
            components = URLComponents(string: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: CloudOAuthConfiguration.microsoftClientID),
                URLQueryItem(name: "redirect_uri", value: provider.redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "response_mode", value: "query"),
                URLQueryItem(name: "scope", value: "offline_access User.Read Files.ReadWrite"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: verifierChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
        }
        return components.url
    }

    private static func exchangeCode(provider: CloudStorageProvider, code: String, verifier: String,
                                     redirectURI: String) async throws -> CloudOAuthTokens {
        var parameters = [
            URLQueryItem(name: "client_id", value: CloudOAuthConfiguration.clientID(provider)),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        if provider == .oneDrive {
            parameters.append(URLQueryItem(name: "scope", value: "offline_access User.Read Files.ReadWrite"))
        }
        return try await tokenRequest(provider: provider, parameters: parameters, previousRefreshToken: nil)
    }

    private static func refresh(_ provider: CloudStorageProvider, tokens: CloudOAuthTokens) async throws -> CloudOAuthTokens {
        guard let refreshToken = tokens.refreshToken else { throw CloudOAuthError.accountUnavailable }
        var parameters = [
            URLQueryItem(name: "client_id", value: CloudOAuthConfiguration.clientID(provider)),
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refreshToken)
        ]
        if provider == .oneDrive {
            parameters.append(URLQueryItem(name: "scope", value: "offline_access User.Read Files.ReadWrite"))
        }
        return try await tokenRequest(provider: provider, parameters: parameters, previousRefreshToken: refreshToken)
    }

    private static func tokenRequest(provider: CloudStorageProvider, parameters: [URLQueryItem],
                                     previousRefreshToken: String?) async throws -> CloudOAuthTokens {
        let endpoint: URL
        switch provider {
        case .dropbox: endpoint = URL(string: "https://api.dropboxapi.com/oauth2/token")!
        case .googleDrive: endpoint = URL(string: "https://oauth2.googleapis.com/token")!
        case .oneDrive: endpoint = URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/token")!
        }
        var components = URLComponents()
        components.queryItems = parameters
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            throw CloudOAuthError.http(status)
        }
        let refresh = (json["refresh_token"] as? String) ?? previousRefreshToken
        let lifetime = (json["expires_in"] as? Double) ?? 3600
        return CloudOAuthTokens(accessToken: accessToken, refreshToken: refresh,
                                expiresAt: Date().addingTimeInterval(lifetime),
                                accountName: "")
    }

    private static func fetchAccountName(provider: CloudStorageProvider, accessToken: String) async throws -> String {
        let url: URL
        var request = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/users/get_current_account")!)
        switch provider {
        case .dropbox:
            url = URL(string: "https://api.dropboxapi.com/2/users/get_current_account")!
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        case .googleDrive:
            url = URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!
            request = URLRequest(url: url)
        case .oneDrive:
            url = URL(string: "https://graph.microsoft.com/v1.0/me?$select=displayName,userPrincipalName,mail")!
            request = URLRequest(url: url)
        }
        request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudOAuthError.http(status)
        }
        switch provider {
        case .dropbox:
            return ((json["name"] as? [String: Any])?["display_name"] as? String) ?? "Dropbox"
        case .googleDrive:
            return (json["email"] as? String) ?? "Google Drive"
        case .oneDrive:
            return (json["userPrincipalName"] as? String) ??
                (json["mail"] as? String) ?? (json["displayName"] as? String) ?? "OneDrive"
        }
    }

    private static func randomURLSafe(count: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else { throw CloudOAuthError.invalidResponse }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ digest: some Collection<UInt8>) -> String {
        Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
