import CryptoKit
import Foundation

struct AccountUser: Codable, Equatable, Sendable {
    let id: UUID
    let email: String?
    /// The verified recovery phone, with its leading +.
    let phone: String?

    private enum CodingKeys: String, CodingKey { case id, email, phone, confirmed = "phone_confirmed_at" }

    init(id: UUID, email: String?, phone: String? = nil) { self.id = id; self.email = email; self.phone = phone }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        email = try values.decodeIfPresent(String.self, forKey: .email).flatMap { $0.isEmpty ? nil : $0 }
        let number = try values.decodeIfPresent(String.self, forKey: .phone) ?? ""
        let confirmed = try values.decodeIfPresent(String.self, forKey: .confirmed) != nil
        phone = number.isEmpty || !confirmed ? nil : number.hasPrefix("+") ? number : "+" + number
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encodeIfPresent(email, forKey: .email)
        try values.encodeIfPresent(phone, forKey: .phone)
        try values.encodeIfPresent(phone.map { _ in "yes" }, forKey: .confirmed)
    }
}

struct AccountSession: Codable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    /// Worked out from this device's clock, so a wrong clock cannot hide an expired token.
    let expiresAt: Date
    var user: AccountUser
}

enum SupabaseError: Error, Equatable, LocalizedError {
    case offline, signedOut, expired, stale, tooLarge, invalidResponse, badCallback, cancelled
    case unsupportedBackup
    /// The error code from the service, or an empty string.
    case service(code: String, status: Int)

    /// Short text for the person using the app. It never says whether an address has an account.
    var errorDescription: String? {
        switch self {
        case .offline: return "You're offline. Try again when you're connected."
        case .signedOut, .expired: return "Sign in again."
        case .stale: return "Your account changed on another device."
        case .tooLarge: return "Your data is too large to save to an account."
        case .invalidResponse: return "The account service sent an unexpected reply."
        case .badCallback: return "Google sign-in didn't finish. Try again."
        case .cancelled: return nil
        case .unsupportedBackup: return "Update Setline to use this account's data."
        case .service(let code, let status):
            switch code {
            case "invalid_credentials": return "That email or password is wrong."
            case "otp_expired": return "That code is wrong or expired."
            case "email_not_confirmed": return "Confirm your email first."
            case "weak_password": return "Choose a stronger password."
            case "same_password": return "Choose a password you haven't used here."
            case "phone_exists": return "That number can't be used."
            case "validation_failed", "email_address_invalid": return "Check what you entered and try again."
            case "over_request_rate_limit", "over_email_send_rate_limit", "over_sms_send_rate_limit": return "Too many tries. Wait a minute."
            case "email_provider_disabled", "phone_provider_disabled", "provider_disabled", "signup_disabled", "email_address_not_authorized", "sms_send_failed":
                return "This isn't available right now."
            case "session_not_found", "session_expired", "bad_jwt": return "Sign in again."
            case "user_banned": return "This account can't sign in."
            default: return status == 429 ? "Too many tries. Wait a minute." : "Something went wrong. Try again."
            }
        }
    }
}

enum RecoveryTarget: Equatable, Sendable {
    case email(String), phone(String)

    var label: String { switch self { case .email(let value), .phone(let value): value } }

    /// E.164 with its leading +, or nil. A country code is required because guessing one could text a stranger.
    static func phone(from text: String) -> String? {
        let value = text.filter { !" -().\u{00a0}".contains($0) }
        return value.range(of: "^\\+[1-9][0-9]{6,14}$", options: .regularExpression) == nil ? nil : value
    }

    static func email(from text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.count <= 254 && value.range(of: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", options: .regularExpression) != nil ? value : nil
    }
}

/// One Google sign-in. The verifier never leaves the app until the code is exchanged.
struct OAuthAttempt: Equatable, Sendable {
    static let scheme = "setline"
    let url: URL
    let state: String
    let verifier: String

    init(config: SupabaseConfig, provider: String = "google", state: String = SupabaseClient.random().hex, verifier: String = SupabaseClient.random().base64URL) {
        self.state = state
        self.verifier = verifier
        var parts = URLComponents(url: config.url.appendingPathComponent("auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [
            URLQueryItem(name: "provider", value: provider),
            URLQueryItem(name: "redirect_to", value: "\(Self.scheme)://auth/callback?state=\(state)"),
            URLQueryItem(name: "code_challenge", value: Data(SHA256.hash(data: Data(verifier.utf8))).base64URL),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
            URLQueryItem(name: "prompt", value: "select_account")
        ]
        url = parts.url!
    }

    /// The one-time code, only from the exact callback this attempt asked for.
    func code(from callback: URL) throws -> String {
        guard let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false), parts.scheme?.lowercased() == Self.scheme,
              parts.host == "auth", parts.path == "/callback", parts.user == nil, parts.password == nil, parts.port == nil else {
            throw SupabaseError.badCallback
        }
        let items = parts.queryItems ?? []
        func only(_ name: String) -> String? {
            let found = items.filter { $0.name == name }
            return found.count == 1 ? found[0].value : nil
        }
        guard only("state") == state else { throw SupabaseError.badCallback }
        if items.contains(where: { $0.name == "error" || $0.name == "error_code" }) {
            throw only("error") == "access_denied" ? SupabaseError.cancelled : SupabaseError.badCallback
        }
        guard (parts.fragment ?? "").isEmpty, let code = only("code"), 1...512 ~= code.count else { throw SupabaseError.badCallback }
        return code
    }
}

struct RemoteSnapshot: Equatable, Sendable {
    let revision: Int
    let savedAt: Date
    let backup: SetlineBackup

    static func == (left: Self, right: Self) -> Bool { left.revision == right.revision && left.savedAt == right.savedAt }
}

enum RemoteState: Equatable, Sendable {
    case missing
    case unchanged(revision: Int, savedAt: Date)
    case changed(RemoteSnapshot)
}

/// Supabase Auth and the snapshot table over plain HTTPS.
actor SupabaseClient {
    static let sizeLimit = SetlineBackup.sizeLimit
    /// Postgres writes JSON with extra spaces, so a reply is a little larger than what was sent.
    private static let replyLimit = sizeLimit * 6 / 5
    private let config: SupabaseConfig
    private let vault: AccountVault
    private let network: URLSession
    private let now: @Sendable () -> Date
    private var session: AccountSession?
    /// Signed in by a recovery code, but not adopted until a new password is set.
    private var recovering: AccountSession?
    private var refresh: Task<AccountSession, Error>?

    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }

    init(config: SupabaseConfig, vault: AccountVault, network: URLSessionConfiguration = .ephemeral, now: @escaping @Sendable () -> Date = { Date() }) {
        self.config = config
        self.vault = vault
        self.now = now
        network.urlCache = nil
        network.httpShouldSetCookies = false
        self.network = URLSession(configuration: network, delegate: NoRedirects(), delegateQueue: nil)
    }

    static func random() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    var user: AccountUser? { session?.user }

    func restore() throws -> AccountUser? {
        if session == nil { session = try vault.load() }
        return session?.user
    }

    // MARK: Sign in

    /// Nil means a code was sent. The reply is the same when the address already has an account.
    func signUp(email: String, password: String) async throws -> AccountUser? {
        let data = try await auth("signup", ["email": email, "password": password])
        return (try? decodeSession(data)).map(adopt)
    }

    func resendConfirmation(email: String) async throws { _ = try await auth("resend", ["type": "signup", "email": email]) }

    func confirm(email: String, code: String) async throws -> AccountUser {
        adopt(try decodeSession(await auth("verify", ["type": "email", "email": email, "token": code])))
    }

    func signIn(email: String, password: String) async throws -> AccountUser {
        adopt(try decodeSession(await auth("token", grant: "password", ["email": email, "password": password])))
    }

    /// `nonce` is the original value. Apple was given its SHA-256 hash.
    func signIn(appleToken: String, nonce: String) async throws -> AccountUser {
        adopt(try decodeSession(await auth("token", grant: "id_token", ["provider": "apple", "id_token": appleToken, "nonce": nonce])))
    }

    func finish(_ attempt: OAuthAttempt, callback: URL) async throws -> AccountUser {
        let code = try attempt.code(from: callback)
        return adopt(try decodeSession(await auth("token", grant: "pkce", ["auth_code": code, "code_verifier": attempt.verifier])))
    }

    // MARK: Recovery

    /// Succeeds whether or not the address has an account. Only connection and format problems are reported.
    func sendRecovery(to target: RecoveryTarget) async throws {
        do {
            switch target {
            case .email(let email): _ = try await auth("recover", ["email": email])
            case .phone(let phone): _ = try await auth("otp", ["phone": phone, "channel": "sms", "create_user": false])
            }
        } catch SupabaseError.service(let code, _) where Self.revealing.contains(code) {}
    }
    private static let revealing: Set = ["otp_disabled", "user_not_found", "over_email_send_rate_limit", "over_sms_send_rate_limit",
                                         "sms_send_failed", "email_address_not_authorized", "user_banned", "signup_disabled"]

    func verifyRecovery(_ target: RecoveryTarget, code: String) async throws {
        switch target {
        case .email(let email): recovering = try decodeSession(await auth("verify", ["type": "recovery", "email": email, "token": code]))
        case .phone(let phone): recovering = try decodeSession(await auth("verify", ["type": "sms", "phone": phone, "token": code]))
        }
    }

    /// Finishes a recovery. The service signs out every other session when the password changes.
    func setRecoveredPassword(_ password: String) async throws -> AccountUser {
        guard let pending = recovering else { throw SupabaseError.expired }
        let data = try await auth("user", method: "PUT", ["password": password], token: pending.accessToken)
        guard var finished = recovering, finished.refreshToken == pending.refreshToken else { throw SupabaseError.expired }
        if let user = try? JSONDecoder().decode(AccountUser.self, from: data), user.id == finished.user.id { finished.user = user }
        recovering = nil
        return adopt(finished)
    }

    func cancelRecovery() async {
        guard let pending = recovering else { return }
        recovering = nil
        _ = try? await auth("logout", scope: "local", [:], token: pending.accessToken)
    }

    /// Texts a code to a new recovery phone. Nothing changes until `confirmPhone`.
    func sendPhoneCode(_ phone: String) async throws {
        _ = try await authorized { try await self.auth("user", method: "PUT", ["phone": phone], token: $0) }
    }

    func confirmPhone(_ phone: String, code: String) async throws -> AccountUser {
        guard let owner = session?.user.id else { throw SupabaseError.signedOut }
        let fresh = try decodeSession(await auth("verify", ["type": "phone_change", "phone": phone, "token": code]))
        guard fresh.user.id == owner, session?.user.id == owner else { throw SupabaseError.expired }
        return adopt(fresh)
    }

    // MARK: Leaving

    /// Forgets the session here even when the service cannot be reached.
    func signOut() {
        let token = session?.accessToken
        clear()
        if let token { Task { _ = try? await auth("logout", scope: "local", [:], token: token) } }
    }

    func deleteAccount() async throws {
        _ = try await authorized { try await self.rest("rpc/delete_account", method: "POST", body: Data("{}".utf8), token: $0) }
        clear()
    }

    // MARK: Snapshots

    /// Downloads the payload only when its revision differs from `known`.
    func snapshot(for user: UUID, known: Int?) async throws -> RemoteState {
        let owner = URLQueryItem(name: "user_id", value: "eq." + user.uuidString.lowercased())
        let head = try rows(await authorized(as: user) { try await self.rest("training_snapshots", query: [URLQueryItem(name: "select", value: "revision,updated_at"), owner], token: $0) }, of: Head.self)
        guard let head = head.first else { return .missing }
        if head.revision == known { return .unchanged(revision: head.revision, savedAt: try head.date()) }
        let data = try await authorized(as: user) { try await self.rest("training_snapshots", query: [URLQueryItem(name: "select", value: "revision,updated_at,payload"), owner], token: $0) }
        guard let format = try rows(data, of: Format.self).first else { return .missing }
        guard format.payload.format == "setline-backup", format.payload.version == 1, format.payload.platform == "ios" else { throw SupabaseError.unsupportedBackup }
        guard let row = try rows(data, of: Row.self).first else { return .missing }
        return .changed(RemoteSnapshot(revision: row.revision, savedAt: try Self.date(row.updated_at), backup: try SetlineBackup.read(JSONEncoder().encode(row.payload))))
    }

    /// Saves over revision `expected`, or creates the first one when it is 0. Throws `.stale` when the account has moved on.
    func save(_ backup: SetlineBackup, expected: Int, for user: UUID) async throws -> (revision: Int, savedAt: Date) {
        struct Request: Encodable { let expected_revision: Int; let new_payload: SetlineBackup }
        let body = try JSONEncoder().encode(Request(expected_revision: expected, new_payload: backup))
        guard body.count <= Self.sizeLimit else { throw SupabaseError.tooLarge }
        do {
            let data = try await authorized(as: user) { try await self.rest("rpc/save_training_snapshot", method: "POST", body: body, token: $0) }
            guard let head = try? JSONDecoder().decode(Head.self, from: data) else { throw SupabaseError.invalidResponse }
            return (head.revision, try head.date())
        } catch SupabaseError.service("23503", _) {
            // The account was deleted elsewhere while this token was still valid.
            clear()
            throw SupabaseError.expired
        }
        catch SupabaseError.service(_, 409) { throw SupabaseError.stale }
        catch SupabaseError.service(let code, let status) where status == 413 || code == "23514" { throw SupabaseError.tooLarge }
    }

    private struct Head: Decodable {
        let revision: Int; let updated_at: String
        func date() throws -> Date { try SupabaseClient.date(updated_at) }
    }
    private struct Format: Decodable {
        struct Payload: Decodable { let format: String?; let version: Int?; let platform: String? }
        let payload: Payload
    }
    private struct Row: Decodable { let revision: Int; let updated_at: String; let payload: SetlineBackup }

    private func rows<T: Decodable>(_ data: Data, of type: T.Type) throws -> [T] {
        guard let rows = try? JSONDecoder().decode([T].self, from: data) else { throw SupabaseError.invalidResponse }
        return rows
    }

    static func date(_ text: String) throws -> Date {
        let whole = text.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        guard let date = ISO8601DateFormatter().date(from: whole) else { throw SupabaseError.invalidResponse }
        return date
    }

    // MARK: Session

    private func adopt(_ fresh: AccountSession) -> AccountUser {
        session = fresh
        // If the Keychain refuses, this launch still works and the next one asks to sign in again.
        try? vault.save(fresh)
        return fresh.user
    }

    private func clear() {
        session = nil
        recovering = nil
        try? vault.clear()
    }

    /// Runs a request with a valid token, and once more with a new token if the first is turned away.
    private func authorized(as user: UUID? = nil, _ request: (String) async throws -> Data) async throws -> Data {
        let current = try await validSession(as: user)
        do { return try await request(current.accessToken) }
        catch SupabaseError.service(_, 401) { return try await request(validSession(as: user, rejected: current.accessToken).accessToken) }
    }

    private func validSession(as user: UUID?, rejected: String? = nil) async throws -> AccountSession {
        guard let current = session else { throw SupabaseError.signedOut }
        var valid = current
        if current.accessToken == rejected || current.expiresAt.timeIntervalSince(now()) < 60 {
            // A refresh token works once, so every caller waits for the same exchange.
            let task = refresh ?? Task { try await self.exchange(current) }
            refresh = task
            defer { if refresh == task { refresh = nil } }
            valid = try await task.value
        }
        if let user, valid.user.id != user { throw SupabaseError.signedOut }
        return valid
    }

    private func exchange(_ old: AccountSession) async throws -> AccountSession {
        do {
            let fresh = try decodeSession(await auth("token", grant: "refresh_token", ["refresh_token": old.refreshToken]))
            // Someone signed out, or a newer session was adopted, while this was in flight.
            guard let current = session else { throw SupabaseError.signedOut }
            guard current.refreshToken == old.refreshToken else { return current }
            guard fresh.user.id == old.user.id else { throw SupabaseError.invalidResponse }
            _ = adopt(fresh)
            return fresh
        } catch SupabaseError.service(let code, let status) where status < 500 && status != 429 && Self.ended.contains(code) {
            if session?.refreshToken == old.refreshToken { clear() }
            throw SupabaseError.expired
        }
    }
    private static let ended: Set = ["refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired", "user_not_found", "user_banned"]

    private func decodeSession(_ data: Data) throws -> AccountSession {
        struct Reply: Decodable { let access_token: String; let refresh_token: String; let expires_in: Double; let user: AccountUser }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), !reply.access_token.isEmpty, !reply.refresh_token.isEmpty else { throw SupabaseError.invalidResponse }
        return AccountSession(accessToken: reply.access_token, refreshToken: reply.refresh_token, expiresAt: now().addingTimeInterval(reply.expires_in), user: reply.user)
    }

    // MARK: Requests

    private func auth(_ path: String, method: String = "POST", grant: String? = nil, scope: String? = nil, _ body: [String: Any], token: String? = nil) async throws -> Data {
        let query = grant.map { [URLQueryItem(name: "grant_type", value: $0)] } ?? scope.map { [URLQueryItem(name: "scope", value: $0)] } ?? []
        return try await send("auth/v1/" + path, method: method, query: query, body: JSONSerialization.data(withJSONObject: body), token: token,
                              headers: ["X-Supabase-Api-Version": "2024-01-01"])
    }

    private func rest(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil, token: String) async throws -> Data {
        try await send("rest/v1/" + path, method: method, query: query, body: body, token: token, headers: ["Accept": "application/json"])
    }

    private func send(_ path: String, method: String, query: [URLQueryItem], body: Data?, token: String?, headers: [String: String]) async throws -> Data {
        var parts = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query }
        var request = URLRequest(url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        // A publishable key goes in `apikey` only. The bearer token is always the person's own.
        request.setValue(config.key, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let bytes: Data, response: URLResponse
        do { (bytes, response) = try await network.data(for: request) }
        catch is CancellationError { throw SupabaseError.cancelled }
        catch let error as URLError { throw error.code == .cancelled ? SupabaseError.cancelled : SupabaseError.offline }
        guard let reply = response as? HTTPURLResponse, bytes.count <= Self.replyLimit else { throw SupabaseError.invalidResponse }
        guard (200..<300).contains(reply.statusCode) else {
            struct Problem: Decodable {
                let code: String?
                private enum Keys: String, CodingKey { case code, error_code }
                init(from decoder: Decoder) throws {
                    let values = try decoder.container(keyedBy: Keys.self)
                    code = (try? values.decode(String.self, forKey: .code)) ?? (try? values.decode(String.self, forKey: .error_code))
                }
            }
            let code = (try? JSONDecoder().decode(Problem.self, from: bytes))?.code ?? reply.value(forHTTPHeaderField: "x-sb-error-code") ?? ""
            throw SupabaseError.service(code: code, status: reply.statusCode)
        }
        return bytes
    }
}
