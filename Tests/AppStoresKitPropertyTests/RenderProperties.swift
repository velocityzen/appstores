import FP
import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Rendering properties", .hegel)
struct RenderProperties {
    static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control
    }

    /// Text from a person is one line that the terminal only shows, within its limit.
    @Test(.hegel(testCases: 500))
    func singleLine() throws {
        try property(reaching: ["had control characters", "was cut"]) { tc in
            let text = try #draw(Draw.peopleText, from: tc)
            let limit = try #draw(.optional(.int(in: 0...20)), from: tc)
            let line = text.singleLine(limit: limit)
            let controls = line.unicodeScalars.filter(Self.isControl)
            #expect(controls.isEmpty, "nothing to act on")
            let lineBreaks = line.filter(\.isNewline)
            #expect(lineBreaks.isEmpty, "one line")
            if let limit { #expect(line.count <= limit, "at most \(limit) characters") }
            if text.unicodeScalars.contains(where: Self.isControl) {
                try tc.event("had control characters")
            }
            if line != text.singleLine() { try tc.event("was cut") }
        }
    }

    static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        "\r\n\u{0B}\u{0C}\u{85}".unicodeScalars.contains(scalar)
    }

    /// Words with any space or line break between them stay apart on one line.
    @Test(.hegel(testCases: 500))
    func wordsStayApart() throws {
        try property { tc in
            let words = try #draw(
                .array(of: .string(of: .characters("aé1"), count: 1...4), count: 0...5),
                from: tc
            )
            let space = try #draw(
                .element(of: [
                    " ", "\n", "\r", "\r\n", "\t", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}",
                    "\u{2029}", "\u{A0}",
                ]),
                from: tc
            )
            #expect(words.joined(separator: space).singleLine() == words.joined(separator: " "))
        }
    }

    /// A trend reads as its nearest whole percent with its sign, and one that rounds to zero as
    /// a plain `0%`.
    @Test(.hegel(testCases: 500))
    func trend() throws {
        try property(reaching: ["zero", "more", "fewer"]) { tc in
            let thousandths = try #draw(
                .oneOf(
                    .element(of: [0, 4, 5, 6, -4, -5, -6, 14, 15, 16]),
                    .int(in: -1_000...20_000)
                ),
                from: tc
            )
            let text = TextReport(style: TerminalStyle(isColored: true)).trend(
                Double(thousandths) / 1_000
            )
            let plain = TextReport().trend(Double(thousandths) / 1_000)
            let number = try #require(Int(plain.filter { $0.isNumber || $0 == "-" }))
            #expect(abs(number * 10 - thousandths) <= 5, "the nearest percent")
            try tc.event(number == 0 ? "zero" : number > 0 ? "more" : "fewer")
            #expect(plain.hasPrefix("+") == (number > 0))
            #expect(plain.hasPrefix("-") == (number < 0))
            let style = TerminalStyle(isColored: true)
            #expect(
                text
                    == (number == 0
                        ? style.dim(plain) : style.paint(plain, number > 0 ? .green : .red))
            )
        }
    }

    /// Each bar is the value's share of the largest in sevenths, rounded up.
    @Test(.hegel(testCases: 500))
    func sparklineHeights() throws {
        try property { tc in
            let values = try #draw(
                .array(of: .oneOf(.int(in: 0...10), .int(in: 0...1_000_000)), count: 1...14),
                from: tc
            )
            let top = max(1, values.max() ?? 1)
            let expected = String(values.map { Sparkline.bars[($0 * 7 + top - 1) / top] })
            #expect(Sparkline.draw(values.map(Double.init)) == expected)
        }
    }

    /// Text on several lines keeps its line breaks and tabs, and every other character that is
    /// not a control character.
    @Test(.hegel(testCases: 500))
    func printable() throws {
        try property { tc in
            let text = try #draw(Draw.peopleText, from: tc)
            let kept = Array(text.printable.unicodeScalars)
            // Every kind of line break is one line feed.
            let breaks = String(
                text.map { $0.unicodeScalars.allSatisfy(Self.isLineBreak) ? "\n" : $0 }
            )
            let expected = breaks.unicodeScalars.filter {
                !Self.isControl($0) || $0 == "\n" || $0 == "\t"
            }
            #expect(kept == Array(expected))
        }
    }

    /// Bars are as many as the values and in their order: a larger value never has a lower bar,
    /// the largest has the highest, and only zero and below have the lowest.
    @Test(.hegel(testCases: 500))
    func sparkline() throws {
        try property(reaching: ["a refund day", "a tiny share"]) { tc in
            let values = try #draw(
                .array(
                    of: .oneOf(
                        .element(of: [0, 1, -3, 1e-9, 1e12]),
                        .double(in: -10...1_000)
                    ),
                    count: 0...14
                ),
                from: tc
            )
            let heights = try Sparkline.draw(values).map { bar in
                try #require(Sparkline.bars.firstIndex(of: bar))
            }
            try #require(heights.count == values.count)
            for (value, height) in zip(values, heights) {
                #expect((height == 0) == (value <= 0), "only zero and below are lowest")
                if value < 0 { try tc.event("a refund day") }
                if value > 0, height == 1 { try tc.event("a tiny share") }
            }
            let sorted = zip(values, heights).sorted { $0.0 < $1.0 }.map(\.1)
            #expect(sorted == sorted.sorted(), "in the order of the values")
            if let top = values.max(), top > 0 {
                #expect(heights.max() == Sparkline.bars.count - 1, "the largest is highest")
            }
        }
    }

    /// Any text where a person or a device can put some, and where App Store Connect has names.
    static let status: Gen<AppStatus> = Gen { tc in
        func text() throws -> String { try tc.draw(Draw.peopleText) }
        func error() throws -> StoreError { .forbidden(try text()) }
        let day = ReportDay(number: 20_000)
        let app = StoreApp(id: "1", name: try text(), bundleID: try text(), sku: "S")
        let version = AppVersion(
            id: "v",
            platform: .other(try text()),
            number: try text(),
            state: VersionState(rawValue: try text())
        )
        let build = Build(
            id: "b",
            version: try text(),
            number: try text(),
            platform: nil,
            processing: .valid,
            uploadedAt: .noon
        )
        let crash = TestFlightCrash(
            id: try text(),
            createdAt: .noon,
            comment: try text(),
            deviceModel: try text(),
            osVersion: try text(),
            platform: .iOS,
            uptime: 1,
            build: try text()
        )
        let review = Review(
            id: "r",
            rating: try tc.draw(.int(in: -1...7)),
            title: try text(),
            body: try text(),
            nickname: try text(),
            territory: try text(),
            createdAt: .noon
        )
        let count = CrashCount(
            day: day,
            version: try text(),
            device: try text(),
            osVersion: try text(),
            crashes: 3,
            devices: 5
        )
        let sale = Sale(
            kind: .download,
            appleID: "1",
            parentSKU: nil,
            units: 3,
            proceedsPerUnit: 1,
            currency: try text(),
            country: try text()
        )
        let fails = try tc.draw(.bool(probability: 0.2))
        func reading<T: Sendable>(_ value: T) throws -> Reading<T> {
            Reading(fails ? .failure(try error()) : .success(value))
        }
        return AppStatus(
            app: app,
            versions: try reading([version]),
            builds: try reading([build]),
            sales: try reading(AppSales(of: app, in: [(day: day, sales: [sale])], last: 1)),
            storeCrashes: try reading(
                StoreCrashes(days: [day], reportedThrough: day, counts: [count])
            ),
            testFlightCrashes: try reading([crash]),
            reviews: try reading([review])
        )
    }

    static func screen(_ status: AppStatus, _ report: TextReport) -> String {
        let log = ChangeLog()
        let empty = AppStatus(
            app: status.app,
            versions: Reading(.success([])),
            builds: Reading(.success([])),
            sales: status.sales,
            storeCrashes: status.storeCrashes,
            testFlightCrashes: Reading(.success([])),
            reviews: Reading(.success([]))
        )
        _ = log.record(StatusSnapshot(apps: [empty], days: 7, quota: nil, fetchedAt: .noon))
        let watched = log.record(
            StatusSnapshot(apps: [status], days: 7, quota: nil, fetchedAt: .noon)
        )
        return report.render(watched, refreshFailed: .rateLimited, lastAttempt: .noon)
    }

    /// Whatever App Store Connect, a customer or a tester put in a text, a report has nothing
    /// for a terminal to act on but its own line breaks and colors.
    @Test(.hegel(testCases: 300))
    func nothingToActOn() throws {
        try property(reaching: ["a part failed", "had control characters"]) { tc in
            let status = try tc.draw(Self.status, named: "status")
            if status.reviews.error != nil { try tc.event("a part failed") }
            if status.app.name.unicodeScalars.contains(where: Self.isControl) {
                try tc.event("had control characters")
            }
            let report = TextReport(now: .noon)
            func check(
                _ text: String,
                _ what: Comment,
                allowing kept: Set<Unicode.Scalar> = ["\n"],
                sourceLocation: SourceLocation = #_sourceLocation
            ) {
                let controls = text.unicodeScalars.filter {
                    Self.isControl($0) && !kept.contains($0)
                }
                #expect(controls.isEmpty, what, sourceLocation: sourceLocation)
            }
            check(Self.screen(status, report), "a watch")
            check(
                report.render(sales: [AppDetails(app: status.app, details: status.sales.result)]),
                "downloads"
            )
            check(
                report.render(reviews: [AppDetails(app: status.app, details: status.reviews.result)]
                ),
                "reviews, whose words keep their tabs",
                allowing: ["\n", "\t"]
            )
            check(
                report.render(crashes: [
                    AppCrashes(
                        app: status.app,
                        store: status.storeCrashes,
                        testFlight: status.testFlightCrashes
                    )
                ]),
                "crashes"
            )
        }
    }

    /// No text adds a line to the status, so none can pass for one of the tool's own lines.
    @Test(.hegel(testCases: 300))
    func noForgedLines() throws {
        try property { tc in
            let status = try tc.draw(Self.status, named: "status")
            let lines = TextReport(now: .noon).render(
                StatusSnapshot(apps: [status], days: 7, quota: nil, fetchedAt: .noon)
            )
            .split(omittingEmptySubsequences: false) { $0.isNewline }
            // The title, a blank line, the app's name and its six parts.
            #expect(lines.count == 9)
        }
    }

    /// JSON has nothing for a terminal to act on either, and still gives back the same text.
    @Test(.hegel(testCases: 500))
    func json() throws {
        try property(reaching: ["had control characters"]) { tc in
            let text = try #draw(Draw.peopleText, from: tc)
            if text.unicodeScalars.contains(where: Self.isControl) {
                try tc.event("had control characters")
            }
            let json = try JSONCoding.encode([text]).get()
            let controls = json.unicodeScalars.filter { Self.isControl($0) && $0 != "\n" }
            #expect(controls.isEmpty, "nothing to act on")
            #expect(JSONCoding.decode([String].self, from: Data(json.utf8)) == .success([text]))
        }
    }

    /// A time reads as the largest unit that fits, rounded down, and never as more than it is.
    @Test(.hegel(testCases: 500))
    func elapsed() throws {
        try property(reaching: ["s", "m", "h", "d"]) { tc in
            let seconds = try #draw(
                .oneOf(
                    .element(of: [0, 59, 60, 3_599, 3_600, 86_399, 86_400, -5]),
                    .int(in: -100...10_000_000)
                ),
                from: tc
            )
            let text = Elapsed.format(Double(seconds))
            let units = ["s": (1, 60), "m": (60, 60), "h": (3_600, 24), "d": (86_400, Int.max)]
            let (size, most) = try #require(units[String(text.suffix(1))])
            let number = try #require(Int(text.dropLast()))
            try tc.event(String(text.suffix(1)))
            #expect(number == max(0, seconds) / size)
            #expect(number < most, "a larger unit would fit")
            #expect(number > 0 || size == 1, "a smaller unit would fit")
        }
    }

    /// Columns line up: each cell of a left column starts at the same place, and each cell of
    /// a right column ends at the same place, and every cell is there in full.
    @Test(.hegel(testCases: 300))
    func columns() throws {
        try property { tc in
            let rows = try #draw(
                .array(
                    of: .array(of: .string(of: .characters("a1é"), count: 1...6), count: 3...3),
                    count: 1...5
                ),
                from: tc
            )
            let rights = try #draw(.array(of: .bool(), count: 3...3), from: tc)
            let lines = Columns.lines(rows, rights.map { $0 ? .right : .left })
            try #require(lines.count == rows.count)
            var edges: [Set<Int>] = [[], [], []]
            for (line, row) in zip(lines, rows) {
                #expect(line.split(separator: " ").map(String.init) == row)
                var offset = 0
                for (column, cell) in line.split(separator: " ", omittingEmptySubsequences: false)
                    .reduce(
                        into: [(Int, Substring)](),
                        { cells, part in
                            if !part.isEmpty { cells.append((offset, part)) }
                            offset += part.count + 1
                        }
                    )
                    .enumerated()
                {
                    edges[column].insert(rights[column] ? cell.0 + cell.1.count : cell.0)
                }
            }
            #expect(edges.allSatisfy { $0.count == 1 }, "one edge for each column")
        }
    }

    /// A snapshot needs the developer when a version was refused or waits for its release, and
    /// then the summary names each such version.
    @Test(.hegel(testCases: 300))
    func needsDeveloper() throws {
        try property(reaching: ["needs the developer", "does not"]) { tc in
            let states = try #draw(
                .array(
                    of: .element(of: [
                        "REJECTED", "METADATA_REJECTED", "INVALID_BINARY",
                        "PENDING_DEVELOPER_RELEASE",
                        "IN_REVIEW", "READY_FOR_DISTRIBUTION", "PREPARE_FOR_SUBMISSION",
                        "NEW_STATE",
                    ]),
                    count: 0...4
                ),
                from: tc
            )
            let versions = states.enumerated().map {
                AppVersion(
                    id: "\($0)",
                    platform: .iOS,
                    number: "9.\($0)",
                    state: VersionState(rawValue: $1)
                )
            }
            let status = AppStatus(
                app: .acorn,
                versions: Reading(.success(versions)),
                builds: Reading(.success([])),
                sales: Reading(.failure(.rateLimited)),
                storeCrashes: Reading(.failure(.rateLimited)),
                testFlightCrashes: Reading(.success([])),
                reviews: Reading(.success([]))
            )
            let snapshot = StatusSnapshot(apps: [status], days: 7, quota: nil, fetchedAt: .noon)
            let waiting = versions.filter {
                ["REJECTED", "METADATA_REJECTED", "INVALID_BINARY", "PENDING_DEVELOPER_RELEASE"]
                    .contains($0.state.rawValue)
            }
            try tc.event(waiting.isEmpty ? "does not" : "needs the developer")
            #expect(snapshot.needsDeveloper == !waiting.isEmpty)
            #expect(snapshot.versionsThatNeedDeveloper.map(\.version) == waiting)
            for version in versions {
                #expect(
                    snapshot.summary.contains("iOS \(version.number) ") == waiting.contains(version)
                )
            }
        }
    }
}
