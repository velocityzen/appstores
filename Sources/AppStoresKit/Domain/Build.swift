import Foundation

/// A build uploaded to App Store Connect.
public struct Build: Sendable, Hashable, Encodable {
    public enum Processing: String, Sendable, Codable {
        case processing = "PROCESSING"
        case failed = "FAILED"
        case invalid = "INVALID"
        case valid = "VALID"

        public var phrase: String {
            switch self {
                case .processing: "processing"
                case .failed: "failed to process"
                case .invalid: "invalid"
                case .valid: "ready to test"
            }
        }
    }

    public let id: String
    /// The version it is a build of, `2.5`.
    public let version: String?
    /// Its build number, `118`.
    public let number: String
    public let platform: Platform?
    public let processing: Processing?
    public let uploadedAt: Date?
    public let expired: Bool

    public init(
        id: String,
        version: String?,
        number: String,
        platform: Platform?,
        processing: Processing?,
        uploadedAt: Date?,
        expired: Bool = false
    ) {
        self.id = id
        self.version = version
        self.number = number
        self.platform = platform
        self.processing = processing
        self.uploadedAt = uploadedAt
        self.expired = expired
    }

    enum CodingKeys: String, CodingKey {
        case id, version, number, platform, processing, expired
        case uploadedAt = "uploaded_at"
    }

    /// `2.5 (118)`
    public var title: String {
        version.map { "\($0) (\(number))" } ?? "(\(number))"
    }
}
