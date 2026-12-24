import FP
import FPRetry
import Foundation
import HegelTesting
import Synchronization
import Testing

@testable import AppStoresKit

/// Answers in a drawn order. Each takes some time, and the clock moves by it.
final class ScriptedServer: HTTPTransport {
    struct Step: Sendable {
        let status: Int
        let remaining: Int?
        /// Seconds until the next request.
        let wait: Double
    }

    struct Seen: Sendable {
        let request: HTTPRequest
        let at: Date
    }

    let clock: TestClock
    private let state: Mutex<(steps: [Step], seen: [Seen])>

    init(_ steps: [Step], clock: TestClock) {
        self.clock = clock
        self.state = Mutex((steps, []))
    }

    var seen: [Seen] { state.withLock { $0.seen } }

    func send(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        let step = state.withLock { state in
            state.seen.append(Seen(request: request, at: clock.now))
            return state.steps.isEmpty
                ? Step(status: 200, remaining: nil, wait: 0) : state.steps.removeFirst()
        }
        clock.now += step.wait
        return .success(
            HTTPResponse(
                status: step.status,
                headers: step.remaining.map {
                    ["X-Rate-Limit": "user-hour-lim:3500;user-hour-rem:\($0);"]
                }
                    ?? [:],
                body: Data(#"{"data":[],"links":{}}"#.utf8)
            )
        )
    }
}

@Suite("Request properties", .hegel)
struct RequestProperties {
    static let steps: Gen<[ScriptedServer.Step]> = .array(
        of: Gen { tc in
            ScriptedServer.Step(
                status: try tc.draw(.element(of: [200, 200, 404, 403, 429, 500, 503])),
                remaining: try tc.draw(.optional(.int(in: 1...3_500))),
                wait: try tc.draw(
                    .oneOf(.element(of: [0, 60, 90, 839, 841]), .double(in: 0...1_000))
                )
            )
        },
        count: 1...10
    )

    /// Three requests, each tried again up to three times, through a drawn row of answers.
    static func run(_ steps: [ScriptedServer.Step]) async throws -> (
        ScriptedServer, AppStoreConnect
    ) {
        let clock = TestClock()
        let server = ScriptedServer(steps, clock: clock)
        let connect = AppStoreConnect(
            key: try #require(APIKey.fixed),
            vendorNumber: nil,
            transport: server,
            retryPolicy: .limitRetries(3),
            now: { clock.now }
        )
        for _ in 0..<3 { _ = await connect.apps() }
        return (server, connect)
    }

    /// No request carries a token that ran out before it was sent, a retry after a long wait
    /// included.
    @Test(.hegel(testCases: 300))
    func freshTokens() async throws {
        try await property(reaching: ["a retry after a long wait"]) { tc in
            let steps = try tc.draw(Self.steps, named: "steps")
            let (server, _) = try await Self.run(steps)
            for (step, sent) in zip([nil] + steps.map(Optional.some), server.seen) {
                if let step, step.status >= 429, step.wait > 840 {
                    try tc.event("a retry after a long wait")
                }
                let header = try #require(sent.request.headers["Authorization"])
                let claims = try TokenProperties.claims(String(header.dropFirst("Bearer ".count)))
                #expect(Double(claims.exp) > sent.at.timeIntervalSince1970)
            }
        }
    }

    /// The quota is the one the latest answer reported, an error answer included.
    @Test(.hegel(testCases: 300))
    func latestQuota() async throws {
        try await property(reaching: ["reported with an error"]) { tc in
            let steps = try tc.draw(Self.steps, named: "steps")
            let (server, connect) = try await Self.run(steps)
            let last = steps.prefix(server.seen.count).last { $0.remaining != nil }
            if let last, last.status != 200 { try tc.event("reported with an error") }
            #expect(connect.quota?.remaining == last?.remaining)
        }
    }

    // MARK: - Pages

    /// Every page is read once, whether its link names this host in full, in capitals, with its
    /// port, by its path alone, or names another host. All go to this host, so the token does
    /// too, and a link back to a page that was read ends the list.
    @Test(.hegel(testCases: 200))
    func pages() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["a link back", "another host"]) { tc in
            let links = try #draw(
                .array(
                    of: .element(of: [
                        "https://api.appstoreconnect.apple.com",
                        "https://API.AppStoreConnect.apple.com",
                        "https://api.appstoreconnect.apple.com:443", "", "https://evil.example.com",
                        "http://api.appstoreconnect.apple.com",
                        "https://api.appstoreconnect.apple.com@evil.com",
                    ]),
                    count: 0...4
                ),
                from: tc
            )
            let back = try #draw(.optional(.int(in: 0...links.count)), from: tc)
            if back != nil { try tc.event("a link back") }
            if links.contains(where: { $0.contains("evil") }) { try tc.event("another host") }
            let server = StubServer { url in
                let page = url.query("cursor").flatMap(Int.init) ?? 0
                let next = page < links.count ? "\(links[page])/v1/apps?cursor=\(page + 1)" : nil
                let loop = back.map { "https://api.appstoreconnect.apple.com/v1/apps?cursor=\($0)" }
                let app: [String: Any] = [
                    "type": "apps", "id": "\(page)",
                    "attributes": ["name": "A", "bundleId": "b", "sku": "s"],
                ]
                return .json(["data": [app], "links": (next ?? loop).map { ["next": $0] } ?? [:]])
            }
            let limited = LimitedTransport(server, limit: 20)
            let connect = AppStoreConnect(
                key: key,
                vendorNumber: nil,
                transport: limited,
                retryPolicy: .limitRetries(0),
                now: { .noon }
            )
            let apps = try await connect.apps().get()
            #expect(apps.map(\.id) == (0...links.count).map(String.init))
            #expect(
                server.asked.allSatisfy {
                    $0.host()?.lowercased() == "api.appstoreconnect.apple.com"
                }
            )
            #expect(server.asked.allSatisfy { $0.scheme == "https" && ($0.port ?? 443) == 443 })
        }
    }

    /// An item that moved to the next page while the list was read is there once.
    @Test(.hegel(testCases: 200))
    func movedItems() async throws {
        let key = try #require(APIKey.fixed)
        try await property(reaching: ["moved"]) { tc in
            let count = try #draw(.int(in: 0...9), from: tc)
            let size = try #draw(.int(in: 1...4), from: tc)
            let moved = try #draw(.int(in: 0...2), from: tc)
            if moved > 0, count > size { try tc.event("moved") }
            let server = StubServer { url in
                // New reviews push the others back by `moved` once the first page was read.
                let start = url.query("cursor").flatMap(Int.init) ?? 0
                let from = start == 0 ? 0 : max(0, start - moved)
                let page = (0..<count).dropFirst(from).prefix(size + (start == 0 ? 0 : moved))
                let next = start + size
                return .json([
                    "data": page.map {
                        [
                            "type": "customerReviews", "id": "\($0)",
                            "attributes": ["rating": 5, "createdDate": "2026-12-24T10:00:00Z"]
                                as [String: Any],
                        ] as [String: Any]
                    },
                    "links": next < count
                        ? [
                            "next":
                                "https://api.appstoreconnect.apple.com/v1/apps/111/customerReviews?cursor=\(next)"
                        ]
                        : [:],
                ])
            }
            let reviews = try await server.connect(key: key)
                .reviews(of: .acorn, since: .noon.addingTimeInterval(-86_400)).get()
            #expect(reviews.map(\.id) == (0..<count).map(String.init))
        }
    }

    // MARK: - Dates

    /// Text reads as a date only when all of it is one, with a day and a time that exist.
    @Test(.hegel(testCases: 1_000))
    func dates() throws {
        try property(reaching: ["a date", "not a date"]) { tc in
            let day = try #draw(
                .element(of: [
                    "2026-12-24", "2024-02-29", "2026-02-30", "2025-02-29", "2026-13-01",
                    "2026-00-10",
                ]),
                from: tc
            )
            let hour = try #draw(.element(of: ["00", "10", "23", "24", "25"]), from: tc)
            let minute = try #draw(.element(of: ["00", "59", "60", "61"]), from: tc)
            let fraction = try #draw(.element(of: ["", ".5", ".123", "."]), from: tc)
            let zone = try #draw(
                .element(of: ["Z", "+00:00", "-08:00", "+0530", "", "+24:00", "-08:60", "+08"]),
                from: tc
            )
            let after = try #draw(.element(of: ["", "", "x", " ", "Z"]), from: tc)
            let raw = "\(day)T\(hour):\(minute):07\(fraction)\(zone)\(after)"
            let start: Double? = ["2026-12-24": 1_798_070_400, "2024-02-29": 1_709_164_800][day]
            let offset: Double? = ["Z": 0, "+00:00": 0, "-08:00": -28_800, "+0530": 19_800][
                zone + after
            ]
            let part: Double? = ["": 0, ".5": 0.5, ".123": 0.123][fraction]
            guard let start, let offset, let part, let hours = Double(hour), hours < 24,
                let minutes = Double(minute), minutes < 60
            else {
                try tc.event("not a date")
                #expect(JSONCoding.parseDate(raw) == nil, "\(raw)")
                return
            }
            try tc.event("a date")
            let expected = start + hours * 3_600 + minutes * 60 + 7 + part - offset
            let read = try #require(JSONCoding.parseDate(raw), "\(raw)")
            #expect(abs(read.timeIntervalSince1970 - expected) < 0.000_5, "to the millisecond")
        }
    }
}

/// Ends a test that would ask for pages without end.
struct LimitedTransport: HTTPTransport {
    let server: StubServer
    let limit: Int

    init(_ server: StubServer, limit: Int) {
        self.server = server
        self.limit = limit
    }

    func send(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        server.asked.count < limit
            ? await server.send(request) : .failure(.transport("too many requests"))
    }
}
