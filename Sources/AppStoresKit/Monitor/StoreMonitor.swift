import FP
import Foundation

/// Takes snapshots of how the apps in App Store Connect do.
public struct StoreMonitor: Sendable {
    public let connect: AppStoreConnect

    public init(connect: AppStoreConnect) {
        self.connect = connect
    }

    /// The apps a query picks.
    public func apps(_ query: StatusQuery) async -> Result<[StoreApp], StoreError> {
        await connect.apps().flatMap {
            StoreApp.picked(by: query.apps, exactly: query.namesExactly, from: $0)
        }
    }

    /// Fails only when the apps cannot be listed. Anything else that cannot be read says so in
    /// its own place.
    public func snapshot(_ query: StatusQuery) async -> Result<StatusSnapshot, StoreError> {
        await apps(query).mapAsync { apps in
            // Sales reports cover every app at once, so they are read once.
            let sales = apps.isEmpty ? .success([]) : await connect.sales(last: query.days)
            let statuses: Result<[AppStatus], Never> =
                await apps.traverseAsync(concurrency: query.concurrency) { app in
                    .success(await status(of: app, sales: sales, days: query.days))
                }
            return StatusSnapshot(
                apps: statuses.get(),
                days: query.days,
                quota: connect.quota,
                fetchedAt: connect.now()
            )
        }
    }

    func status(
        of app: StoreApp,
        sales: Result<[DailySales], StoreError>,
        days: Int
    ) async -> AppStatus {
        let since = connect.now().addingTimeInterval(-Double(days) * 86_400)
        async let versions = connect.versions(of: app)
        async let feedback = buildsAndCrashes(of: app, since: since)
        async let storeCrashes = connect.storeCrashes(of: app, last: days)
        async let reviews = connect.reviews(of: app, since: since)
        let (builds, crashes) = await feedback
        return AppStatus(
            app: app,
            versions: Reading(await versions),
            builds: Reading(builds),
            sales: Reading(sales.map { AppSales(of: app, in: $0, last: days) }),
            storeCrashes: Reading(await storeCrashes),
            testFlightCrashes: Reading(crashes),
            reviews: Reading(await reviews)
        )
    }

    /// The builds first, as they name the version a crash was in.
    func buildsAndCrashes(
        of app: StoreApp,
        since date: Date
    ) async -> (Result<[Build], StoreError>, Result<[TestFlightCrash], StoreError>) {
        let builds = await connect.builds(of: app)
        let crashes = await connect.testFlightCrashes(
            of: app,
            since: date,
            builds: builds.getOrElse([])
        )
        return (builds, crashes)
    }
}

extension AppSales {
    init(of app: StoreApp, in reports: [DailySales], last count: Int) {
        self.init(of: app, in: reports.map { (day: $0.day, sales: $0.sales) }, last: count)
    }
}
