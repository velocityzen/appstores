import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Crash report properties", .hegel)
struct CrashReportProperties {
    /// A row on a day `offset` days into a short stretch, so instances often share days.
    static let rows: Gen<CrashCount> = Gen { tc in
        CrashCount(
            day: ReportDay(number: 20_000 + (try tc.draw(.int(in: 0...4)))),
            version: try tc.draw(.element(of: ["2.4", "2.5"])),
            device: try tc.draw(.element(of: ["iPhone", "iPad"])),
            osVersion: "iOS 27.2",
            crashes: try tc.draw(Draw.counts),
            devices: 5
        )
    }

    /// For each day, the rows are those of the newest instance that has the day, all of them
    /// and no others, whatever order the instances come in.
    @Test(.hegel(testCases: 500))
    func newestInstanceWins() throws {
        try property(reaching: ["a day reported twice", "a day only an older instance has"]) { tc in
            let made = try #draw(.set(of: .int(in: 20_001...20_010), count: 0...5), from: tc)
            let instances = try made.map { number in
                CrashReport.Instance(
                    processedOn: ReportDay(number: number),
                    counts: try tc.draw(.array(of: Self.rows, count: 0...6), named: "rows")
                )
            }
            let merged = CrashReport.merged(instances)

            let days = Set(instances.flatMap { $0.counts.map(\.day) })
            for day in days {
                let reporting = instances.filter { $0.counts.contains { $0.day == day } }
                let newest = try #require(reporting.max { $0.processedOn < $1.processedOn })
                if reporting.count > 1 { try tc.event("a day reported twice") }
                if newest.processedOn != instances.map(\.processedOn).max() {
                    try tc.event("a day only an older instance has")
                }
                #expect(
                    merged.filter { $0.day == day } == newest.counts.filter { $0.day == day },
                    "the rows of \(day)"
                )
            }
            #expect(Set(merged.map(\.day)) == days, "no day is lost or made up")
            #expect(merged.map(\.day) == merged.map(\.day).sorted(), "oldest day first")
        }
    }

    /// Rows read back from a report, whatever order its columns are in.
    @Test
    func readsBack() throws {
        try property { tc in
            let rows = try #draw(.array(of: Self.rows, count: 0...8), from: tc)
            let shift = try #draw(.int(in: 0...6), from: tc)
            let separator = try #draw(.element(of: ["\t", ","]), from: tc)
            func line(_ cells: [String]) -> String {
                (cells[shift...] + cells[..<shift]).joined(separator: separator)
            }
            let head = [
                "Date", "App Version", "Device", "Platform Version", "Crashes", "Unique Devices",
                "New Column",
            ]
            let lines = rows.map {
                line([
                    $0.day.description, $0.version, $0.device, $0.osVersion, "\($0.crashes)",
                    "\($0.devices)", "x",
                ])
            }
            let report = ([line(head)] + lines).joined(separator: "\n") + "\n"
            #expect(CrashReport.counts(in: Data(report.utf8)) == .success(rows))
        }
    }
}
