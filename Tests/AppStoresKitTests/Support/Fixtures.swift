import FPRetry
import Foundation

@testable import AppStoresKit

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

extension APIKey {
    /// A key made for each test run, so no private key is in the repository.
    static let test = APIKey(id: "KEY123", issuerID: "issuer-1", privateKey: .init())
}

extension Date {
    /// 2026-12-24 20:00 GMT, noon in California.
    static let noon = Date(timeIntervalSince1970: 1_798_142_400)

    static func hoursAgo(_ hours: Double) -> Date {
        noon.addingTimeInterval(-hours * 3_600)
    }
}

extension ReportDay {
    static func day(_ text: String) -> ReportDay {
        ReportDay(text) ?? ReportDay(number: 0)
    }
}

extension StoreApp {
    static let wool = StoreApp(id: "111", name: "Wool", bundleID: "com.example.wool", sku: "WOOL")
    static let movies = StoreApp(
        id: "222",
        name: "Movie Goer",
        bundleID: "com.example.movies",
        sku: "MOVIES"
    )
}

extension AppStoreConnect {
    static func stubbed(
        _ transport: StubTransport,
        vendor: String? = "850",
        cache: ReportCache = .off,
        now: Date = .noon
    ) -> AppStoreConnect {
        AppStoreConnect(
            key: .test,
            vendorNumber: vendor,
            transport: transport,
            cache: cache,
            retryPolicy: RetryPolicy.constantDelay(.zero).and(.limitRetries(2)),
            now: { now }
        )
    }
}

/// A folder for one test, removed after it.
func withTemporaryFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
    let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

enum SalesFixture {
    static let header =
        "Provider\tSKU\tProduct Type Identifier\tUnits\tDeveloper Proceeds\tCountry Code\t"
        + "Currency of Proceeds\tApple Identifier\tParent Identifier"

    static func row(
        _ type: String,
        units: String,
        proceeds: String = "0",
        country: String = "US",
        currency: String = "USD",
        appleID: String = "111",
        parent: String = " "
    ) -> String {
        ["APPLE", "SKU", type, units, proceeds, country, currency, appleID, parent]
            .joined(separator: "\t")
    }

    static func report(_ rows: String...) -> String {
        ([header] + rows).joined(separator: "\n") + "\n"
    }
}

enum CrashFixture {
    static let header =
        "Date\tApp Name\tApp Apple Identifier\tApp Version\tDevice\tPlatform Version\tCrashes\t"
        + "Unique Devices"

    static func report(_ rows: (day: String, version: String, crashes: Int)...) -> String {
        ([header]
            + rows.map { "\($0.day)\tWool\t111\t\($0.version)\tiPhone\tiOS 27.2\t\($0.crashes)\t5" })
            .joined(separator: "\n")
    }
}

extension TestFlightCrash {
    static func test(_ id: String, hoursAgo: Double = 1) -> TestFlightCrash {
        TestFlightCrash(
            id: id,
            createdAt: .hoursAgo(hoursAgo),
            comment: nil,
            deviceModel: "iPhone17,1",
            osVersion: "27.2",
            platform: .iOS,
            uptime: 93,
            build: "2.5 (118)"
        )
    }
}

extension Review {
    static func test(_ id: String, _ rating: Int, title: String = "Title") -> Review {
        Review(
            id: id,
            rating: rating,
            title: title,
            body: "Body",
            nickname: "sam",
            territory: "USA",
            createdAt: .hoursAgo(26)
        )
    }
}

extension AppVersion {
    static func test(
        _ number: String,
        _ state: VersionState,
        phased: PhasedRelease? = nil
    ) -> AppVersion {
        AppVersion(
            id: "v\(number)",
            platform: .iOS,
            number: number,
            state: state,
            phasedRelease: phased
        )
    }
}

extension Build {
    static func test(_ number: String, _ processing: Processing) -> Build {
        Build(
            id: "b\(number)",
            version: "2.5",
            number: number,
            platform: .iOS,
            processing: processing,
            uploadedAt: .hoursAgo(3)
        )
    }
}

extension AppStatus {
    static func test(
        versions: Result<[AppVersion], StoreError> = .success([]),
        builds: Result<[Build], StoreError> = .success([]),
        sales: Result<AppSales, StoreError> = .failure(.notSetUp("no vendor number")),
        storeCrashes: Result<StoreCrashes, StoreError> = .failure(.notSetUp("crashes are off")),
        crashes: Result<[TestFlightCrash], StoreError> = .success([]),
        reviews: Result<[Review], StoreError> = .success([])
    ) -> AppStatus {
        AppStatus(
            app: .wool,
            versions: Reading(versions),
            builds: Reading(builds),
            sales: Reading(sales),
            storeCrashes: Reading(storeCrashes),
            testFlightCrashes: Reading(crashes),
            reviews: Reading(reviews)
        )
    }
}

extension StatusSnapshot {
    static func test(_ apps: AppStatus...) -> StatusSnapshot {
        StatusSnapshot(
            apps: apps,
            days: 7,
            quota: Quota(limit: 3500, remaining: 3412),
            fetchedAt: .noon
        )
    }
}
