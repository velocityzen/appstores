import FP
import Foundation

/// The sales of every app on one day.
public struct DailySales: Sendable, Hashable {
    public let day: ReportDay
    public let sales: [Sale]
}

extension AppStoreConnect {
    /// How long Apple can take to put out a day's report.
    static let salesDelay = 3
    /// How many reports are downloaded at the same time.
    static let reportConcurrency = 8

    /// The sales reports for the last `count` days that have one and for as many before them,
    /// oldest first. Apple puts out a day's report the next morning, Pacific Time.
    public func sales(last count: Int) async -> Result<[DailySales], StoreError> {
        guard let vendorNumber else {
            return .failure(
                .notSetUp(
                    "Downloads need your vendor number: set asc.vendor_number "
                        + "(ASC_VENDOR_NUMBER). App Store Connect shows it under Payments and "
                        + "Financial Reports."
                )
            )
        }
        let yesterday = ReportDay(now(), in: ReportDay.salesTimeZone).adding(days: -1)
        return await yesterday.last(count * 2 + 1)
            .traverseAsync(concurrency: Self.reportConcurrency) { day in
                await sales(on: day, vendor: vendorNumber, age: yesterday.number - day.number)
            }
            .map { $0.compactMap(\.self) }
    }

    /// One day's sales, or nil when its report is not out yet. `age` is how many days before
    /// the latest day that can have one it is.
    func sales(
        on day: ReportDay,
        vendor: String,
        age: Int
    ) async -> Result<DailySales?, StoreError> {
        let name = "sales/\(vendor)/\(day)"
        if let data = cache.data(name), case .success(let sales) = SalesReport.sales(in: data) {
            return .success(DailySales(day: day, sales: sales))
        }
        let report = await client.report(
            "v1/salesReports",
            [
                "filter[frequency]": "DAILY",
                "filter[reportDate]": day.description,
                "filter[reportSubType]": "SUMMARY",
                "filter[reportType]": "SALES",
                "filter[vendorNumber]": vendor,
                "filter[version]": "1_0",
            ]
        )
        if case .failure(.notFound(let message)) = report {
            return .success(noReport(on: day, message: message, age: age, name: name))
        }
        return report.flatMap { data in
            SalesReport.sales(in: data)
                .tap { _ in cache.store(data, as: name) }
                .map { DailySales(day: day, sales: $0) }
        }
    }

    /// Apple answers 404 both for a day without sales and for a report that is not out yet,
    /// and tells them apart only in words. A recent day counts as without sales only when the
    /// message says so.
    private func noReport(
        on day: ReportDay,
        message: String,
        age: Int,
        name: String
    ) -> DailySales? {
        let isSettled = age >= Self.salesDelay
        guard isSettled || message.localizedCaseInsensitiveContains("no sales") else { return nil }
        if isSettled { cache.store(Data(), as: name) }
        return DailySales(day: day, sales: [])
    }
}
