import FP
import Foundation
import Synchronization

/// Signs the JSON Web Tokens App Store Connect asks for, and reuses each until it is about to
/// expire, as Apple advises.
///
/// See https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests
final class TokenSource: Sendable {
    /// Apple rejects tokens that live longer than 20 minutes.
    static let lifetime: TimeInterval = 15 * 60
    /// A token this close to its end is replaced, so it cannot expire on the way.
    static let margin: TimeInterval = 60

    struct Token: Sendable {
        let text: String
        let issuedAt: Date
        let expiresAt: Date
    }

    let key: APIKey
    let now: @Sendable () -> Date
    private let current = Mutex<Token?>(nil)

    init(key: APIKey, now: @escaping @Sendable () -> Date = { Date() }) {
        self.key = key
        self.now = now
    }

    func token() -> Result<String, StoreError> {
        let now = now()
        return current.withLock { current in
            // A clock that was set back would leave a token Apple takes for one not issued yet.
            if let current, current.issuedAt <= now,
                current.expiresAt.timeIntervalSince(now) > Self.margin
            {
                return .success(current.text)
            }
            return Self.sign(key, at: now)
                .tap { current = $0 }
                .map(\.text)
        }
    }

    static func sign(_ key: APIKey, at date: Date) -> Result<Token, StoreError> {
        let issuedAt = Int(date.timeIntervalSince1970)
        let expiresAt = issuedAt + Int(lifetime)
        let header = Header(kid: key.id)
        let claims = Claims(
            iss: key.issuerID,
            sub: key.issuerID == nil ? "user" : nil,
            iat: issuedAt,
            exp: expiresAt
        )
        return Result {
            let signed = try [part(header), part(claims)].joined(separator: ".")
            let signature = try key.privateKey.signature(for: Data(signed.utf8))
            return Token(
                text: signed + "." + base64URL(signature.rawRepresentation),
                issuedAt: Date(timeIntervalSince1970: TimeInterval(issuedAt)),
                expiresAt: Date(timeIntervalSince1970: TimeInterval(expiresAt))
            )
        }
        .mapError { .key("could not sign a token: \($0.localizedDescription)") }
    }

    private static func part(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return base64URL(try encoder.encode(value))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    struct Header: Codable {
        var alg = "ES256"
        let kid: String
        var typ = "JWT"
    }

    /// A team key names its issuer; an individual key has the subject `user` instead.
    struct Claims: Codable {
        let iss: String?
        let sub: String?
        let iat: Int
        let exp: Int
        var aud = "appstoreconnect-v1"
    }
}
