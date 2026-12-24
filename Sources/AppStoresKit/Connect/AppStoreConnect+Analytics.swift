import FP
import Foundation

/// Whether Apple makes analytics reports for an app, which App Store crash counts come from.
public enum AnalyticsAccess: Sendable, Hashable {
    /// Reports are made daily for the request with this ID.
    case on(requestID: String)
    /// Apple stopped making them, as nobody read them for a long time.
    case stopped
    /// Nobody asked for them.
    case off
}

extension AppStoreConnect {
    /// Apple's name for the report of crashes by version, device and system.
    static let crashReportName = "App Crashes"

    /// The crashes App Store users had over the last `count` days Apple has reported on.
    ///
    /// They are of users who share data with developers, and Apple leaves out rows of fewer
    /// than five users.
    public func storeCrashes(
        of app: StoreApp,
        last count: Int
    ) async -> Result<StoreCrashes, StoreError> {
        await analytics(of: app)
            .flatMap { access in Self.requestID(access, app: app) }
            .flatMapAsync { await crashInstances(of: $0) }
            .flatMapAsync { await crashes(in: $0, last: count) }
    }

    /// Whether Apple makes analytics reports for an app.
    public func analytics(of app: StoreApp) async -> Result<AnalyticsAccess, StoreError> {
        await client.document(
            "v1/apps/\(app.id)/analyticsReportRequests",
            ["filter[accessType]": "ONGOING", "limit": "200"],
            as: [Resource<ReportRequestAttributes>].self
        )
        .map { document in
            let running = document.data.first { $0.attributes.stoppedDueToInactivity != true }
            return running.map { .on(requestID: $0.id) }
                ?? (document.data.isEmpty ? .off : .stopped)
        }
    }

    /// Asks Apple to make analytics reports for an app every day from now on. The first come
    /// within two days. It needs a key with the Admin role.
    public func requestAnalytics(for app: StoreApp) async -> Result<Void, StoreError> {
        await client.post("v1/analyticsReportRequests", body: ReportRequestCreation(appID: app.id))
    }

    // MARK: - Steps

    static func requestID(_ access: AnalyticsAccess, app: StoreApp) -> Result<String, StoreError> {
        let enable = "run `appstores analytics enable \(app.bundleID)`"
        return switch access {
            case .on(let id): .success(id)
            case .stopped:
                .failure(
                    .notSetUp(
                        "Apple stopped reporting App Store crashes, as nobody read the "
                            + "reports; to start again, \(enable)"
                    )
                )
            case .off:
                .failure(.notSetUp("App Store crash counts are off; to turn them on, \(enable)"))
        }
    }

    /// What Apple made available each day of the crash report; empty until the first is made.
    func crashInstances(
        of requestID: String
    ) async -> Result<[Resource<ReportInstanceAttributes>], StoreError> {
        await client.document(
            "v1/analyticsReportRequests/\(requestID)/reports",
            ["filter[name]": Self.crashReportName, "limit": "200"],
            as: [Resource<ReportAttributes>].self
        )
        .map { document in
            document.data.first {
                $0.attributes.name?.lowercased() == Self.crashReportName.lowercased()
            }
        }
        .flatMapAsync { report in
            guard let report else { return .success([]) }
            return await client.all(
                "v1/analyticsReports/\(report.id)/instances",
                ["filter[granularity]": "DAILY", "limit": "200"]
            ) { (document: Document<[Resource<ReportInstanceAttributes>]>) in document.data }
        }
    }

    /// The crashes of the last `count` reported days. An instance has rows for the day before
    /// it was made and for earlier ones, so older instances than the first day are not read.
    func crashes(
        in instances: [Resource<ReportInstanceAttributes>],
        last count: Int
    ) async -> Result<StoreCrashes, StoreError> {
        let made = instances.map(\.attributes.processingDate).max()
        let reportedThrough = made?.adding(days: -1)
        let yesterday = ReportDay(now(), in: .gmt).adding(days: -1)
        let days = (reportedThrough ?? yesterday).last(StatusQuery.dayRange.clamp(count))
        let needed = instances.filter { instance in
            days.first.map { instance.attributes.processingDate > $0 } ?? false
        }
        .map { (id: $0.id, processedOn: $0.attributes.processingDate) }
        return await needed.traverseAsync(concurrency: Self.reportConcurrency) { instance in
            await counts(inInstance: instance.id)
                .map { CrashReport.Instance(processedOn: instance.processedOn, counts: $0) }
        }
        .map { read in
            let shown = Set(days)
            return StoreCrashes(
                days: days,
                reportedThrough: reportedThrough,
                counts: CrashReport.merged(read).filter { shown.contains($0.day) }
            )
        }
    }

    /// Every row of an instance: it can come in several segments.
    func counts(inInstance id: String) async -> Result<[CrashCount], StoreError> {
        let name = "crashes-1/\(id)"
        if let data = cache.data(name),
            case .success(let counts) = JSONCoding.decode([CrashCount].self, from: data)
        {
            return .success(counts)
        }
        return await client.all(
            "v1/analyticsReportInstances/\(id)/segments",
            ["limit": "200"]
        ) { (document: Document<[Resource<ReportSegmentAttributes>]>) in document.data }
        .flatMapAsync { segments in
            // The links work for five minutes, so they are followed at once.
            await segments.traverseAsync { segment in
                await client.download(segment.attributes.url).flatMap(CrashReport.counts(in:))
            }
        }
        .map { segments in
            // Without a segment the instance is not finished: that is not worth keeping.
            segments.isEmpty ? [] : kept(segments.flatMap(\.self), as: name)
        }
    }

    /// The rows, once they are in the cache.
    private func kept(_ counts: [CrashCount], as name: String) -> [CrashCount] {
        if case .success(let data) = JSONCoding.data(counts) { cache.store(data, as: name) }
        return counts
    }
}

struct ReportRequestAttributes: Decodable {
    let stoppedDueToInactivity: Bool?
}

struct ReportAttributes: Decodable {
    let name: String?
}

struct ReportInstanceAttributes: Decodable, Sendable {
    let processingDate: ReportDay
}

struct ReportSegmentAttributes: Decodable, Sendable {
    let url: URL
}

/// The body that asks for ongoing analytics reports.
struct ReportRequestCreation: Encodable {
    struct Content: Encodable {
        let type = "analyticsReportRequests"
        let attributes = ["accessType": "ONGOING"]
        let relationships: [String: Related]
    }

    struct Related: Encodable {
        let data: [String: String]
    }

    let data: Content

    init(appID: String) {
        data = Content(relationships: ["app": Related(data: ["type": "apps", "id": appID])])
    }
}
