import Foundation
import CryptoKit
import Security

/// Google sign-in settings, read from Info.plist (set in project.yml).
enum GoogleConfig {
    static let clientNumber: String = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "GoogleClientNumber") as? String ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }()

    static var isConfigured: Bool { !clientNumber.isEmpty && !clientNumber.contains("$(") }
    static var clientID: String { "\(clientNumber).apps.googleusercontent.com" }
    static var scheme: String { "com.googleusercontent.apps.\(clientNumber)" }
    static var redirectURI: String { "\(scheme):/oauth2redirect" }

    /// Full Gmail access: needed later for permanent delete and emptying Spam/Trash.
    static let scopes = ["openid", "email", "https://mail.google.com/"]
}

struct GoogleTokens: Codable {
    var accessToken: String
    var refreshToken: String?
    var expiry: Date
    var email: String?
}

struct GmailProfile: Decodable {
    let emailAddress: String
    let messagesTotal: Int
    let threadsTotal: Int
}

enum AuthError: LocalizedError {
    case notConfigured
    case notSignedIn
    case expired
    case badState
    case noCode
    case google(code: String, detail: String?)
    case http(status: Int, body: String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Google sign-in isn't set up in this build."
        case .notSignedIn: return "Not signed in."
        case .expired: return "Google sign-in expired. Sign in again."
        case .badState: return "Sign-in response didn't match the request. Try again."
        case .noCode: return "Google didn't return a sign-in code."
        case .google(let code, let detail):
            return "Google error: \(code)" + (detail.map { " — \($0)" } ?? "")
        case .http(let status, let body):
            return "HTTP \(status): \(body.prefix(400))"
        }
    }
}

/// OAuth 2.0 with PKCE for a Google "iOS" client. No client secret, no SDK.
@MainActor
final class GoogleAuth: ObservableObject {
    static let shared = GoogleAuth()

    @Published private(set) var tokens: GoogleTokens?

    private let keychainKey = "google-tokens"
    private let log = AppLog.shared

    private init() {
        tokens = Keychain.load(GoogleTokens.self, key: keychainKey)
    }

    var isSignedIn: Bool { tokens != nil }

    struct AuthRequest {
        let url: URL
        let verifier: String
        let state: String
    }

    func makeAuthRequest() throws -> AuthRequest {
        guard GoogleConfig.isConfigured else { throw AuthError.notConfigured }
        let verifier = Self.randomURLSafe(bytes: 48)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(bytes: 16)
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: GoogleConfig.clientID),
            URLQueryItem(name: "redirect_uri", value: GoogleConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: GoogleConfig.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account consent")
        ]
        return AuthRequest(url: components.url!, verifier: verifier, state: state)
    }

    func handleCallback(_ url: URL, request: AuthRequest) async throws {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw AuthError.google(code: error, detail: value("error_description"))
        }
        guard value("state") == request.state else { throw AuthError.badState }
        guard let code = value("code") else { throw AuthError.noCode }

        let response = try await tokenRequest([
            "code": code,
            "client_id": GoogleConfig.clientID,
            "redirect_uri": GoogleConfig.redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": request.verifier
        ])
        if response.refresh_token == nil {
            log.add("Warning: Google returned no refresh token")
        }
        store(GoogleTokens(
            accessToken: response.access_token,
            refreshToken: response.refresh_token,
            expiry: Date().addingTimeInterval(TimeInterval(response.expires_in - 60)),
            email: nil
        ))
    }

    /// Returns a current access token, refreshing it if needed.
    func validAccessToken() async throws -> String {
        guard var current = tokens else { throw AuthError.notSignedIn }
        if current.expiry > Date() { return current.accessToken }
        guard let refresh = current.refreshToken else {
            clearLocal()
            throw AuthError.expired
        }
        do {
            let response = try await tokenRequest([
                "client_id": GoogleConfig.clientID,
                "refresh_token": refresh,
                "grant_type": "refresh_token"
            ])
            current.accessToken = response.access_token
            current.expiry = Date().addingTimeInterval(TimeInterval(response.expires_in - 60))
            if let newRefresh = response.refresh_token { current.refreshToken = newRefresh }
            store(current)
            log.add("Google access token refreshed")
            return current.accessToken
        } catch AuthError.google(let code, _) where code == "invalid_grant" {
            log.add("Google refresh token expired or was revoked")
            clearLocal()
            throw AuthError.expired
        }
    }

    func fetchProfile() async throws -> GmailProfile {
        let token = try await validAccessToken()
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw AuthError.http(status: status, body: String(data: data, encoding: .utf8) ?? "")
        }
        let profile = try JSONDecoder().decode(GmailProfile.self, from: data)
        if var current = tokens, current.email != profile.emailAddress {
            current.email = profile.emailAddress
            store(current)
        }
        return profile
    }

    func signOut() async {
        if let token = tokens?.refreshToken ?? tokens?.accessToken {
            var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.formEncode(["token": token]).data(using: .utf8)
            _ = try? await URLSession.shared.data(for: request)
        }
        clearLocal()
        log.add("Signed out of Google")
    }

    // MARK: - Private

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private struct ErrorResponse: Decodable {
        let error: String
        let error_description: String?
    }

    private func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(params).data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if let error = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.google(code: error.error, detail: error.error_description)
            }
            throw AuthError.http(status: status, body: String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func store(_ newTokens: GoogleTokens) {
        tokens = newTokens
        let status = Keychain.save(newTokens, key: keychainKey)
        if status != errSecSuccess {
            log.add("Keychain save failed: \(status)")
        }
    }

    private func clearLocal() {
        tokens = nil
        Keychain.delete(key: keychainKey)
    }

    private static func randomURLSafe(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }
        .joined(separator: "&")
    }
}
