import Foundation
import Testing

@testable import AppStoresKit

@Suite("Text reports")
struct TextReportTests {
    let report = TextReport(now: .noon)

    static let sales = AppSales(
        of: .wool,
        in: ReportDay.day("2026-12-22").last(4).enumerated().map { index, day in
            DailySales(day: day, sales: [SalesTests.downloads([10, 10, 5, 25][index])])
        },
        last: 2
    )

    static let crashes = StoreCrashes(
        days: ReportDay.day("2026-12-22").last(2),
        reportedThrough: .day("2026-12-22"),
        counts: [
            CrashCount(
                day: .day("2026-12-22"),
                version: "2.4",
                device: "iPhone",
                osVersion: "iOS 27.2",
                crashes: 1_204,
                devices: 9
            )
        ]
    )

    @Test("an app shows its versions, build, downloads, crashes and reviews")
    func full() {
        let status = AppStatus.test(
            versions: .success([
                .test("2.4", .live, phased: PhasedRelease(state: .active, day: 3)),
                .test("2.5", .rejected),
            ]),
            builds: .success([.test("118", .valid)]),
            sales: .success(Self.sales),
            storeCrashes: .success(Self.crashes),
            crashes: .success([.test("C1", hoursAgo: 2)]),
            reviews: .success([.test("R", 2, title: "Sync broke"), .test("R2", 5)])
        )
        let lines = report.appLines(status)
        #expect(lines[1] == "Wool  com.example.wool")
        #expect(lines[2] == "  ✓ iOS 2.4 on the App Store · phased release, day 3 of 7")
        #expect(lines[3] == "  ✗ iOS 2.5 rejected")
        #expect(lines[4].contains("build 2.5 (118)") && lines[4].hasSuffix("uploaded 3h ago"))
        #expect(lines[5].contains("30 downloads +50% ▃█"))
        #expect(lines[6].contains("App Store crashes ▁█ · 2.4: "))
        #expect(
            lines[7]
                == "  ✗ 1 TestFlight crash · latest 2h ago in 2.5 (118) on iPhone17,1, iOS 27.2"
        )
        #expect(lines[8].hasSuffix("from 2 reviews · latest ★★☆☆☆ Sync broke, 1d ago"))
    }

    @Test("what is not turned on says how, and what failed says why")
    func unavailable() {
        let lines = report.appLines(.test(reviews: .failure(.forbidden("no role"))))
        #expect(lines.contains { $0.contains("no vendor number") && !$0.contains("⚠") })
        #expect(lines.contains { $0.contains("⚠ Reviews: ") && $0.contains("no role") })
    }

    @Test("a customer's text cannot move the cursor or color the terminal")
    func controlCharacters() {
        let review = Review(
            id: "R",
            rating: 1,
            title: "Bad\u{1B}[2J\u{7}\nnews",
            body: "one\u{1B}[31m\ntwo\r",
            nickname: "s\u{9B}m",
            territory: "USA",
            createdAt: .noon
        )
        let text = report.render(reviews: [AppDetails(app: .wool, details: .success([review]))])
        let controls = text.unicodeScalars.filter {
            $0.properties.generalCategory == .control && $0 != "\n"
        }
        #expect(controls.isEmpty)
        #expect(text.contains("Bad[2J news"))
    }

    @Test("a watch lists what changed, and a failed refresh keeps the last screen")
    func watched() {
        let log = ChangeLog()
        _ = log.record(.test(.test()))
        let watched = log.record(.test(.test(reviews: .success([.test("R", 1, title: "Sync")]))))
        let text = report.render(watched)
        #expect(text.contains("New since the watch began") && text.contains("Wool  ★☆☆☆☆ Sync"))
        let failed = report.render(
            watched,
            refreshFailed: .server(status: 503, message: "busy"),
            lastAttempt: .noon
        )
        #expect(failed.hasPrefix(text) && failed.contains("busy") && failed.contains("retrying"))
        #expect(!report.render(watched.withoutChanges).contains("New since"))
    }

    @Test("the summary names versions that wait for the developer before any numbers")
    func summary() {
        let quiet = StatusSnapshot.test(
            .test(sales: .success(Self.sales), storeCrashes: .success(Self.crashes))
        )
        #expect(quiet.summary.hasPrefix("1 app · 30 downloads · ") && !quiet.needsDeveloper)
        let refused = StatusSnapshot.test(.test(versions: .success([.test("2.5", .rejected)])))
        #expect(refused.summary == "Wool iOS 2.5 is rejected" && refused.needsDeveloper)
    }

    @Test("plain style has no escape codes, colored style has")
    func styles() {
        let snapshot = StatusSnapshot.test(.test())
        #expect(!report.render(snapshot).contains("\u{1B}"))
        let colored = TextReport(style: TerminalStyle(isColored: true), now: .noon)
        #expect(colored.render(snapshot).contains("\u{1B}["))
    }

    @Test("a day table lines up and ends with its total")
    func downloads() {
        let text = report.render(sales: [AppDetails(app: .wool, details: .success(Self.sales))])
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines.contains { $0.hasPrefix("  2026-12-22") && $0.contains("25") })
        #expect(lines.contains { $0.hasPrefix("  Total") && $0.contains("30") })
        #expect(text.contains("Downloads by country: US 30"))
    }
}
