import FP
import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// An App Store Connect API key: its ID, whose it is, and the private key that signs tokens.
public struct APIKey: Sendable {
    public let id: String
    /// The issuer ID of a team key; `nil` for an individual key, which has none.
    public let issuerID: String?
    let privateKey: P256.Signing.PrivateKey

    init(id: String, issuerID: String?, privateKey: P256.Signing.PrivateKey) {
        self.id = id
        self.issuerID = issuerID
        self.privateKey = privateKey
    }

    /// A key from the text of the `.p8` file App Store Connect gives. Line breaks may be
    /// written as `\n`, as they are in many CI secrets.
    public static func read(
        id: String,
        issuerID: String?,
        pem: String
    ) -> Result<APIKey, StoreError> {
        let text = pem.replacing("\\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return Result { try P256.Signing.PrivateKey(pemRepresentation: text) }
            .mapError { _ in
                .key("the private key is not the text of an App Store Connect .p8 file")
            }
            .map { APIKey(id: id, issuerID: issuerID, privateKey: $0) }
    }
}

extension APIKey {
    /// Where Apple's own tools look for `AuthKey_<key ID>.p8`, in their order.
    public static func defaultFiles(id: String, home: URL, directory: URL) -> [URL] {
        [
            directory.appending(path: "private_keys"),
            home.appending(path: "private_keys"),
            home.appending(path: ".private_keys"),
            home.appending(path: ".appstoreconnect/private_keys"),
        ]
        .map { $0.appending(path: "AuthKey_\(id).p8") }
    }

    /// The text of a key file.
    public static func pem(at file: URL) -> Result<String, StoreError> {
        Result { try String(contentsOf: file, encoding: .utf8) }
            .mapError {
                .key(
                    "cannot read \(file.path(percentEncoded: false)): \($0.localizedDescription)"
                )
            }
    }
}
