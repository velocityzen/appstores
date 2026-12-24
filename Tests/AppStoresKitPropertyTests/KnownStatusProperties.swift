import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

/// A watch of one app's TestFlight crashes and version, against the model of what it must say.
struct WatchedApp: Sendable {
    var known = KnownStatus()

    // This test case's policy.
    /// How often the crashes, or the versions, cannot be read.
    let failureRate: Double
    /// How many of the newest crashes the service lists: older ones drop out of it.
    let window: Int
    /// How often a listing misses a crash, as when new ones move it to another page meanwhile.
    let gapRate: Double

    // The service.
    var crashes: [String] = []
    var state = VersionState.inReview

    // The model.
    /// Every crash the watch read so far; nil before it could read any.
    var reported: Set<String>?
    var lastListed: [String]?
    var lastState: VersionState?

    mutating func refresh(_ tc: TestCase) throws {
        let crashesFail = try tc.draw(.bool(probability: failureRate), named: "crashesFail")
        let versionsFail = try tc.draw(.bool(probability: failureRate), named: "versionsFail")
        let listed = try crashes.reversed().prefix(window).filter { _ in
            guard gapRate > 0 else { return true }
            return try !tc.draw(.bool(probability: gapRate), named: "missingFromListing")
        }
        let version = AppVersion(id: "v", platform: .iOS, number: "2.5", state: state)
        let status = AppStatus(
            app: StoreApp(id: "1", name: "Wool", bundleID: "b", sku: "s"),
            versions: Reading(versionsFail ? .failure(.rateLimited) : .success([version])),
            builds: Reading(.success([])),
            sales: Reading(.failure(.rateLimited)),
            storeCrashes: Reading(.failure(.rateLimited)),
            testFlightCrashes: Reading(
                crashesFail ? .failure(.rateLimited) : .success(listed.map(Self.crash))
            ),
            reviews: Reading(.success([]))
        )
        let changes = known.record(
            StatusSnapshot(
                apps: [status],
                days: 7,
                quota: nil,
                fetchedAt: Date(timeIntervalSince1970: 0)
            )
        )

        let news = changes.compactMap { change -> String? in
            if case .crash(let crash) = change.event { crash.id } else { nil }
        }
        let expected = crashesFail ? [] : listed.filter { reported?.contains($0) == false }
        #expect(news == expected, "each new crash once, and none from before the watch")
        if !crashesFail {
            if reported == nil, !listed.isEmpty { try tc.event("crashes from before the watch") }
            if !expected.isEmpty { try tc.event("a new crash") }
            if let lastListed,
                listed.contains(where: {
                    reported?.contains($0) == true && !lastListed.contains($0)
                })
            {
                try tc.event("a known crash was missing and came back")
            }
            lastListed = listed
            reported = (reported ?? []).union(listed)
        }

        let moves = changes.compactMap { change -> [VersionState?]? in
            if case .version(let version, let from) = change.event {
                [from, version.state]
            } else {
                nil
            }
        }
        let moved = !versionsFail && lastState != nil && lastState != state
        #expect(
            moves == (moved ? [[lastState, state]] : []),
            "a version's move, from where it was"
        )
        if moved { try tc.event("a version moved") }
        if versionsFail, let lastState, lastState != state {
            try tc.event("a version moved while it could not be read")
        }
        if !versionsFail { lastState = state }
    }

    static func crash(_ id: String) -> TestFlightCrash {
        TestFlightCrash(
            id: id,
            createdAt: Date(timeIntervalSince1970: 0),
            comment: nil,
            deviceModel: nil,
            osVersion: nil,
            platform: nil,
            uptime: nil,
            build: nil
        )
    }
}

let watchMachine = StateMachine<WatchedApp>(steps: 30)
    .rule("refresh", weight: 3) { watch, tc in
        try watch.refresh(tc)
    }
    .rule("crash") { watch, _ in
        watch.crashes.append("C\(watch.crashes.count)")
    }
    .rule("version moves") { watch, tc in
        watch.state = try tc.draw(
            .element(of: [.inReview, .rejected, .pendingRelease, .live]),
            named: "state"
        )
    }

@Suite("Watch properties", .hegel)
struct KnownStatusProperties {
    /// A watch says each new crash once and each version's move once, at the first refresh that
    /// can read it, and says nothing of what was there when it began.
    ///
    /// Model: the crashes and the version state it last read.
    @Test(.hegel(testCases: 200))
    func saysEachChangeOnce() async throws {
        try await property(reaching: [
            "crashes from before the watch", "a new crash", "a version moved",
            "a version moved while it could not be read", "a known crash was missing and came back",
        ]) { tc in
            let failureRate = try #draw(.element(of: [0, 0.2, 0.7]), from: tc)
            let window = try #draw(.element(of: [1, 3, 200]), from: tc)
            let gapRate = try #draw(.element(of: [0, 0.3]), from: tc)
            _ = try await watchMachine.run(
                tc,
                from: WatchedApp(failureRate: failureRate, window: window, gapRate: gapRate)
            )
        }
    }
}
