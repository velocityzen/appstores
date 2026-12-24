import FP
import Foundation

/// What to look at.
public struct StatusQuery: Sendable, Hashable {
    /// Names, bundle IDs or Apple IDs; empty for every app.
    public var apps: [String]
    /// Whether part of a name is not enough, for a command that changes something.
    public var namesExactly: Bool
    /// How many days of downloads, crashes and reviews to add up.
    public var days: Int { didSet { days = Self.dayRange.clamp(days) } }
    /// How many apps are read at the same time.
    public var concurrency: Int { didSet { concurrency = max(1, concurrency) } }

    /// Apple keeps daily reports for a year, and half of them are compared with the others.
    static let dayRange = 1...180

    public init(
        apps: [String] = [],
        namesExactly: Bool = false,
        days: Int = 7,
        concurrency: Int = 4
    ) {
        self.apps = apps
        self.namesExactly = namesExactly
        self.days = Self.dayRange.clamp(days)
        self.concurrency = max(1, concurrency)
    }
}

/// How one app does.
public struct AppStatus: Encodable, Sendable, Equatable {
    public let app: StoreApp
    public let versions: Reading<[AppVersion]>
    /// The latest builds, newest first.
    public let builds: Reading<[Build]>
    public let sales: Reading<AppSales>
    public let storeCrashes: Reading<StoreCrashes>
    public let testFlightCrashes: Reading<[TestFlightCrash]>
    public let reviews: Reading<[Review]>

    public init(
        app: StoreApp,
        versions: Reading<[AppVersion]>,
        builds: Reading<[Build]>,
        sales: Reading<AppSales>,
        storeCrashes: Reading<StoreCrashes>,
        testFlightCrashes: Reading<[TestFlightCrash]>,
        reviews: Reading<[Review]>
    ) {
        self.app = app
        self.versions = versions
        self.builds = builds
        self.sales = sales
        self.storeCrashes = storeCrashes
        self.testFlightCrashes = testFlightCrashes
        self.reviews = reviews
    }

    enum CodingKeys: String, CodingKey {
        case app, versions, builds, sales, reviews
        case storeCrashes = "store_crashes"
        case testFlightCrashes = "testflight_crashes"
    }
}

/// How the apps did when the snapshot was taken.
public struct StatusSnapshot: Encodable, Sendable, Equatable {
    public let apps: [AppStatus]
    /// How many days its numbers cover.
    public let days: Int
    public let quota: Quota?
    public let fetchedAt: Date

    public init(apps: [AppStatus], days: Int, quota: Quota?, fetchedAt: Date) {
        self.apps = apps
        self.days = days
        self.quota = quota
        self.fetchedAt = fetchedAt
    }

    enum CodingKeys: String, CodingKey {
        case apps, days, quota
        case fetchedAt = "fetched_at"
    }

    public func json() -> Result<String, StoreError> {
        JSONCoding.encode(self)
    }
}

extension ClosedRange {
    /// The nearest value in the range.
    func clamp(_ value: Bound) -> Bound {
        Swift.min(Swift.max(value, lowerBound), upperBound)
    }
}
