import FP
import Foundation
import HegelTesting
import Synchronization
import Testing

@testable import AppStoresKit

/// Reading from a server that holds a drawn state, against a model of what that state means.
@Suite("App Store Connect properties", .hegel)
struct ConnectProperties {
    static let api = "https://api.appstoreconnect.apple.com"

    // MARK: - Lists

    /// Reviews and TestFlight crashes since a date are every one of then or later, newest first,
    /// whatever the size of the pages, and no page after the first with an older one is asked
    /// for.
    @Test(.hegel(testCases: 400))
    func since() async throws {
        let key = try #require(APIKey.fixed)
        try await property(
            reaching: [
                "several pages", "stopped early", "written at that second", "reviews", "crashes",
            ]
        ) { tc in
            let isCrashes = try #draw(.bool(), from: tc)
            try tc.event(isCrashes ? "crashes" : "reviews")
            let list = isCrashes ? "betaFeedbackCrashSubmissions" : "customerReviews"
            let drawn = try #draw(.array(of: .int(in: 0...30), count: 0...12), from: tc)
            let hours = drawn.sorted(by: <)
            let size = try #draw(.int(in: 1...5), from: tc)
            let limit = try #draw(.int(in: 0...30), from: tc)
            let dates = hours.map { Date.noon.addingTimeInterval(-3_600 * Double($0)) }
            let server = StubServer { url in
                let start = url.query("cursor").flatMap(Int.init) ?? 0
                let page = dates.indices.dropFirst(start).prefix(size)
                let next = start + size
                return .json([
                    "data": page.map { index in
                        [
                            "type": list, "id": "\(index)",
                            "attributes": [
                                "rating": 5, "createdDate": dates[index].formatted(.iso8601),
                            ] as [String: Any],
                        ] as [String: Any]
                    },
                    "links": next < dates.count
                        ? ["next": "\(Self.api)/v1/apps/111/\(list)?cursor=\(next)"] : [:],
                ])
            }
            let since = Date.noon.addingTimeInterval(-3_600 * Double(limit))
            let connect = server.connect(key: key)
            let found =
                isCrashes
                ? try await connect.testFlightCrashes(of: .acorn, since: since).get().map(\.id)
                : try await connect.reviews(of: .acorn, since: since).get().map(\.id)

            let expected = hours.indices.filter { hours[$0] <= limit }.map(String.init)
            #expect(found == expected)
            let pages = stride(from: 0, to: max(hours.count, 1), by: size).map {
                hours.dropFirst($0).prefix(size)
            }
            let needed =
                pages.firstIndex { $0.contains { $0 > limit } }.map { $0 + 1 } ?? pages.count
            #expect(server.asked.count == needed, "no more pages than needed")
            if server.asked.count > 1 { try tc.event("several pages") }
            if needed < pages.count { try tc.event("stopped early") }
            if hours.contains(limit) { try tc.event("written at that second") }
        }
    }

    /// Every version is there with its own phased release, on whichever page they come.
    @Test(.hegel(testCases: 200))
    func versionPages() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["several pages", "a phased release"]) { tc in
            let days = try #draw(.array(of: .optional(.int(in: 1...7)), count: 0...8), from: tc)
            let size = try #draw(.int(in: 1...4), from: tc)
            if days.count > size { try tc.event("several pages") }
            if days.contains(where: { $0 != nil }) { try tc.event("a phased release") }
            let server = StubServer { url in
                let start = url.query("cursor").flatMap(Int.init) ?? 0
                let page = days.indices.dropFirst(start).prefix(size)
                let next = start + size
                return .json([
                    "data": page.map { index in
                        let release: [String: Any] = [
                            "type": "appStoreVersionPhasedReleases", "id": "r\(index)",
                        ]
                        return [
                            "type": "appStoreVersions", "id": "\(index)",
                            "attributes": [
                                "platform": "IOS", "versionString": "1.\(index)",
                                "appVersionState": "IN_REVIEW",
                                "createdDate": "2026-12-0\(index + 1)T10:00:00-08:00",
                            ],
                            "relationships": days[index] == nil
                                ? [:] : ["appStoreVersionPhasedRelease": ["data": release]],
                        ] as [String: Any]
                    },
                    "included": page.compactMap { index in
                        days[index].map { day in
                            [
                                "type": "appStoreVersionPhasedReleases", "id": "r\(index)",
                                "attributes": [
                                    "phasedReleaseState": "ACTIVE", "currentDayNumber": day,
                                ]
                                    as [String: Any],
                            ] as [String: Any]
                        }
                    },
                    "links": next < days.count
                        ? ["next": "\(Self.api)/v1/apps/111/appStoreVersions?cursor=\(next)"] : [:],
                ])
            }
            let versions = try await server.connect(key: key).versions(of: .acorn).get()
            #expect(versions.map(\.number) == days.indices.map { "1.\($0)" })
            #expect(versions.map(\.phasedRelease?.day) == days)
        }
    }

    // MARK: - Sales

    enum Day: Sendable {
        case units(Int)
        case noSales
        case notReady
    }

    static let sold: Gen<Day> = Gen<Int>.int(in: 1...500).map { Day.units($0) }

    /// The days with a report or with Apple's word that nothing was sold, each with its sales;
    /// a day whose report is not out yet is left out. Once read, a second time gives the same
    /// from the cache.
    @Test(.hegel(testCases: 100))
    func salesDays() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["a report not out yet", "a day without sales"]) { tc in
            let count = try #draw(.int(in: 1...4), from: tc)
            // Apple can take up to three days: the days before that all have an answer.
            let late = try #draw(.int(in: 0...AppStoreConnect.salesDelay), from: tc)
            let days = try (0..<(2 * count + 10)).map { age -> Day in
                age < late
                    ? .notReady : try tc.draw(.oneOf(Self.sold, .just(.noSales)), named: "day")
            }
            let yesterday = try #require(ReportDay("2026-12-23"))
            let server = StubServer { url in
                guard let day = url.query("filter[reportDate]").flatMap({ ReportDay($0) }) else {
                    return HTTPResponse(status: 400)
                }
                return switch days[yesterday.number - day.number] {
                    case .units(let units):
                        HTTPResponse(status: 200, body: Data(Self.report(units).utf8))
                    case .noSales: .error(404, "There were no sales for the date specified.")
                    case .notReady: .error(404, "Report is not available yet.")
                }
            }
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let connect = server.connect(key: key, cache: ReportCache(directory: folder))
            let read = try await connect.sales(last: count).get()

            var expected: [(day: ReportDay, units: [Decimal])] = []
            for (age, day) in days.enumerated().reversed() {
                switch day {
                    case .units(let units):
                        expected.append((yesterday.adding(days: -age), [Decimal(units)]))
                    case .noSales:
                        expected.append((yesterday.adding(days: -age), []))
                        try tc.event("a day without sales")
                    case .notReady: try tc.event("a report not out yet")
                }
            }
            // As many days as asked for and as many before them, however late Apple is.
            let last = expected.suffix(2 * count)
            #expect(read.map(\.day) == last.map(\.day))
            #expect(read.map { $0.sales.map(\.units) } == last.map(\.units))
            #expect(try await connect.sales(last: count).get() == read, "the same from the cache")
        }
    }

    static func report(_ units: Int) -> String {
        let row = SalesRow(
            type: "1F",
            units: Decimal(units),
            proceeds: 0,
            currency: "USD",
            country: "US",
            appleID: "111",
            parent: ""
        )
        return row.cells.map(\.name).joined(separator: "\t") + "\n"
            + row.cells.map(\.value).joined(separator: "\t") + "\n"
    }

    /// A day counts as without sales for good only on Apple's word: a report that comes later
    /// than Apple's usual three days is still read once it is there.
    @Test(.hegel(testCases: 100))
    func lateReport() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["no sales", "late"]) { tc in
            let count = try #draw(.int(in: 1...4), from: tc)
            let isLate = try #draw(.bool(), from: tc)
            try tc.event(isLate ? "late" : "no sales")
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let cache = ReportCache(directory: folder)
            let first = StubServer { _ in
                .error(
                    404,
                    isLate
                        ? "Report is not available yet."
                        : "There were no sales for the date specified."
                )
            }
            _ = await first.connect(key: key, cache: cache).sales(last: count)
            let second = StubServer { _ in
                HTTPResponse(status: 200, body: Data(Self.report(3).utf8))
            }
            let sales = try await second.connect(key: key, cache: cache).sales(last: count).get()
            // The newest three days are always asked for again.
            let settled = isLate ? [Decimal(3)] : []
            let expected = (0..<(2 * count)).reversed()
                .map { $0 < AppStoreConnect.salesDelay ? [Decimal(3)] : settled }
            #expect(sales.map { $0.sales.map(\.units) } == expected)
        }
    }

    /// An answer that is no sales report fails. It does not count as a day without sales, now
    /// or from the cache later.
    @Test(.hegel(testCases: 100))
    func notAReport() async throws {
        let key = try #require(APIKey.fixed)
        try await property { tc in
            let body = try #draw(
                .oneOf(
                    .element(of: [
                        "", "<html>Service unavailable</html>", #"{"data":[]}"#, "Units", "\n",
                    ]),
                    .string(of: .characters("aU,\t \""), count: 0...8)
                ),
                from: tc
            )
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let cache = ReportCache(directory: folder)
            let bad = StubServer { _ in HTTPResponse(status: 200, body: Data(body.utf8)) }
            #expect(await bad.connect(key: key, cache: cache).sales(last: 1).isFailure)
            let good = StubServer { _ in HTTPResponse(status: 200, body: Data(Self.report(3).utf8))
            }
            let sales = try await good.connect(key: key, cache: cache).sales(last: 1).get()
            #expect(sales.map { $0.sales.map(\.units) } == [[3], [3]])
        }
    }

    // MARK: - Crashes

    /// The crashes of the last days are the same as from reading every report there is, though
    /// old reports are not asked for.
    @Test(.hegel(testCases: 200))
    func storeCrashes() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["an old report not read", "a day reported again"]) { tc in
            let drawn = try #draw(.set(of: .int(in: 0...12), count: 0...5), from: tc)
            let made = drawn.sorted(by: <)
            let count = try #draw(.int(in: 1...8), from: tc)
            let reports = try made.map { number in
                // A report has rows for days before the one it was made on.
                try tc.draw(
                    .array(
                        of: Gen { tc in
                            CrashCount(
                                day: ReportDay(
                                    number: 20_000 + number - (try tc.draw(.int(in: 1...5)))
                                ),
                                version: "2.5",
                                device: "iPhone",
                                osVersion: "iOS 27.2",
                                crashes: try tc.draw(.int(in: 1...100)),
                                devices: 5
                            )
                        },
                        count: 0...4
                    ),
                    named: "rows"
                )
            }
            let server = StubServer { url in Self.analytics(url, made: made, reports: reports) }
            let crashes = try await server.connect(key: key).storeCrashes(of: .acorn, last: count)
                .get()

            let all = zip(made, reports).map {
                CrashReport.Instance(processedOn: ReportDay(number: 20_000 + $0), counts: $1)
            }
            let shown = Set(crashes.days)
            #expect(crashes.days.count == count)
            #expect(crashes.reportedThrough == made.last.map { ReportDay(number: 20_000 + $0 - 1) })
            if let through = crashes.reportedThrough { #expect(crashes.days.last == through) }
            #expect(crashes.counts == CrashReport.merged(all).filter { shown.contains($0.day) })
            #expect(crashes.perDay.reduce(0, +) == crashes.total, "every crash is on a day shown")
            if server.asked.count(where: { $0.path().hasSuffix("segments") }) < made.count {
                try tc.event("an old report not read")
            }
            let days = all.flatMap { Set($0.counts.map(\.day)) }
            if Set(days).count < days.count { try tc.event("a day reported again") }
        }
    }

    static func analytics(_ url: URL, made: [Int], reports: [[CrashCount]]) -> HTTPResponse {
        func list(_ items: [(id: String, attributes: [String: Any])]) -> HTTPResponse {
            .json([
                "data": items.map { ["type": "x", "id": $0.id, "attributes": $0.attributes] },
                "links": [:],
            ])
        }
        let parts = url.path().split(separator: "/").map(String.init)
        switch parts.last {
            case "analyticsReportRequests": return list([("REQ", [:])])
            case "reports": return list([("REP", ["name": "App Crashes"])])
            case "instances":
                return list(
                    made.map {
                        ("\($0)", ["processingDate": ReportDay(number: 20_000 + $0).description])
                    }
                )
            case "segments":
                return list([("S", ["url": "https://storage.example.com/\(parts[2])"])])
            default:
                guard let index = parts.last.flatMap(Int.init).flatMap(made.firstIndex) else {
                    return HTTPResponse(status: 404)
                }
                let head = "Date\tApp Version\tDevice\tPlatform Version\tCrashes\tUnique Devices"
                let rows = reports[index].map {
                    "\($0.day)\t\($0.version)\t\($0.device)\t\($0.osVersion)\t\($0.crashes)\t\($0.devices)"
                }
                return HTTPResponse(
                    status: 200,
                    body: Data(([head] + rows).joined(separator: "\n").utf8)
                )
        }
    }

    // MARK: - Errors

    /// An error answer is worth another try only for a server fault or for too many requests at
    /// once, never for a refusal or a spent quota, whatever the body holds.
    @Test(.hegel(testCases: 500))
    func transient() throws {
        try property(reaching: ["a spent quota", "throttled", "a server fault"]) { tc in
            let status = try #draw(
                .oneOf(.element(of: [400, 401, 403, 404, 429, 500, 503]), .int(in: 300...599)),
                from: tc
            )
            let remaining = try #draw(.optional(.element(of: [0, 1, 3_500])), from: tc)
            let body = try #draw(
                .oneOf(
                    .element(of: [
                        "", "{}", #"{"errors":[]}"#, "<html>",
                        #"{"errors":[{"code":"RATE_LIMIT_EXCEEDED"}]}"#,
                        #"{"errors":[{"title":"T","detail":"D"}]}"#,
                    ]),
                    .string(count: 0...10)
                ),
                from: tc
            )
            let headers = remaining.map {
                ["X-Rate-Limit": "user-hour-lim:3500;user-hour-rem:\($0);"]
            }
            let error = StoreError(
                response: HTTPResponse(
                    status: status,
                    headers: headers ?? [:],
                    body: Data(body.utf8)
                )
            )
            let isSpent = status == 429 && (remaining == 0 || body.contains("RATE_LIMIT_EXCEEDED"))
            if isSpent { try tc.event("a spent quota") }
            if status == 429, !isSpent { try tc.event("throttled") }
            if status >= 500 { try tc.event("a server fault") }
            #expect(error.isTransient == (status >= 500 || (status == 429 && !isSpent)))
            #expect((error == .rateLimited) == isSpent)
            #expect(error.retryAfter == nil, "nobody asked for a wait")
        }
    }

    /// An instance whose files are not there yet is read again later, not kept as one without
    /// crashes.
    @Test(.hegel(testCases: 100))
    func unfinishedInstance() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["not there yet"]) { tc in
            let rows = try #draw(.array(of: CrashReportProperties.rows, count: 1...3), from: tc)
            let early = try #draw(.int(in: 0...2), from: tc)
            if early > 0 { try tc.event("not there yet") }
            let head = "Date\tApp Version\tDevice\tPlatform Version\tCrashes\tUnique Devices"
            let lines = rows.map {
                "\($0.day)\t\($0.version)\t\($0.device)\t\($0.osVersion)\t\($0.crashes)\t\($0.devices)"
            }
            let text = ([head] + lines).joined(separator: "\n")
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let cache = ReportCache(directory: folder)
            for attempt in 0...(early + 1) {
                let server = StubServer { url in
                    guard url.path().hasSuffix("/segments") else {
                        return HTTPResponse(status: 200, body: Data(text.utf8))
                    }
                    let segment: [String: Any] = [
                        "type": "s", "id": "1",
                        "attributes": ["url": "https://storage.example.com/1"],
                    ]
                    return .json(["data": attempt < early ? [] : [segment], "links": [:]])
                }
                let counts = try await server.connect(key: key, cache: cache).counts(
                    inInstance: "i"
                ).get()
                #expect(counts == (attempt < early ? [] : rows))
                if attempt > early { #expect(server.asked.isEmpty, "from the cache") }
            }
        }
    }

    /// The wait a server asks for is kept with every error worth retrying.
    @Test(.hegel(testCases: 300))
    func requestedWait() throws {
        try property(reaching: ["retried", "not retried"]) { tc in
            let status = try #draw(.element(of: [403, 404, 429, 500, 502, 503]), from: tc)
            let seconds = try #draw(
                .oneOf(.element(of: [0, 1, 90, 91]), .int(in: 0...100_000)),
                from: tc
            )
            let error = StoreError(
                response: HTTPResponse(status: status, headers: ["Retry-After": "\(seconds)"])
            )
            try tc.event(error.isTransient ? "retried" : "not retried")
            #expect(error.retryAfter == (error.isTransient ? .seconds(seconds) : nil))
        }
    }

    /// The quota is read whatever the order, spacing and case of the header's fields and
    /// whatever else is in it, and without both numbers there is none.
    @Test(.hegel(testCases: 300))
    func quota() throws {
        try property(reaching: ["both", "one is missing"]) { tc in
            let limit = try #draw(.optional(.int(in: 0...10_000)), from: tc)
            let remaining = try #draw(.optional(.int(in: 0...10_000)), from: tc)
            let space = try #draw(.element(of: ["", " "]), from: tc)
            let order = try #draw(Draw.order(3), from: tc)
            let fields = [
                limit.map { "user-hour-lim:\(space)\($0)" },
                remaining.map { "User-Hour-Rem:\($0)" },
                "user-day-rem:7",
            ]
            let header = order.compactMap { fields[$0] }.joined(separator: ";\(space)")
            if let limit, let remaining {
                try tc.event("both")
                #expect(Quota(header: header) == Quota(limit: limit, remaining: remaining))
            } else {
                try tc.event("one is missing")
                #expect(Quota(header: header) == nil)
            }
        }
    }
}

@Suite("Token properties", .hegel)
struct TokenProperties {
    static let jumps: Gen<[Double]> = .array(
        of: .oneOf(
            .element(of: [0, 1, 839, 840, 841, 899, 900, 901, -1, -3_600]),
            .double(in: -7_200...7_200)
        ),
        count: 1...8
    )

    static func claims(_ token: String) throws -> TokenSource.Claims {
        let parts = token.split(separator: ".").map(String.init)
        try #require(parts.count == 3)
        let base64 = parts[1].replacing("-", with: "+").replacing("_", with: "/")
        let data = try #require(
            Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
        )
        return try JSONDecoder().decode(TokenSource.Claims.self, from: data)
    }

    /// At any time, also after the clock was set back, a token is one Apple takes: already
    /// issued, not about to expire, and not good for longer than 20 minutes from now.
    @Test(.hegel(testCases: 300))
    func alwaysGood() throws {
        let team = try #require(APIKey.fixed)
        let individual = APIKey(id: "KEY", issuerID: nil, privateKey: team.privateKey)
        try property(reaching: ["the clock was set back"]) { tc in
            let isTeam = try #draw(.bool(), from: tc)
            let key = isTeam ? team : individual
            let jumps = try #draw(Self.jumps, from: tc)
            let clock = TestClock()
            let source = TokenSource(key: key, now: { clock.now })
            for jump in jumps {
                clock.now += jump
                if jump < 0 { try tc.event("the clock was set back") }
                let claims = try Self.claims(source.token().get())
                let now = clock.now.timeIntervalSince1970
                #expect(claims.iss == (isTeam ? "ISSUER" : nil), "a team key names its issuer")
                #expect(claims.sub == (isTeam ? nil : "user"), "an individual key its user")
                #expect(Double(claims.iat) <= now, "already issued")
                #expect(Double(claims.exp) > now + TokenSource.margin - 1, "not about to expire")
                #expect(Double(claims.exp) <= now + 20 * 60, "Apple takes 20 minutes at most")
            }
        }
    }
}

/// The time a property sets.
final class TestClock: Sendable {
    private let date = Mutex(Date.noon)

    var now: Date {
        get { date.withLock { $0 } }
        set { date.withLock { $0 = newValue } }
    }
}
