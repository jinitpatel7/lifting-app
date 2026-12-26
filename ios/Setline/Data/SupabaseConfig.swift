import Foundation

/// Where the account service lives. Both values are public: row level security protects the data, not this key.
struct SupabaseConfig: Equatable, Sendable {
    let url: URL
    let key: String

    /// Nil when the app has no account service, or when a key that must never ship was supplied.
    init?(host: String?, key: String?) {
        var name = (host ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.hasPrefix("https://") { name.removeFirst(8) }
        if name.hasSuffix("/") { name.removeLast() }
        let key = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.contains("."), name.range(of: "^[a-z0-9]([a-z0-9.-]*[a-z0-9])$", options: .regularExpression) != nil,
              let url = URL(string: "https://" + name), !key.isEmpty, !key.contains("$("), Self.isPublic(key) else { return nil }
        self.url = url
        self.key = key
    }

    init?(bundle: Bundle) {
        self.init(host: bundle.object(forInfoDictionaryKey: "SetlineSupabaseHost") as? String,
                  key: bundle.object(forInfoDictionaryKey: "SetlineSupabaseKey") as? String)
    }

    /// A publishable key, or a legacy key whose role is anon. Secret and service role keys are refused.
    static func isPublic(_ key: String) -> Bool {
        if key.hasPrefix("sb_publishable_") { return true }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let data = Data(base64URL: String(parts[1])) else { return false }
        struct Claims: Decodable { let role: String? }
        return (try? JSONDecoder().decode(Claims.self, from: data))?.role == "anon"
    }
}

extension Data {
    init?(base64URL text: String) {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }

    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
