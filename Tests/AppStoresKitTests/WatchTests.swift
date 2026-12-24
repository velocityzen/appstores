import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("What a watch notices")
struct WatchTests {
    func events(_ changes: [Change]) -> [Change.Event] {
        changes.map(\.event)
    }

    @Test("the first snapshot is where a watch starts, so nothing in it is new")
    func baseline() {
        var known = KnownStatus()
        let first = StatusSnapshot.test(.test(crashes: .success([.test("C1")])))
        #expect(known.record(first).isEmpty)
        #expect(known.record(first).isEmpty)
    }

    @Test("a new crash, review, build and version state are each noticed once")
    func noticed() {
        var known = KnownStatus()
        let (old, new) = (AppVersion.test("2.5", .inReview), AppVersion.test("2.5", .rejected))
        _ = known.record(
            .test(.test(versions: .success([old]), builds: .success([.test("118", .processing)])))
        )
        let later = StatusSnapshot.test(
            .test(
                versions: .success([new]),
                builds: .success([.test("118", .valid)]),
                crashes: .success([.test("C1")]),
                reviews: .success([.test("R1", 2)])
            )
        )
        #expect(
            events(known.record(later)) == [
                .version(new, from: .inReview), .build(.test("118", .valid)),
                .crash(.test("C1")), .review(.test("R1", 2)),
            ]
        )
        #expect(known.record(later).isEmpty)
    }

    @Test("what happened while a part could not be read shows once it can be")
    func failedReading() {
        var known = KnownStatus()
        _ = known.record(.test(.test(crashes: .success([.test("C1")]))))
        #expect(known.record(.test(.test(crashes: .failure(.rateLimited)))).isEmpty)
        let after = known.record(.test(.test(crashes: .success([.test("C2"), .test("C1")]))))
        #expect(events(after) == [.crash(.test("C2"))])
    }

    @Test("a part first read late starts there, without old items as news")
    func lateBaseline() {
        var known = KnownStatus()
        _ = known.record(.test(.test(crashes: .failure(.rateLimited))))
        #expect(known.record(.test(.test(crashes: .success([.test("C1")])))).isEmpty)
    }

    @Test("the log keeps the newest changes, and clearing it forgets no known item")
    func log() {
        let log = ChangeLog()
        _ = log.record(.test(.test()))
        let crashes = (1...30).map { TestFlightCrash.test("C\($0)") }
        let full = log.record(.test(.test(crashes: .success(crashes))))
        #expect(full.changes.count == ChangeLog.capacity && full.newCount == ChangeLog.capacity)
        log.clear()
        let next = log.record(.test(.test(crashes: .success([.test("C31")] + crashes))))
        #expect(events(next.changes) == [.crash(.test("C31"))] && next.newCount == 1)
    }

    @Test(
        "a watch goes on after a failed refresh, and then says what is new",
        .timeLimit(.minutes(1))
    )
    func sequence() async throws {
        // Each refresh lists the apps once: that request tells which refresh it is.
        let transport = StubTransport { request, attempt in
            guard request.url.path() == "/v1/apps" else { return Self.feedback(request, attempt) }
            return attempt == 1 ? .error(403, "not now") : ConnectClientTests.apps("111")
        }
        let monitor = StoreMonitor(connect: .stubbed(transport))
        var seen: [Result<WatchedStatus, StoreError>] = []
        for await result in monitor.watch(StatusQuery(days: 1), every: .milliseconds(1)) {
            seen.append(result)
            if seen.count == 3 { break }
        }
        #expect(seen[0].map(\.changes.count) == .success(0))
        #expect(seen[1].map(\.changes.count) == .failure(.forbidden("not now")))
        #expect(try events(seen[2].get().changes).count == 1)
    }

    /// A crash that shows from the second time crashes are read.
    static func feedback(_ request: HTTPRequest, _ attempt: Int) -> HTTPResponse {
        guard request.url.path().hasSuffix("betaFeedbackCrashSubmissions"), attempt > 0 else {
            return .empty
        }
        return .ok(
            #"{"data":[{"type":"c","id":"C9","attributes":{"createdDate":"2026-12-24T19:00:00Z"}}],"links":{}}"#
        )
    }

    @Test("a part that cannot be read leaves the others in the snapshot")
    func partialFailure() async throws {
        let transport = StubTransport { request, _ in
            let path = request.url.path()
            if path == "/v1/apps" { return ConnectClientTests.apps("111") }
            return path.hasSuffix("customerReviews") ? .error(403, "no role") : .empty
        }
        let snapshot = try await StoreMonitor(connect: .stubbed(transport, vendor: nil))
            .snapshot(StatusQuery()).get()
        let status = try #require(snapshot.apps.first)
        #expect(status.reviews.error == .forbidden("no role"))
        #expect(status.testFlightCrashes.value == [])
        #expect(status.sales.error != nil)
        let json = try snapshot.json().get()
        #expect(json.contains("unavailable") && json.contains("no role"))
    }
}
