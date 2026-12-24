import FP
import Foundation

/// One part of several apps' status, in full.
public struct AppDetails<Value: Encodable & Sendable>: Encodable, Sendable {
    public let app: StoreApp
    public let details: Reading<Value>

    public init(app: StoreApp, details: Result<Value, StoreError>) {
        self.app = app
        self.details = Reading(details)
    }
}

/// An app's crashes, on the App Store and in TestFlight.
public struct AppCrashes: Encodable, Sendable {
    public let app: StoreApp
    public let store: Reading<StoreCrashes>
    public let testFlight: Reading<[TestFlightCrash]>

    enum CodingKeys: String, CodingKey {
        case app, store
        case testFlight = "testflight"
    }
}

extension TextReport {
    // MARK: - Downloads

    /// A line per day, their total, then the countries with most downloads.
    public func render(sales apps: [AppDetails<AppSales>]) -> String {
        lines("Downloads", apps) { sales in
            guard !sales.days.isEmpty else { return ["  no sales reports yet"] }
            let head = ["Day", "Downloads", "Redownloads", "Updates", "In-app", "Proceeds"]
            let days = sales.days.map { row($0.day.description, $0.totals) }
            let table = Columns.lines(
                [head] + days + [row("Total", sales.total)],
                [.left, .right, .right, .right, .right, .left]
            )
            return table.enumerated().map { index, line in
                let isEdge = index == 0 || index == table.count - 1
                return "  " + (isEdge ? style.paint(line, index == 0 ? .dim : .bold) : line)
            }
                + (sales.trend.map { ["", "  \(trend($0)) downloads against the days before"] }
                    ?? [])
                + countries(sales.countries)
        }
    }

    private func row(_ name: String, _ totals: SalesTotals) -> [String] {
        [
            name, totals.downloads.formatted(), totals.redownloads.formatted(),
            totals.updates.formatted(), totals.inAppPurchases.formatted(),
            Self.money(totals.proceeds),
        ]
    }

    private func countries(_ countries: [AppSales.Country]) -> [String] {
        guard !countries.isEmpty else { return [] }
        let top = countries.prefix(10).map { "\($0.code.singleLine()) \($0.downloads.formatted())" }
            .joined(separator: " · ")
        let more = countries.count > 10 ? " · \(countries.count - 10) more" : ""
        return ["", "  " + style.dim("Downloads by country: ") + top + style.dim(more)]
    }

    // MARK: - Crashes

    /// The App Store's crashes by version, device and system, then each TestFlight crash.
    public func render(crashes apps: [AppCrashes]) -> String {
        apps.flatMap { app in
            heading(app.app)
                + app.store.result.match(storeCrashes) { [unavailable("App Store crashes", $0)] }
                + app.testFlight.result.match(testFlightCrashes) {
                    [unavailable("TestFlight crashes", $0)]
                }
        }
        .dropFirst()
        .joined(separator: "\n")
    }

    private func storeCrashes(_ crashes: StoreCrashes) -> [String] {
        guard crashes.total > 0 else { return [crashesLine(crashes)] }
        return [crashesLine(crashes)]
            + ranking("version", crashes.ranked(by: \.version))
            + ranking("device", crashes.ranked(by: \.device))
            + ranking("system", crashes.ranked(by: \.osVersion))
    }

    /// `    by device   iPhone: 30 · iPad: 12`
    private func ranking(_ part: String, _ ranked: [(name: String, crashes: Int)]) -> [String] {
        let shown = ranked.prefix(8).map { "\($0.name.singleLine()): \($0.crashes.formatted())" }
            .joined(separator: " · ")
        let more = ranked.count > 8 ? " · \(ranked.count - 8) more" : ""
        return ["    " + style.dim("by \(part)".padded(to: 12)) + shown + style.dim(more)]
    }

    private func testFlightCrashes(_ crashes: [TestFlightCrash]) -> [String] {
        guard !crashes.isEmpty else { return [testFlightLine(crashes)] }
        return [line(.bad, counted(crashes.count, "TestFlight crash", "TestFlight crashes"))]
            + crashes.flatMap { crash in
                [
                    "    \(ago(crash.createdAt).padded(to: 8)) \(crash.id.singleLine())"
                        + style.dim(
                            place(crash)
                                + (crash.uptime.map { ", after \(Elapsed.format($0))" } ?? "")
                        ),
                    crash.comment.map { "             \($0.singleLine(limit: 200))" },
                ]
                .compactMap(\.self)
            }
            + ["", "    " + style.dim("`appstores crash-log <id>` prints a crash's log")]
    }

    // MARK: - Reviews

    public func render(reviews apps: [AppDetails<[Review]>]) -> String {
        lines("Reviews", apps) { reviews in
            guard !reviews.isEmpty else { return [reviewsLine(reviews)] }
            return reviews.flatMap(reviewLines)
        }
    }

    private func reviewLines(_ review: Review) -> [String] {
        let by = [
            review.nickname?.singleLine(limit: 40), review.territory?.singleLine(),
            ago(review.createdAt),
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
        let title = (review.title ?? "").singleLine()
        let text = (review.body ?? "").printable.split(whereSeparator: \.isNewline)
        return [
            "  " + style.paint(Self.stars(review.rating), .yellow) + " "
                + style.paint(title, .bold) + "  " + style.dim(by)
        ] + text.map { "        \($0.trimmingCharacters(in: .whitespaces))" }
    }

    // MARK: - Shared

    private func lines<Value>(
        _ what: String,
        _ apps: [AppDetails<Value>],
        _ render: (Value) -> [String]
    ) -> String {
        apps.flatMap { app in
            heading(app.app)
                + app.details.result.match(render) { [unavailable(what, $0)] }
        }
        .dropFirst()
        .joined(separator: "\n")
    }
}
