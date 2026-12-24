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

    /// One app with these builds, or none that could be read, and these crashes.
    static func snapshot(builds: [Build]? = [], crashes: [String] = []) -> StatusSnapshot {
        let status = AppStatus(
            app: .acorn,
            versions: Reading(.success([])),
            builds: Reading(builds.map { .success($0) } ?? .failure(.rateLimited)),
            sales: Reading(.failure(.rateLimited)),
            storeCrashes: Reading(.failure(.rateLimited)),
            testFlightCrashes: Reading(.success(crashes.map(crash))),
            reviews: Reading(.success([]))
        )
        return StatusSnapshot(apps: [status], days: 7, quota: nil, fetchedAt: .noon)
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

    /// A watch says a build when it first shows and each time its processing moves on, once.
    ///
    /// Model: the processing of each build when it was last read.
    @Test(.hegel(testCases: 300))
    func builds() throws {
        try property(reaching: ["a new build", "processing moved on", "not read"]) { tc in
            let states = Gen<Build.Processing?>.optional(
                .element(of: [Build.Processing.processing, .valid, .failed])
            )
            let refreshes = try #draw(
                .array(of: .optional(.array(of: states, count: 0...3)), count: 1...6),
                from: tc
            )
            var known = KnownStatus()
            var model: [String: Build.Processing?]?
            for refresh in refreshes {
                let builds = refresh.map { states in
                    states.enumerated().map { index, state in
                        Build(
                            id: "\(index)",
                            version: "2.5",
                            number: "\(index)",
                            platform: .iOS,
                            processing: state,
                            uploadedAt: nil
                        )
                    }
                }
                let changes = known.record(WatchedApp.snapshot(builds: builds))
                let said = changes.compactMap { change -> Build? in
                    if case .build(let build) = change.event { build } else { nil }
                }
                guard let builds else {
                    try tc.event("not read")
                    #expect(said.isEmpty)
                    continue
                }
                let expected = builds.filter { build in
                    guard let model else { return false }
                    return model[build.id].map { $0 != build.processing } ?? true
                }
                #expect(said == expected)
                for build in expected {
                    try tc.event(model?[build.id] == nil ? "a new build" : "processing moved on")
                }
                model = (model ?? [:]).merging(builds.map { ($0.id, $0.processing) }) { $1 }
            }
        }
    }

    /// The log shows the newest changes first, at most as many as fit, and marks as new those
    /// of the last refresh. Clearing it empties it.
    @Test(.hegel(testCases: 300))
    func log() throws {
        try property(reaching: ["cleared", "more than fit"]) { tc in
            // How many crashes come with each refresh, or nil for a press of `r`.
            let steps = try #draw(.array(of: .optional(.int(in: 0...12)), count: 1...8), from: tc)
            let log = ChangeLog()
            _ = log.record(WatchedApp.snapshot(crashes: []))
            var crashes: [String] = []
            var shown: [String] = []
            for step in steps {
                guard let count = step else {
                    log.clear()
                    shown = []
                    try tc.event("cleared")
                    continue
                }
                let new = (0..<count).map { "C\(crashes.count + $0)" }
                crashes = new + crashes
                if new.count + shown.count > ChangeLog.capacity { try tc.event("more than fit") }
                shown = Array((new + shown).prefix(ChangeLog.capacity))
                let watched = log.record(WatchedApp.snapshot(crashes: crashes))
                let said = watched.changes.compactMap { change -> String? in
                    if case .crash(let crash) = change.event { crash.id } else { nil }
                }
                #expect(said == shown)
                #expect(watched.newCount == new.count)
            }
        }
    }
}
