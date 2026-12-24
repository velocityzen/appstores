import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("App Store Connect client")
struct ConnectClientTests {
    static func apps(_ ids: String..., next: String? = nil) -> HTTPResponse {
        let data = ids.map {
            #"{"type":"apps","id":"\#($0)","attributes":{"name":"App \#($0)","bundleId":"b","sku":"s"}}"#
        }
        let links = next.map { #"{"next":"\#($0)"}"# } ?? "{}"
        return .ok(#"{"data":[\#(data.joined(separator: ","))],"links":\#(links)}"#)
    }

    @Test("a list is read page after page, each request signed")
    func pages() async throws {
        let transport = StubTransport { request, _ in
            request.query("cursor") == "2"
                ? Self.apps("3")
                : Self.apps(
                    "1",
                    "2",
                    next: "https://api.appstoreconnect.apple.com/v1/apps?cursor=2"
                )
        }
        let apps = try await AppStoreConnect.stubbed(transport).apps().get()
        #expect(apps.map(\.id) == ["1", "2", "3"])
        #expect(transport.requests.count == 2)
        #expect(
            transport.requests.allSatisfy {
                $0.headers["Authorization"]?.hasPrefix("Bearer ") == true
            }
        )
    }

    @Test(
        "a next page with another host, port or scheme is asked of this host: the token goes along",
        arguments: [
            "https://evil.example.com/v1/apps?cursor=2",
            "https://api.appstoreconnect.apple.com:8443/v1/apps?cursor=2",
            "http://api.appstoreconnect.apple.com/v1/apps?cursor=2",
        ]
    )
    func foreignPage(next: String) async throws {
        let transport = StubTransport { request, _ in
            request.query("cursor") == nil ? Self.apps("1", next: next) : Self.apps("2")
        }
        let apps = try await AppStoreConnect.stubbed(transport).apps().get()
        #expect(apps.map(\.id) == ["1", "2"])
        let page = "https://api.appstoreconnect.apple.com/v1/apps?cursor=2"
        #expect(transport.requests.last?.url.absoluteString == page)
    }

    @Test("a GET is sent again after a server error, a POST is not")
    func retries() async throws {
        let transport = StubTransport { request, attempt in
            request.method == "GET" && attempt == 1 ? Self.apps("1") : .error(503, "busy")
        }
        let connect = AppStoreConnect.stubbed(transport)
        #expect(await connect.apps().isSuccess)
        #expect(transport.requests.count == 2)
        #expect(
            await connect.requestAnalytics(for: .wool).map { true }
                == .failure(.server(status: 503, message: "busy"))
        )
        #expect(transport.requests.count == 3)
    }

    @Test(
        "an error status becomes the matching error, with Apple's words",
        arguments: [
            (HTTPResponse.error(401, "bad token"), StoreError.unauthorized("bad token")),
            (.error(403, "no role"), .forbidden("no role")),
            (.error(404, "gone"), .notFound("gone")),
            (.error(429, code: "RATE_LIMIT_EXCEEDED", "slow down"), .rateLimited),
            (
                .raw(429, headers: ["X-Rate-Limit": "user-hour-lim:3500;user-hour-rem:0;"]),
                .rateLimited
            ),
            (.raw(429, headers: ["Retry-After": "7"]), .throttled(retryAfter: .seconds(7))),
            (.raw(400, "<html>"), .unexpectedStatus(400, message: "HTTP 400")),
        ]
    )
    func errors(response: HTTPResponse, expected: StoreError) {
        #expect(StoreError(response: response) == expected)
    }

    @Test("the hourly quota comes from the latest response")
    func quota() async {
        let transport = StubTransport { _, _ in
            HTTPResponse(
                status: 200,
                headers: ["X-Rate-Limit": "user-hour-lim:3500;user-hour-rem:500;"],
                body: Self.apps().body
            )
        }
        let connect = AppStoreConnect.stubbed(transport)
        #expect(connect.quota == nil)
        _ = await connect.apps()
        #expect(connect.quota == Quota(limit: 3500, remaining: 500))
        #expect(Quota(header: "nonsense") == nil)
    }
}

@Suite("Picking apps")
struct PickingAppsTests {
    let apps = [StoreApp.movies, .wool]

    @Test("a name, bundle ID or Apple ID picks its app; none picks all")
    func exact() throws {
        #expect(try StoreApp.picked(by: [], from: apps).get() == apps)
        for name in ["Wool", "wool", "com.example.WOOL", "111"] {
            #expect(try StoreApp.picked(by: [name], exactly: true, from: apps).get() == [.wool])
        }
    }

    @Test("part of a name picks apps, unless names must be exact")
    func partial() throws {
        #expect(try StoreApp.picked(by: ["movie"], from: apps).get() == [.movies])
        #expect(try StoreApp.picked(by: ["example"], from: apps).get() == apps)
        #expect(StoreApp.picked(by: ["movie"], exactly: true, from: apps).isFailure)
    }

    @Test("an exact name wins over apps it is only part of")
    func exactWins() throws {
        let pro = StoreApp(id: "3", name: "Wool Pro", bundleID: "com.example.woolpro", sku: "P")
        #expect(try StoreApp.picked(by: ["wool"], from: [.wool, pro]).get() == [.wool])
    }

    @Test("a name that picks nothing fails and lists the apps")
    func unknown() {
        let message = StoreApp.picked(by: ["wool", "nope"], from: apps)
            .match({ _ in "" }, \.localizedDescription)
        #expect(message.contains("\"nope\"") && message.contains("com.example.movies"))
    }
}
