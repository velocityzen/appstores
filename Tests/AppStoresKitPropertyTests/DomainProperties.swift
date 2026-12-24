import FP
import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Domain properties", .hegel)
struct DomainProperties {
    static let apps: Gen<[StoreApp]> = Gen { tc in
        let names = try tc.draw(
            .array(
                of: .element(of: ["Acorn", "acorn", "Acorn Pro", "Harbor", "Ha", "Éclair", ""]),
                count: 0...5
            )
        )
        return names.enumerated().map { index, name in
            StoreApp(
                id: "\(100 + index)",
                name: name,
                bundleID: "com.example.app\(index)",
                sku: "\(index)"
            )
        }
    }

    /// Each app that a name matches exactly is picked by it, and no other one is; the apps keep
    /// the order they are listed in, each once.
    @Test(.hegel(testCases: 500))
    func pickedExactly() throws {
        try property(reaching: ["picked", "nothing matches"]) { tc in
            let apps = try #draw(Self.apps, from: tc)
            let names = try #draw(
                .array(
                    of: .element(of: [
                        "ACORN", "Acorn Pro", "harbor", "Ha", "100", "102", "COM.EXAMPLE.APP1",
                        "Aco",
                    ]),
                    count: 1...3
                ),
                from: tc
            )
            func matches(_ app: StoreApp, _ name: String) -> Bool {
                [app.id, app.name, app.bundleID].contains { $0.lowercased() == name.lowercased() }
            }
            let picked = StoreApp.picked(by: names, exactly: true, from: apps)
            if names.allSatisfy({ name in apps.contains { matches($0, name) } }) {
                try tc.event("picked")
                #expect(
                    picked == .success(apps.filter { app in names.contains { matches(app, $0) } })
                )
            } else {
                try tc.event("nothing matches")
                #expect(picked.isFailure, "each name must pick something")
            }
        }
    }

    /// An app is found by its name in capitals and in small letters, in any alphabet.
    @Test(.hegel(testCases: 500))
    func anyCase() throws {
        try property { tc in
            let name = try #draw(
                .oneOf(
                    .element(of: ["Οδος", "Straße", "Éclair", "İstanbul"]),
                    .string(count: 1...6)
                ),
                from: tc
            )
            let app = StoreApp(id: "1", name: name, bundleID: "b", sku: "s")
            #expect(
                StoreApp.picked(by: [name.uppercased()], exactly: true, from: [app])
                    == .success([app])
            )
            #expect(
                StoreApp.picked(by: [name.lowercased()], exactly: true, from: [app])
                    == .success([app])
            )
        }
    }

    /// The versions to show are, for each platform, the one on the App Store and the newer
    /// ones, older first.
    @Test(.hegel(testCases: 500))
    func currentVersions() throws {
        try property(reaching: ["an older one left out", "nothing live"]) { tc in
            let versions = try #draw(
                .array(
                    of: Gen { tc in
                        (
                            platform: try tc.draw(.element(of: [Platform.iOS, .macOS])),
                            state: try tc.draw(
                                .element(of: [VersionState.live, .replaced, .inReview, .rejected])
                            )
                        )
                    },
                    count: 0...5
                ),
                from: tc
            )
            .enumerated()
            .map { index, version in
                AppVersion(
                    id: "\(index)",
                    platform: version.platform,
                    number: "\(index)",
                    state: version.state,
                    createdAt: .noon.addingTimeInterval(Double(index))
                )
            }
            let order = try tc.draw(Draw.order(versions.count), named: "order")
            let shown = order.map { versions[$0] }.current
            for platform in [Platform.iOS, .macOS] {
                let own = versions.filter { $0.platform == platform && $0.state != .replaced }
                let live = own.firstIndex { $0.state == .live }
                if let live, live > 0 { try tc.event("an older one left out") }
                if live == nil, !own.isEmpty { try tc.event("nothing live") }
                #expect(shown.filter { $0.platform == platform } == Array(own[(live ?? 0)...]))
            }
        }
    }

    /// A query can hold any number of days and of apps at a time, and reading with it neither
    /// stops the process nor asks for less than one day.
    @Test(.hegel(testCases: 50))
    func anyQuery() async throws {
        let key = try #require(APIKey.fixed)
        try await property { tc in
            let days = try #draw(.element(of: [Int.min, -1, 0, 1, Int.max]), from: tc)
            let concurrency = try #draw(.element(of: [Int.min, -1, 0, 1, Int.max]), from: tc)
            var query = StatusQuery()
            query.days = days
            query.concurrency = concurrency
            let server = StubServer { url in
                url.path() == "/v1/apps"
                    ? .json([
                        "data": [
                            [
                                "type": "apps", "id": "1",
                                "attributes": ["name": "A", "bundleId": "b", "sku": "s"],
                            ]
                        ],
                        "links": [:],
                    ]) : .error(404, "There were no sales for the date specified.")
            }
            let snapshot = try await StoreMonitor(connect: server.connect(key: key)).snapshot(query)
                .get()
            #expect(snapshot.days >= 1)
            #expect(snapshot.apps.first?.sales.value?.days.count == snapshot.days)
        }
    }

    /// Without `exactly`, a name that matches exactly picks the same apps as with it, and any
    /// other name picks the apps it is part of.
    @Test(.hegel(testCases: 500))
    func pickedByPart() throws {
        try property(reaching: ["exact", "part"]) { tc in
            let apps = try #draw(Self.apps, from: tc)
            let name = try #draw(
                .element(of: ["acorn", "Ha", "cor", "eclair", "example", "zzz"]),
                from: tc
            )
            let exactly = StoreApp.picked(by: [name], exactly: true, from: apps)
            let picked = StoreApp.picked(by: [name], from: apps)
            if exactly.isSuccess {
                try tc.event("exact")
                #expect(picked == exactly)
            } else if case .success(let found) = picked {
                try tc.event("part")
                func holds(_ text: String) -> Bool {
                    text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
                #expect(!found.isEmpty)
                #expect(found == apps.filter { holds($0.name) || holds($0.bundleID) })
            }
        }
    }

    /// A public type that can be encoded and decoded comes back as it was.
    @Test(.hegel(testCases: 300))
    func codable() throws {
        func comesBack<T: Codable & Equatable>(
            _ value: T,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            let read = JSONCoding.data([value]).flatMap { JSONCoding.decode([T].self, from: $0) }
            #expect(read == .success([value]), sourceLocation: sourceLocation)
        }
        try property { tc in
            try comesBack(
                try tc.draw(
                    .oneOf(
                        .element(of: [Platform.iOS, .macOS, .tvOS, .visionOS]),
                        .element(of: [Platform.other("WATCH_OS")])
                    ),
                    named: "platform"
                )
            )
            try comesBack(try tc.draw(Draw.days, named: "day"))
            try comesBack(try tc.draw(CrashReportProperties.rows, named: "row"))
            try comesBack(
                PhasedRelease(
                    state: try tc.draw(
                        .element(of: [.active, .inactive, .paused, .complete]),
                        named: "state"
                    ),
                    day: try tc.draw(.optional(.int(in: 1...7)), named: "day of 7")
                )
            )
            try comesBack(VersionState(rawValue: try tc.draw(.string(count: 0...5), named: "raw")))
            try comesBack(Quota(limit: try tc.draw(.int(), named: "limit"), remaining: 1))
        }
    }

    /// Crashes by version, by device and by system each add up to the total, most first, and so
    /// do the crashes of the days when every row is on one of them.
    @Test(.hegel(testCases: 300))
    func crashTotals() throws {
        try property { tc in
            let counts = try #draw(.array(of: CrashReportProperties.rows, count: 0...10), from: tc)
            let crashes = StoreCrashes(
                days: ReportDay(number: 20_004).last(5),
                reportedThrough: nil,
                counts: counts
            )
            let part = try #draw(.int(in: 0...2), from: tc)
            let path = [\CrashCount.version, \.device, \.osVersion][part]
            let ranked = crashes.ranked(by: path)
            #expect(ranked.map(\.crashes).reduce(0, +) == crashes.total)
            #expect(Set(ranked.map(\.name)) == Set(counts.map { $0[keyPath: path] }))
            #expect(ranked.count == Set(ranked.map(\.name)).count, "each once")
            #expect(ranked.map(\.crashes) == ranked.map(\.crashes).sorted(by: >), "most first")
            #expect(crashes.perDay.reduce(0, +) == crashes.total)
        }
    }

    /// What is kept under a name comes back under that name only, as it was last stored.
    @Test(.hegel(testCases: 100))
    func cache() throws {
        try property(reaching: ["stored again", "a name not stored"]) { tc in
            let names = [
                "sales/850/2026-12-23", "sales/850/2026-12-24", "crashes-1/aB", "crashes-1/ab",
                "crashes-1/a.b", "crashes-1/a_b", "crashes-1/a+b", "crashes-1/..", "crashes-1/é",
                "crashes-1/__",
            ]
            let stores = try #draw(
                .array(
                    of: Gen { tc in
                        (
                            name: try tc.draw(.element(of: names)),
                            data: try tc.draw(.bytes(count: 0...4))
                        )
                    },
                    count: 0...6
                ),
                from: tc
            )
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let cache = ReportCache(directory: folder)
            var model: [String: Data] = [:]
            for (name, bytes) in stores {
                if model[name] != nil { try tc.event("stored again") }
                cache.store(Data(bytes), as: name)
                model[name] = Data(bytes)
            }
            for name in names {
                if model[name] == nil { try tc.event("a name not stored") }
                #expect(cache.data(name) == model[name], "\(name)")
            }
        }
    }

    /// Only the user can open the folder and the file a report is kept in, whoever could open
    /// the folder before.
    @Test(.hegel(testCases: 100))
    func onlyTheUser() throws {
        try property(reaching: ["was open to others"]) { tc in
            let before = try #draw(.optional(.element(of: [0o700, 0o750, 0o755, 0o777])), from: tc)
            let folder = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let inner = folder.appending(path: "sales")
            if let before {
                if before != 0o700 { try tc.event("was open to others") }
                try FileManager.default.createDirectory(
                    at: inner,
                    withIntermediateDirectories: true
                )
                try FileManager.default.setAttributes(
                    [.posixPermissions: before],
                    ofItemAtPath: inner.path
                )
            }
            ReportCache(directory: folder).store(Data([1]), as: "sales/x")
            func mode(_ url: URL) throws -> Int? {
                try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]
                    as? Int
            }
            #expect(try mode(inner) == 0o700)
            #expect(try mode(inner.appending(path: "x")) == 0o600)
        }
    }
}
