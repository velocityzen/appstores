import Foundation

/// A crash a TestFlight tester sent, which comes with a full crash log.
public struct TestFlightCrash: Sendable, Hashable, Encodable, Identifiable {
    public let id: String
    public let createdAt: Date
    /// What the tester wrote.
    public let comment: String?
    /// `iPhone17,1`
    public let deviceModel: String?
    public let osVersion: String?
    public let platform: Platform?
    /// How long the app had run.
    public let uptime: TimeInterval?
    /// The build that crashed: `2.5 (118)`, or `(118)` when it is older than the builds read
    /// with it.
    public let build: String?

    public init(
        id: String,
        createdAt: Date,
        comment: String?,
        deviceModel: String?,
        osVersion: String?,
        platform: Platform?,
        uptime: TimeInterval?,
        build: String?
    ) {
        self.id = id
        self.createdAt = createdAt
        self.comment = comment
        self.deviceModel = deviceModel
        self.osVersion = osVersion
        self.platform = platform
        self.uptime = uptime
        self.build = build
    }

    enum CodingKeys: String, CodingKey {
        case id, comment, platform, uptime, build
        case createdAt = "created_at"
        case deviceModel = "device_model"
        case osVersion = "os_version"
    }
}

/// Crashes App Store users had on one day, with one version, device and system: a row of
/// Apple's App Crashes report.
public struct CrashCount: Sendable, Hashable, Codable {
    public let day: ReportDay
    public let version: String
    public let device: String
    public let osVersion: String
    public let crashes: Int
    /// Devices that crashed. One device can be in many rows, so these do not add up.
    public let devices: Int

    public init(
        day: ReportDay,
        version: String,
        device: String,
        osVersion: String,
        crashes: Int,
        devices: Int
    ) {
        self.day = day
        self.version = version
        self.device = device
        self.osVersion = osVersion
        self.crashes = crashes
        self.devices = devices
    }

    enum CodingKeys: String, CodingKey {
        case day, version, device, crashes, devices
        case osVersion = "os_version"
    }
}

/// The crashes App Store users had over some days.
public struct StoreCrashes: Sendable, Hashable, Encodable {
    /// The days asked for, oldest first.
    public let days: [ReportDay]
    /// The last day Apple has reported on; nil when no report is ready yet.
    public let reportedThrough: ReportDay?
    public let counts: [CrashCount]

    public init(days: [ReportDay], reportedThrough: ReportDay?, counts: [CrashCount]) {
        self.days = days
        self.reportedThrough = reportedThrough
        self.counts = counts
    }

    enum CodingKeys: String, CodingKey {
        case days, counts
        case reportedThrough = "reported_through"
    }

    public var total: Int {
        counts.map(\.crashes).reduce(0, +)
    }

    /// Crashes on each of ``days``, in order.
    public var perDay: [Int] {
        let byDay = Dictionary(grouping: counts, by: \.day)
        return days.map { byDay[$0, default: []].map(\.crashes).reduce(0, +) }
    }

    /// Crashes by version, device or system, most first.
    public func ranked(by part: KeyPath<CrashCount, String>) -> [(name: String, crashes: Int)] {
        Dictionary(grouping: counts) { $0[keyPath: part] }
            .map { (name: $0.key, crashes: $0.value.map(\.crashes).reduce(0, +)) }
            .sorted { lhs, rhs in
                lhs.crashes == rhs.crashes
                    ? lhs.name.localizedStandardCompare(rhs.name) == .orderedDescending
                    : lhs.crashes > rhs.crashes
            }
    }
}
