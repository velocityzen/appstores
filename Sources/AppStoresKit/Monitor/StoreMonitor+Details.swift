import FP
import Foundation

extension StoreMonitor {
    /// Each app's sales, day by day.
    public func sales(_ query: StatusQuery) async -> Result<[AppDetails<AppSales>], StoreError> {
        await apps(query).flatMapAsync { apps in
            await connect.sales(last: query.days).map { sales in
                apps.map { app in
                    AppDetails(
                        app: app,
                        details: .success(AppSales(of: app, in: sales, last: query.days))
                    )
                }
            }
        }
    }

    /// Each app's crashes, on the App Store and in TestFlight.
    public func crashes(_ query: StatusQuery) async -> Result<[AppCrashes], StoreError> {
        await each(query) { app in
            async let store = connect.storeCrashes(of: app, last: query.days)
            async let testFlight = buildsAndCrashes(of: app, since: start(of: query)).1
            return AppCrashes(
                app: app,
                store: Reading(await store),
                testFlight: Reading(await testFlight)
            )
        }
    }

    /// Each app's reviews, newest first.
    public func reviews(_ query: StatusQuery) async -> Result<[AppDetails<[Review]>], StoreError> {
        await each(query) { app in
            AppDetails(app: app, details: await connect.reviews(of: app, since: start(of: query)))
        }
    }

    /// Whether Apple makes analytics reports for each app.
    public func analytics(
        _ query: StatusQuery
    ) async -> Result<[(app: StoreApp, access: Result<AnalyticsAccess, StoreError>)], StoreError> {
        await each(query) { app in (app: app, access: await connect.analytics(of: app)) }
    }

    func start(of query: StatusQuery) -> Date {
        connect.now().addingTimeInterval(-Double(query.days) * 86_400)
    }

    /// Reads something of each app a query picks, several apps at the same time.
    private func each<Value: Sendable>(
        _ query: StatusQuery,
        _ read: @escaping @Sendable (StoreApp) async -> Value
    ) async -> Result<[Value], StoreError> {
        await apps(query).flatMapAsync { apps in
            await apps.traverseAsync(concurrency: query.concurrency) { app in
                .success(await read(app))
            }
        }
    }
}
