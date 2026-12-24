import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("Versions, builds, reviews and TestFlight crashes")
struct FeedbackTests {
    @Test("versions carry their phased release, without the ones that were replaced")
    func versions() async throws {
        let transport = StubTransport { _, _ in
            .ok(
                """
                {"data":[
                  {"type":"appStoreVersions","id":"3","attributes":{"platform":"IOS","versionString":"2.5","appVersionState":"IN_REVIEW","createdDate":"2026-12-22T10:00:00-08:00"}},
                  {"type":"appStoreVersions","id":"2","attributes":{"platform":"IOS","versionString":"2.4","appVersionState":"READY_FOR_DISTRIBUTION","createdDate":"2026-12-01T10:00:00Z"},
                   "relationships":{"appStoreVersionPhasedRelease":{"data":{"type":"appStoreVersionPhasedReleases","id":"P"}}}},
                  {"type":"appStoreVersions","id":"1","attributes":{"platform":"IOS","versionString":"2.3","appVersionState":"REPLACED_WITH_NEW_VERSION"}},
                  {"type":"appStoreVersions","id":"4","attributes":{"platform":"WATCH_OS","versionString":"1.0","appVersionState":"SOME_NEW_STATE"}}],
                 "included":[{"type":"appStoreVersionPhasedReleases","id":"P","attributes":{"phasedReleaseState":"ACTIVE","currentDayNumber":3}}],
                 "links":{}}
                """
            )
        }
        let versions = try await AppStoreConnect.stubbed(transport).versions(of: .wool).get()
        #expect(versions.map(\.number) == ["2.4", "2.5", "1.0"])
        #expect(versions[0].phasedRelease == PhasedRelease(state: .active, day: 3))
        #expect(versions[1].phasedRelease == nil && versions[1].state == .inReview)
        #expect(versions[2].state.phrase == "some new state")
    }

    @Test("a build is named by its version and number")
    func builds() async throws {
        let transport = StubTransport { _, _ in
            .ok(
                """
                {"data":[{"type":"builds","id":"B","attributes":{"version":"118","uploadedDate":"2026-12-24T17:00:00Z","processingState":"VALID","expired":false},
                  "relationships":{"preReleaseVersion":{"data":{"type":"preReleaseVersions","id":"V"}}}}],
                 "included":[{"type":"preReleaseVersions","id":"V","attributes":{"version":"2.5","platform":"IOS"}}],"links":{}}
                """
            )
        }
        let build = try await #require(
            AppStoreConnect.stubbed(transport).builds(of: .wool).get().first
        )
        #expect(build.title == "2.5 (118)" && build.platform == .iOS)
        #expect(build.processing == .valid && build.uploadedAt == .hoursAgo(3))
    }

    static func reviews(_ dates: [String], next: String?) -> HTTPResponse {
        let data = dates.map {
            #"{"type":"customerReviews","id":"\#($0)","attributes":{"rating":4,"title":"T","body":"B","reviewerNickname":"n","territory":"USA","createdDate":"\#($0)"}}"#
        }
        let links = next.map { #"{"next":"\#($0)"}"# } ?? "{}"
        return .ok(#"{"data":[\#(data.joined(separator: ","))],"links":\#(links)}"#)
    }

    @Test("reviews are read back to the date asked for, and no page further")
    func reviewWindow() async throws {
        let next = "https://api.appstoreconnect.apple.com/v1/apps/111/customerReviews?cursor="
        let transport = StubTransport { request, _ in
            switch request.query("cursor") {
                case nil: Self.reviews(["2026-12-24T10:00:00Z"], next: next + "2")
                case "2":
                    Self.reviews(
                        ["2026-12-20T10:00:00Z", "2026-11-01T10:00:00Z"],
                        next: next + "3"
                    )
                default: .raw(500)
            }
        }
        let reviews = try await AppStoreConnect.stubbed(transport)
            .reviews(of: .wool, since: .hoursAgo(7 * 24)).get()
        #expect(reviews.map(\.id) == ["2026-12-24T10:00:00Z", "2026-12-20T10:00:00Z"])
        #expect(transport.requests.count == 2)
    }

    static let crashes = """
        {"data":[
          {"type":"c","id":"C1","attributes":{"createdDate":"2026-12-24T18:00:00Z","comment":"  It died ","deviceModel":"iPhone17,1","osVersion":"27.2","devicePlatform":"IOS","appUptimeInMilliseconds":93000},
           "relationships":{"build":{"data":{"type":"builds","id":"B"}}}},
          {"type":"c","id":"C2","attributes":{"createdDate":"2026-12-24T17:00:00Z","comment":" "},
           "relationships":{"build":{"data":{"type":"builds","id":"OLD"}}}}],
         "included":[{"type":"builds","id":"B","attributes":{"version":"118"}},{"type":"builds","id":"OLD","attributes":{"version":"90"}}],"links":{}}
        """

    @Test("a TestFlight crash names its build, by number alone when the version is not known")
    func testFlight() async throws {
        let transport = StubTransport { _, _ in .ok(Self.crashes) }
        let build = Build(
            id: "B",
            version: "2.5",
            number: "118",
            platform: .iOS,
            processing: .valid,
            uploadedAt: nil
        )
        let crashes = try await AppStoreConnect.stubbed(transport)
            .testFlightCrashes(of: .wool, since: .hoursAgo(24), builds: [build]).get()
        #expect(crashes.map(\.build) == ["2.5 (118)", "(90)"])
        #expect(crashes.map(\.comment) == ["It died", nil])
        #expect(crashes[0].uptime == 93)
    }

    @Test("the tester's email address is not asked for")
    func noEmail() async throws {
        let transport = StubTransport { _, _ in .ok(Self.crashes) }
        _ = await AppStoreConnect.stubbed(transport)
            .testFlightCrashes(of: .wool, since: .hoursAgo(24))
        let fields = transport.requests.first?.query("fields[betaFeedbackCrashSubmissions]")
        #expect(try #require(fields).lowercased().contains("email") == false)
    }

    @Test("a crash without a log fails and names the crash")
    func missingLog() async {
        let transport = StubTransport { request, _ in
            request.url.path().contains("C1")
                ? .ok(#"{"data":{"type":"l","id":"L","attributes":{"logText":"Thread 0"}}}"#)
                : .ok(#"{"data":{"type":"l","id":"L","attributes":{}}}"#)
        }
        let connect = AppStoreConnect.stubbed(transport)
        #expect(await connect.crashLog(of: "C1") == .success("Thread 0"))
        #expect(
            await connect.crashLog(of: "C2").match({ _ in "" }, \.localizedDescription).contains(
                "C2"
            )
        )
    }
}

@Suite("Days")
struct ReportDayTests {
    @Test("a day reads as analytics or sales reports write it")
    func formats() {
        #expect(ReportDay("2026-12-24") == ReportDay("12/24/2026"))
        #expect(ReportDay("2026-12-24")?.description == "2026-12-24")
        #expect(ReportDay("2026-12-24")?.short.contains("24") == true)
    }

    @Test(
        "text that is not a day, or a day that does not exist, is nil",
        arguments: ["", "2026-02-30", "2025-02-29", "13/01/2026", "2026-12-24T00:00", "24.12.2026"]
    )
    func invalid(text: String) {
        #expect(ReportDay(text) == nil)
    }

    @Test("just after midnight GMT, it is still the day before in California")
    func timeZones() {
        let date = Date(timeIntervalSince1970: 1_798_070_400 + 60)
        #expect(ReportDay(date, in: .gmt) == .day("2026-12-24"))
        #expect(ReportDay(date, in: ReportDay.salesTimeZone) == .day("2026-12-23"))
    }
}
