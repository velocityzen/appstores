import FP
import Foundation
import Synchronization
import Testing

@testable import AppStoresKit

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

@Suite("Tokens")
struct TokenSourceTests {
    /// The parts of a token, decoded.
    struct Parts {
        let header: TokenSource.Header
        let claims: TokenSource.Claims
        let signed: Data
        let signature: Data
    }

    func parts(_ token: String) throws -> Parts {
        let parts = token.split(separator: ".").map(String.init)
        try #require(parts.count == 3)
        return Parts(
            header: try JSONDecoder().decode(TokenSource.Header.self, from: decoded(parts[0])),
            claims: try JSONDecoder().decode(TokenSource.Claims.self, from: decoded(parts[1])),
            signed: Data("\(parts[0]).\(parts[1])".utf8),
            signature: try decoded(parts[2])
        )
    }

    func decoded(_ text: String) throws -> Data {
        let base64 = text.replacing("-", with: "+").replacing("_", with: "/")
        let padding = String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return try #require(Data(base64Encoded: base64 + padding))
    }

    @Test("a team key's token has Apple's claims and a signature its public key accepts")
    func teamKey() throws {
        let token = try TokenSource(key: .test, now: { .noon }).token().get()
        let parts = try parts(token)
        #expect(parts.header.alg == "ES256" && parts.header.typ == "JWT")
        #expect(parts.header.kid == "KEY123")
        #expect(parts.claims.iss == "issuer-1" && parts.claims.sub == nil)
        #expect(parts.claims.aud == "appstoreconnect-v1")
        #expect(parts.claims.iat == Int(Date.noon.timeIntervalSince1970))
        #expect(parts.claims.exp - parts.claims.iat <= 20 * 60)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: parts.signature)
        #expect(APIKey.test.privateKey.publicKey.isValidSignature(signature, for: parts.signed))
    }

    @Test("an individual key's token has a subject in place of an issuer")
    func individualKey() throws {
        let key = APIKey(id: "K", issuerID: nil, privateKey: .init())
        let claims = try parts(TokenSource(key: key).token().get()).claims
        #expect(claims.iss == nil && claims.sub == "user")
    }

    @Test("a token is reused until it is about to expire")
    func reuse() throws {
        let clock = Mutex(Date.noon)
        let source = TokenSource(key: .test, now: { clock.withLock { $0 } })
        let first = try source.token().get()
        clock.withLock { $0 += TokenSource.lifetime - TokenSource.margin - 1 }
        #expect(try source.token().get() == first)
        clock.withLock { $0 += 2 }
        let second = try source.token().get()
        #expect(second != first)
        #expect(try parts(second).claims.exp > parts(first).claims.exp)
    }

    @Test("a private key can have its line breaks written as \\n")
    func escapedLineBreaks() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        for text in [pem, pem.replacing("\n", with: "\\n"), "\n\(pem)\n"] {
            #expect(APIKey.read(id: "K", issuerID: nil, pem: text).isSuccess)
        }
    }

    @Test("text that is not a key fails without repeating the text")
    func badKey() {
        let failure = APIKey.read(id: "K", issuerID: nil, pem: "hunter2").match(
            { _ in "" },
            \.localizedDescription
        )
        #expect(failure.contains("API key"))
        #expect(!failure.contains("hunter2"))
    }
}
