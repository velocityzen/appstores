import Foundation

/// A version of an app on the App Store, or on its way there.
public struct AppVersion: Sendable, Hashable, Encodable, Identifiable {
    public let id: String
    public let platform: Platform
    /// `2.4.1`
    public let number: String
    public let state: VersionState
    public let createdAt: Date?
    /// How far a phased release is, when it has one.
    public let phasedRelease: PhasedRelease?

    public init(
        id: String,
        platform: Platform,
        number: String,
        state: VersionState,
        createdAt: Date? = nil,
        phasedRelease: PhasedRelease? = nil
    ) {
        self.id = id
        self.platform = platform
        self.number = number
        self.state = state
        self.createdAt = createdAt
        self.phasedRelease = phasedRelease
    }

    enum CodingKeys: String, CodingKey {
        case id, platform, number, state
        case createdAt = "created_at"
        case phasedRelease = "phased_release"
    }
}

/// A release that reaches a growing share of users over seven days.
public struct PhasedRelease: Sendable, Hashable, Codable {
    public enum State: String, Sendable, Codable {
        case inactive = "INACTIVE"
        case active = "ACTIVE"
        case paused = "PAUSED"
        case complete = "COMPLETE"
    }

    public let state: State
    /// 1 to 7 while it runs.
    public let day: Int?

    public init(state: State, day: Int?) {
        self.state = state
        self.day = day
    }
}

/// Where a version stands, by Apple's API name.
public struct VersionState: Sendable, Hashable, Codable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let live = VersionState(rawValue: "READY_FOR_DISTRIBUTION")
    public static let replaced = VersionState(rawValue: "REPLACED_WITH_NEW_VERSION")
    public static let inReview = VersionState(rawValue: "IN_REVIEW")
    public static let waitingForReview = VersionState(rawValue: "WAITING_FOR_REVIEW")
    public static let rejected = VersionState(rawValue: "REJECTED")
    public static let pendingRelease = VersionState(rawValue: "PENDING_DEVELOPER_RELEASE")

    /// What a state asks of whom.
    public enum Stage: Sendable {
        /// On the App Store.
        case live
        /// With Apple.
        case underway
        /// Refused; the developer has to act.
        case refused
        /// Approved or being prepared; the developer decides when it goes on.
        case withDeveloper
        /// Replaced by a newer version.
        case past
        case unknown
    }

    public var stage: Stage {
        switch rawValue {
            case "READY_FOR_DISTRIBUTION": .live
            case "ACCEPTED", "IN_REVIEW", "PENDING_APPLE_RELEASE", "PROCESSING_FOR_DISTRIBUTION",
                "WAITING_FOR_REVIEW":
                .underway
            case "INVALID_BINARY", "METADATA_REJECTED", "REJECTED": .refused
            case "DEVELOPER_REJECTED", "PENDING_DEVELOPER_RELEASE", "PREPARE_FOR_SUBMISSION",
                "READY_FOR_REVIEW", "WAITING_FOR_EXPORT_COMPLIANCE":
                .withDeveloper
            case "REPLACED_WITH_NEW_VERSION": .past
            default: .unknown
        }
    }

    /// `in review`; for a state Apple added since, its name in words.
    public var phrase: String {
        switch rawValue {
            case "READY_FOR_DISTRIBUTION": "on the App Store"
            case "REPLACED_WITH_NEW_VERSION": "replaced"
            case "PENDING_DEVELOPER_RELEASE": "approved, waiting for you to release it"
            case "PENDING_APPLE_RELEASE": "approved, waiting for Apple to release it"
            case "PREPARE_FOR_SUBMISSION": "being prepared"
            case "READY_FOR_REVIEW": "ready to submit"
            case "WAITING_FOR_EXPORT_COMPLIANCE": "waiting for export compliance"
            case "PROCESSING_FOR_DISTRIBUTION": "processing for the App Store"
            case "DEVELOPER_REJECTED": "withdrawn by you"
            default: rawValue.lowercased().replacing("_", with: " ")
        }
    }
}

extension [AppVersion] {
    /// What is worth showing: for each platform, the version on the App Store and any newer
    /// one on its way.
    var current: [AppVersion] {
        let live = Dictionary(
            filter { $0.state.stage == .live }
                .map { ($0.platform, $0.createdAt ?? .distantPast) },
            uniquingKeysWith: { Swift.min($0, $1) }
        )
        return filter { $0.state.stage != .past }
            .filter { version in
                guard let createdAt = version.createdAt, let live = live[version.platform]
                else { return true }
                return createdAt >= live
            }
            .sorted { lhs, rhs in
                lhs.platform == rhs.platform
                    ? (lhs.createdAt ?? .distantPast) < (rhs.createdAt ?? .distantPast)
                    : lhs.platform.name.localizedStandardCompare(rhs.platform.name)
                        == .orderedAscending
            }
    }
}
