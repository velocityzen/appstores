import FP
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

    /// Text in a cell stays as it is, whatever it holds besides tabs and line breaks: an app or
    /// a device can have any name.
    @Test(.hegel(testCases: 500))
    func anyText() throws {
        try property { tc in
            let names = try #draw(.array(of: Draw.cells, count: 1...4), from: tc)
            let head =
                "App Name\tDate\tApp Version\tDevice\tPlatform Version\tCrashes\tUnique Devices"
            let lines = names.map { "\($0)\t2026-12-22\t2.5\t\($0)\tiOS 27.2\t3\t5" }
            let mark = try #draw(.element(of: ["", "\u{FEFF}"]), from: tc)
            let text = mark + ([head] + lines).joined(separator: "\n")
            #expect(
                CrashReport.counts(in: Data(text.utf8)).map { $0.map(\.device) } == .success(names)
            )
        }
    }

    /// In a report with commas, a value in quotes can hold commas, line breaks and doubled
    /// quotes.
    @Test(.hegel(testCases: 500))
    func quotedText() throws {
        try property(reaching: ["a comma in a name", "a quote in a name", "a line break in a name"])
        { tc in
            let drawn = try #draw(.array(of: Draw.cells, count: 1...4), from: tc)
            let isBroken = try #draw(.bool(), from: tc)
            if isBroken { try tc.event("a line break in a name") }
            let names = isBroken ? drawn.map { "a\n\($0)b" } : drawn
            if names.contains(where: { $0.contains(",") }) { try tc.event("a comma in a name") }
            if names.contains(where: { $0.contains("\"") }) { try tc.event("a quote in a name") }
            let head = "App Name,Date,App Version,Device,Platform Version,Crashes,Unique Devices"
            let lines = names.map { name in
                let quoted = "\"" + name.replacing("\"", with: "\"\"") + "\""
                return "\(quoted),2026-12-22,2.5,\(quoted),iOS 27.2,3,5"
            }
            let text = ([head] + lines).joined(separator: "\n")
            #expect(
                CrashReport.counts(in: Data(text.utf8)).map { $0.map(\.device) } == .success(names)
            )
        }
    }

    /// A row whose day or numbers are not ones makes the report fail. It is not left out.
    @Test(.hegel(testCases: 300))
    func malformedRow() throws {
        try property { tc in
            let rows = try #draw(.array(of: Self.rows, count: 0...3), from: tc)
            let place = try #draw(.int(in: 0...rows.count), from: tc)
            let bad = try #draw(
                .element(of: [
                    "2026-02-30\t2.5\tiPhone\tiOS\t3\t5", "\t2.5\tiPhone\tiOS\t3\t5",
                    "2026-12-22\t2.5\tiPhone\tiOS\t3.5\t5",
                    "2026-12-22\t2.5\tiPhone\tiOS\t1,204\t5",
                    "2026-12-22\t2.5\tiPhone\tiOS\t-3\t5",
                    "2026-12-22\t2.5\tiPhone\tiOS\t9223372036854775807\t5",
                    "2026-12-22\t2.5\tiPhone\tiOS\t3", "2026-12-22\t2.5\tiPhone\tiOS\tthree\t5",
                ]),
                from: tc
            )
            var lines = rows.map {
                "\($0.day)\t\($0.version)\t\($0.device)\t\($0.osVersion)\t\($0.crashes)\t\($0.devices)"
            }
            lines.insert(bad, at: place)
            let head = "Date\tApp Version\tDevice\tPlatform Version\tCrashes\tUnique Devices"
            #expect(
                CrashReport.counts(in: Data(([head] + lines).joined(separator: "\n").utf8))
                    .isFailure
            )
        }
    }
}
