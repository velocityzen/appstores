import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("App Store crashes")
struct AnalyticsTests {
    static let storage = "https://reports.example-storage.com"

    /// Apple's answers for an app whose reports are on: `instances` by ID, each made on a day
    /// and holding one segment.
    static func transport(
        _ instances: [(id: String, processedOn: String, report: String)]
    ) -> StubTransport {
        StubTransport { request, _ in
            let path = request.url.path()
            if request.url.host() == "reports.example-storage.com" {
                let id = request.url.lastPathComponent
                return instances.first { $0.id == id }.map { .ok($0.report) } ?? .raw(404)
            }
            if path.hasSuffix("/analyticsReportRequests") {
                return .ok(#"{"data":[{"type":"r","id":"REQ","attributes":{}}],"links":{}}"#)
            }
            if path.hasSuffix("/REQ/reports") {
                return .ok(
                    #"{"data":[{"type":"r","id":"REP","attributes":{"name":"App Crashes"}}],"links":{}}"#
                )
            }
            if path.hasSuffix("/REP/instances") {
                let data = instances.map {
                    #"{"type":"i","id":"\#($0.id)","attributes":{"processingDate":"\#($0.processedOn)"}}"#
                }
                return .ok(#"{"data":[\#(data.joined(separator: ","))],"links":{}}"#)
            }
            if path.hasSuffix("/segments") {
                let id = request.url.pathComponents.dropLast().last ?? ""
                return .ok(
                    #"{"data":[{"type":"s","id":"S","attributes":{"url":"\#(storage)/\#(id)"}}],"links":{}}"#
                )
            }
            return .raw(404)
        }
    }

    @Test(
        "reports are on, stopped or off as Apple's list of requests says",
        arguments: [
            (#"[]"#, AnalyticsAccess.off),
            (#"[{"type":"r","id":"1","attributes":{"stoppedDueToInactivity":true}}]"#, .stopped),
            (
                #"[{"type":"r","id":"1","attributes":{"stoppedDueToInactivity":true}},{"type":"r","id":"2","attributes":{"stoppedDueToInactivity":false}}]"#,
                .on(requestID: "2")
            ),
        ]
    )
    func access(data: String, expected: AnalyticsAccess) async {
        let transport = StubTransport { _, _ in .ok(#"{"data":\#(data),"links":{}}"#) }
        #expect(await AppStoreConnect.stubbed(transport).analytics(of: .wool) == .success(expected))
    }

    @Test("crashes that are off say which command turns them on")
    func offSaysHow() async {
        let transport = StubTransport { _, _ in .empty }
        let result = await AppStoreConnect.stubbed(transport).storeCrashes(of: .wool, last: 7)
        let message = result.match({ _ in "" }, \.localizedDescription)
        #expect(message.contains("appstores analytics enable com.example.wool"))
        #expect(transport.requests.count == 1)
    }

    @Test("a day reported again replaces the day, and is not added to it")
    func replaced() async throws {
        let transport = Self.transport([
            ("A", "2026-12-22", CrashFixture.report(("2026-12-21", "2.4", 10))),
            (
                "B", "2026-12-23",
                CrashFixture.report(("2026-12-21", "2.4", 12), ("2026-12-22", "2.5", 3))
            ),
        ])
        let crashes = try await AppStoreConnect.stubbed(transport)
            .storeCrashes(of: .wool, last: 3).get()
        #expect(crashes.reportedThrough == .day("2026-12-22"))
        #expect(crashes.perDay == [0, 12, 3])
        #expect(crashes.total == 15)
        #expect(crashes.ranked(by: \.version).map(\.name) == ["2.4", "2.5"])
    }

    @Test("the report comes from storage without the API token, which is for Apple only")
    func noTokenToStorage() async throws {
        let transport = Self.transport([
            ("A", "2026-12-23", CrashFixture.report(("2026-12-22", "2.5", 3)))
        ])
        _ = try await AppStoreConnect.stubbed(transport).storeCrashes(of: .wool, last: 1).get()
        let (storage, api) = (
            transport.requests.filter { $0.url.host() == "reports.example-storage.com" },
            transport.requests.filter { $0.url.host() != "reports.example-storage.com" }
        )
        #expect(storage.count == 1)
        #expect(storage.allSatisfy { $0.headers["Authorization"] == nil })
        #expect(api.allSatisfy { $0.headers["Authorization"] != nil })
    }

    @Test("days outside the asked ones are left out, and older instances are not read")
    func window() async throws {
        let transport = Self.transport([
            ("OLD", "2026-12-10", CrashFixture.report(("2026-12-09", "2.3", 99))),
            (
                "NEW", "2026-12-23",
                CrashFixture.report(("2026-12-19", "2.4", 50), ("2026-12-22", "2.5", 3))
            ),
        ])
        let crashes = try await AppStoreConnect.stubbed(transport)
            .storeCrashes(of: .wool, last: 2).get()
        #expect(crashes.days == [.day("2026-12-21"), .day("2026-12-22")])
        #expect(crashes.total == 3)
        #expect(!transport.paths.contains { $0.contains("OLD") })
    }

    @Test("a report that was read is kept, so its links are not asked for again")
    func cached() async throws {
        try await withTemporaryFolder { folder in
            let cache = ReportCache(directory: folder)
            let instances = [
                ("A", "2026-12-23", CrashFixture.report(("2026-12-22", "2.5", 3)))
            ]
            let (first, second) = (Self.transport(instances), Self.transport(instances))
            let before = try await AppStoreConnect.stubbed(first, cache: cache)
                .storeCrashes(of: .wool, last: 1).get()
            let after = try await AppStoreConnect.stubbed(second, cache: cache)
                .storeCrashes(of: .wool, last: 1).get()
            #expect(before == after && after.total == 3)
            #expect(!second.paths.contains { $0.contains("segments") })
        }
    }

    @Test("no instance yet means there are no reports, not that nothing crashed")
    func noReportsYet() async throws {
        let crashes = try await AppStoreConnect.stubbed(Self.transport([]))
            .storeCrashes(of: .wool, last: 7).get()
        #expect(crashes.reportedThrough == nil && crashes.days.count == 7)
        #expect(TextReport().crashesLine(crashes).contains("no App Store crash reports yet"))
    }

    @Test("turning reports on asks for ongoing ones of that app")
    func enable() async throws {
        let transport = StubTransport { _, _ in .raw(201, "{}") }
        #expect(await AppStoreConnect.stubbed(transport).requestAnalytics(for: .wool).isSuccess)
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST" && request.url.path() == "/v1/analyticsReportRequests")
        let body = String(decoding: request.body ?? Data(), as: UTF8.self)
        #expect(body.contains(#""ONGOING""#) && body.contains(#""111""#))
    }

    @Test("a name with a line separator or a comma in it does not break the report")
    func namesWithSeparators() throws {
        let row = "2026-12-22\tA\u{2028}B, Inc.\t111\t2.5\tiPhone\tiOS 27.2\t3\t5"
        let tabs = CrashFixture.header + "\r\n" + row + "\r\n"
        #expect(try CrashReport.counts(in: Data(tabs.utf8)).get().map(\.crashes) == [3])
        let commas = tabs.replacing("A\u{2028}B, Inc.", with: "\"A\u{2028}B, Inc.\"")
            .replacing("\t", with: ",")
        #expect(try CrashReport.counts(in: Data(commas.utf8)).get().map(\.crashes) == [3])
    }

    @Test("a comma-separated report is read too, and a row that is not a report's fails")
    func formats() throws {
        let commas = CrashFixture.report(("2026-12-22", "2.5", 3)).replacing("\t", with: ",")
        #expect(try CrashReport.counts(in: Data(commas.utf8)).get().map(\.crashes) == [3])
        #expect(CrashReport.counts(in: Data(CrashFixture.header.utf8)) == .success([]))
        let bad = CrashFixture.report(("yesterday", "2.5", 3))
        #expect(
            CrashReport.counts(in: Data(bad.utf8))
                == .failure(.report("Date is \"yesterday\", not a day"))
        )
    }
}
