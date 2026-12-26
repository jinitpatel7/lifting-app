import CryptoKit
import Foundation
import XCTest
@testable import SetlineData

/// Answers requests in memory. Nothing in these tests reaches a network.
final class StubNetwork: URLProtocol {
    struct Call { let method: String; let path: String; let query: [String: String]; let headers: [String: String]; let body: [String: Any] }
    enum Reply { case json(Int, String), offline }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: ((Call) -> Reply)?
    nonisolated(unsafe) private static var log: [Call] = []
    nonisolated(unsafe) static var delay: TimeInterval = 0

    static func start(_ handler: @escaping (Call) -> Reply) { lock.withLock { self.handler = handler; log = []; delay = 0 } }
    static var calls: [Call] { lock.withLock { log } }

    static var configuration: URLSessionConfiguration {
        let value = URLSessionConfiguration.ephemeral
        value.protocolClasses = [StubNetwork.self]
        return value
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        }
        let parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let call = Call(method: request.httpMethod ?? "", path: parts.path, query: Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 }),
                        headers: request.allHTTPHeaderFields ?? [:], body: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
        let reply = Self.lock.withLock { Self.log.append(call); return Self.handler?(call) ?? .offline }
        if Self.delay > 0 { Thread.sleep(forTimeInterval: Self.delay) }
        switch reply {
        case .offline: client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .json(let status, let text):
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

final class MemoryVault: AccountVault, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: AccountSession?
    init(_ session: AccountSession? = nil) { stored = session }
    var session: AccountSession? { lock.withLock { stored } }
    func load() throws -> AccountSession? { session }
    func save(_ session: AccountSession) throws { lock.withLock { stored = session } }
    func clear() throws { lock.withLock { stored = nil } }
}

let stubUser = UUID(uuidString: "aaaaaaaa-0000-4000-8000-000000000001")!
let otherUser = UUID(uuidString: "bbbbbbbb-0000-4000-8000-000000000002")!
let stubConfig = SupabaseConfig(host: "example.supabase.co", key: "sb_publishable_test")!

func tokenReply(_ number: Int, user: UUID = stubUser, expires: Int = 3600, phone: String = "") -> String {
    let confirmed = phone.isEmpty ? "" : ",\"phone_confirmed_at\":\"2026-01-01T00:00:00Z\""
    return """
    {"access_token":"access-\(number)","token_type":"bearer","expires_in":\(expires),"refresh_token":"refresh-\(number)",
     "user":{"id":"\(user.uuidString.lowercased())","email":"lifter@example.com","phone":"\(phone)"\(confirmed)}}
    """
}

func storedSession(_ number: Int = 1, user: UUID = stubUser, expiresIn seconds: Double = 3600) -> AccountSession {
    AccountSession(accessToken: "access-\(number)", refreshToken: "refresh-\(number)", expiresAt: Date().addingTimeInterval(seconds), user: AccountUser(id: user, email: "lifter@example.com"))
}

func expectError(_ expected: SupabaseError, file: StaticString = #filePath, line: UInt = #line, _ body: () async throws -> Void) async {
    do { try await body(); XCTFail("Expected \(expected)", file: file, line: line) }
    catch { XCTAssertEqual(error as? SupabaseError, expected, file: file, line: line) }
}

final class SupabaseClientTests: XCTestCase {
    private func client(_ vault: MemoryVault = MemoryVault()) -> SupabaseClient { SupabaseClient(config: stubConfig, vault: vault, network: StubNetwork.configuration) }

    func testConfigRefusesMissingAndSecretKeys() {
        func jwt(_ role: String) -> String { "e30." + Data("{\"role\":\"\(role)\"}".utf8).base64URL + ".sig" }
        XCTAssertEqual(SupabaseConfig(host: " https://ABC.supabase.co/ ", key: "sb_publishable_x")?.url.absoluteString, "https://abc.supabase.co")
        XCTAssertNotNil(SupabaseConfig(host: "abc.supabase.co", key: jwt("anon")))
        for (host, key) in [("", "sb_publishable_x"), ("$(SETLINE_SUPABASE_HOST)", "$(SETLINE_SUPABASE_KEY)"), ("abc.supabase.co", ""), ("abc.supabase.co", "sb_secret_x"),
                            ("abc.supabase.co", jwt("service_role")), ("http://abc.supabase.co", "sb_publishable_x"), ("user@abc.co", "sb_publishable_x"), ("abc.co/path", "sb_publishable_x")] {
            XCTAssertNil(SupabaseConfig(host: host, key: key), host + key)
        }
    }

    func testPasswordSignInRequestAndStorage() async throws {
        let vault = MemoryVault()
        StubNetwork.start { _ in .json(200, tokenReply(1, phone: "15551234567")) }
        let user = try await client(vault).signIn(email: "lifter@example.com", password: "correct horse")
        XCTAssertEqual(user.phone, "+15551234567")
        XCTAssertEqual(vault.session?.refreshToken, "refresh-1")
        let call = try XCTUnwrap(StubNetwork.calls.first)
        XCTAssertEqual([call.method, call.path, call.query["grant_type"]], ["POST", "/auth/v1/token", "password"])
        XCTAssertEqual(call.headers["apikey"], "sb_publishable_test")
        XCTAssertNil(call.headers["Authorization"])
        let restored = try await client(vault).restore()
        XCTAssertEqual(restored, user)
    }

    func testSignUpNeverRevealsAnExistingAddress() async throws {
        // GoTrue answers a taken address with a made-up user, so both cases look the same.
        StubNetwork.start { _ in .json(200, "{\"id\":\"\(UUID())\",\"email\":\"lifter@example.com\",\"identities\":[]}") }
        let user = try await client().signUp(email: "lifter@example.com", password: "password1")
        XCTAssertNil(user)
        StubNetwork.start { _ in .json(200, tokenReply(1)) }
        _ = try await client().confirm(email: "lifter@example.com", code: "123456")
        XCTAssertEqual(StubNetwork.calls.first?.path, "/auth/v1/verify")
        XCTAssertEqual(StubNetwork.calls.first?.body["type"] as? String, "email")
    }

    func testAppleSendsTheOriginalNonce() async throws {
        StubNetwork.start { _ in .json(200, tokenReply(1)) }
        _ = try await client().signIn(appleToken: "id-token", nonce: "raw")
        let call = try XCTUnwrap(StubNetwork.calls.first)
        XCTAssertEqual(call.query["grant_type"], "id_token")
        XCTAssertEqual(call.body as? [String: String], ["provider": "apple", "id_token": "id-token", "nonce": "raw"])
    }

    func testGoogleUsesPKCEAndAStrictCallback() async throws {
        let attempt = OAuthAttempt(config: stubConfig, state: "abc123", verifier: String(repeating: "v", count: 43))
        let query = Dictionary(uniqueKeysWithValues: URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        XCTAssertEqual(attempt.url.path, "/auth/v1/authorize")
        XCTAssertEqual(query["redirect_to"], "setline://auth/callback?state=abc123")
        XCTAssertEqual(query["code_challenge"], Data(SHA256.hash(data: Data(attempt.verifier.utf8))).base64URL)
        XCTAssertEqual(query["code_challenge_method"], "s256")
        XCTAssertFalse(attempt.url.absoluteString.contains(attempt.verifier))
        XCTAssertNotEqual(OAuthAttempt(config: stubConfig).state, OAuthAttempt(config: stubConfig).state)
        XCTAssertTrue(43...128 ~= OAuthAttempt(config: stubConfig).verifier.count)

        XCTAssertEqual(try attempt.code(from: URL(string: "setline://auth/callback?state=abc123&code=one-time")!), "one-time")
        for bad in ["setline://auth/callback?code=x", "setline://auth/callback?state=other&code=x", "setline://auth/callback?state=abc123", "setline://auth/callback?state=abc123&code=",
                    "setline://auth/callback?state=abc123&code=x&code=y", "setline://auth/callback?state=abc123&state=abc123&code=x", "setline://workout/active?state=abc123&code=x",
                    "setline://auth/callback/more?state=abc123&code=x", "https://auth/callback?state=abc123&code=x", "setline://u@auth/callback?state=abc123&code=x",
                    "setline://auth/callback?state=abc123&code=x#access_token=y", "setline://auth/callback?state=abc123&code=x&error=server_error"] {
            XCTAssertThrowsError(try attempt.code(from: URL(string: bad)!), bad) { XCTAssertEqual($0 as? SupabaseError, .badCallback) }
        }
        XCTAssertThrowsError(try attempt.code(from: URL(string: "setline://auth/callback?state=abc123&error=access_denied#error=access_denied")!)) { XCTAssertEqual($0 as? SupabaseError, .cancelled) }
        XCTAssertNil(WorkoutEntryRoute(URL(string: "setline://auth/callback?state=abc123&code=x")!))
        XCTAssertEqual(WorkoutEntryRoute(URL(string: "setline://workout/active")!), .active)

        StubNetwork.start { _ in .json(200, tokenReply(1)) }
        _ = try await client().finish(attempt, callback: URL(string: "setline://auth/callback?state=abc123&code=one-time")!)
        XCTAssertEqual(StubNetwork.calls.first?.query["grant_type"], "pkce")
        XCTAssertEqual(StubNetwork.calls.first?.body as? [String: String], ["auth_code": "one-time", "code_verifier": attempt.verifier])
    }

    func testRecoveryHidesUnknownAddressesButReportsProblems() async throws {
        StubNetwork.start { _ in .json(422, "{\"code\":\"otp_disabled\",\"message\":\"Signups not allowed for otp\"}") }
        try await client().sendRecovery(to: .phone("+15551234567"))
        XCTAssertEqual(StubNetwork.calls.first?.body["create_user"] as? Bool, false)
        StubNetwork.start { _ in .json(429, "{\"code\":\"over_email_send_rate_limit\",\"message\":\"\"}") }
        try await client().sendRecovery(to: .email("a@example.com"))
        StubNetwork.start { _ in .offline }
        await expectError(.offline) { try await self.client().sendRecovery(to: .email("a@example.com")) }
        StubNetwork.start { _ in .json(429, "{\"code\":\"over_request_rate_limit\",\"message\":\"\"}") }
        await expectError(.service(code: "over_request_rate_limit", status: 429)) { try await self.client().sendRecovery(to: .email("a@example.com")) }
    }

    func testRecoverySignsInOnlyAfterANewPassword() async throws {
        let vault = MemoryVault(), client = client(vault)
        StubNetwork.start { call in
            call.path.hasSuffix("/user") ? .json(200, "{\"id\":\"\(stubUser)\",\"email\":\"lifter@example.com\"}") : .json(200, tokenReply(4))
        }
        try await client.verifyRecovery(.phone("+15551234567"), code: "123456")
        XCTAssertEqual(StubNetwork.calls.first?.body["type"] as? String, "sms")
        let before = await client.user
        XCTAssertNil(before); XCTAssertNil(vault.session)
        let user = try await client.setRecoveredPassword("a new password")
        XCTAssertEqual(user.id, stubUser)
        XCTAssertEqual(vault.session?.accessToken, "access-4")
        XCTAssertEqual(StubNetwork.calls.last?.headers["Authorization"], "Bearer access-4")
        await expectError(.expired) { _ = try await client.setRecoveredPassword("again") }
    }

    func testCancelledRecoveryEndsItsSession() async throws {
        let client = client()
        StubNetwork.start { _ in .json(200, tokenReply(4)) }
        try await client.verifyRecovery(.email("a@example.com"), code: "123456")
        await client.cancelRecovery()
        XCTAssertEqual(StubNetwork.calls.last?.path, "/auth/v1/logout")
        XCTAssertEqual(StubNetwork.calls.last?.query["scope"], "local")
        await expectError(.expired) { _ = try await client.setRecoveredPassword("again") }
    }

    func testPhoneIsAddedOnlyForTheSameUser() async throws {
        let vault = MemoryVault(storedSession()), client = client(vault)
        _ = try await client.restore()
        StubNetwork.start { call in call.path.hasSuffix("/verify") ? .json(200, tokenReply(2, phone: "15551234567")) : .json(200, "{}") }
        try await client.sendPhoneCode("+15551234567")
        XCTAssertEqual(StubNetwork.calls.first?.method, "PUT")
        let user = try await client.confirmPhone("+15551234567", code: "123456")
        XCTAssertEqual(user.phone, "+15551234567")
        XCTAssertEqual(StubNetwork.calls.last?.body["type"] as? String, "phone_change")
        StubNetwork.start { _ in .json(200, tokenReply(3, user: otherUser)) }
        await expectError(.expired) { _ = try await client.confirmPhone("+15551234567", code: "123456") }
        XCTAssertEqual(vault.session?.user.id, stubUser)
    }

    func testConcurrentRequestsShareOneRefresh() async throws {
        let vault = MemoryVault(storedSession(expiresIn: 10)), client = client(vault)
        _ = try await client.restore()
        StubNetwork.start { $0.path.hasSuffix("/token") ? .json(200, tokenReply(2)) : .json(200, "[]") }
        StubNetwork.delay = 0.05
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { _ = try await client.snapshot(for: stubUser, known: nil) } }
            try await group.waitForAll()
        }
        let calls = StubNetwork.calls
        XCTAssertEqual(calls.filter { $0.path.hasSuffix("/token") }.map { $0.body["refresh_token"] as? String }, ["refresh-1"])
        XCTAssertEqual(Set(calls.filter { !$0.path.hasSuffix("/token") }.compactMap { $0.headers["Authorization"] }), ["Bearer access-2"])
        XCTAssertEqual(vault.session?.refreshToken, "refresh-2")
    }

    func testRejectedTokenIsRefreshedOnce() async throws {
        let client = client(MemoryVault(storedSession()))
        _ = try await client.restore()
        StubNetwork.start { call in
            if call.path.hasSuffix("/token") { return .json(200, tokenReply(2)) }
            return call.headers["Authorization"] == "Bearer access-2" ? .json(200, "[]") : .json(401, "{\"code\":\"PGRST303\",\"message\":\"JWT expired\"}")
        }
        let state = try await client.snapshot(for: stubUser, known: nil)
        XCTAssertEqual(state, .missing)
        XCTAssertEqual(StubNetwork.calls.count, 3)
    }

    func testEndedSessionIsForgottenButOutagesAreNot() async throws {
        for (reply, error, survives) in [
            (StubNetwork.Reply.json(400, "{\"code\":\"refresh_token_already_used\",\"message\":\"\"}"), SupabaseError.expired, false),
            (.json(400, "{\"code\":\"session_expired\",\"message\":\"\"}"), .expired, false),
            (.json(503, "down"), .service(code: "", status: 503), true), (.offline, .offline, true)
        ] {
            let vault = MemoryVault(storedSession(expiresIn: -5)), client = client(vault)
            _ = try await client.restore()
            StubNetwork.start { _ in reply }
            await expectError(error) { _ = try await client.snapshot(for: stubUser, known: nil) }
            XCTAssertEqual(vault.session != nil, survives)
        }
    }

    func testSignOutDuringRefreshStaysSignedOut() async throws {
        let vault = MemoryVault(storedSession(expiresIn: 0)), client = client(vault)
        _ = try await client.restore()
        StubNetwork.start { _ in .json(200, tokenReply(2)) }
        StubNetwork.delay = 0.2
        let request = Task { try await client.snapshot(for: stubUser, known: nil) }
        try await Task.sleep(nanoseconds: 60_000_000)
        await client.signOut()
        do { _ = try await request.value; XCTFail("The request should fail") } catch { XCTAssertEqual(error as? SupabaseError, .signedOut) }
        XCTAssertNil(vault.session)
    }

    func testARequestForAnotherUserIsRefused() async throws {
        let client = client(MemoryVault(storedSession()))
        _ = try await client.restore()
        StubNetwork.start { _ in .json(200, "[]") }
        await expectError(.signedOut) { _ = try await client.snapshot(for: otherUser, known: nil) }
        XCTAssertTrue(StubNetwork.calls.isEmpty)
    }

    func testDeleteForgetsTheSessionOnlyWhenItWorked() async throws {
        let vault = MemoryVault(storedSession()), client = client(vault)
        _ = try await client.restore()
        StubNetwork.start { _ in .json(500, "{}") }
        await expectError(.service(code: "", status: 500)) { try await client.deleteAccount() }
        XCTAssertNotNil(vault.session)
        StubNetwork.start { _ in .json(204, "") }
        try await client.deleteAccount()
        XCTAssertEqual(StubNetwork.calls.first?.path, "/rest/v1/rpc/delete_account")
        XCTAssertNil(vault.session)
    }

    func testAddressesAndDates() throws {
        XCTAssertEqual(RecoveryTarget.phone(from: "+1 (555) 123-4567"), "+15551234567")
        for bad in ["5551234567", "+0555123456", "+1", "+1555123456789012", "+1555abc4567"] { XCTAssertNil(RecoveryTarget.phone(from: bad), bad) }
        XCTAssertEqual(RecoveryTarget.email(from: " a@example.com "), "a@example.com")
        for bad in ["a", "a@b", "a b@example.com", "a@@example.com"] { XCTAssertNil(RecoveryTarget.email(from: bad), bad) }
        XCTAssertEqual(try SupabaseClient.date("2026-01-02T03:04:05.123456+00:00"), try SupabaseClient.date("2026-01-02T03:04:05Z"))
        XCTAssertThrowsError(try SupabaseClient.date("yesterday"))
    }
}
