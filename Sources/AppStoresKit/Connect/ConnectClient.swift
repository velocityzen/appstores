import FP
import FPRetry
import Foundation

/// Asks App Store Connect: signed, retried on transient failures, page after page.
struct ConnectClient: Sendable {
    let baseURL: URL
    let tokens: TokenSource
    let transport: any HTTPTransport
    let retryPolicy: RetryPolicy
    let meter = QuotaMeter()

    /// Up to 3 retries with growing waits, longer when the server asks for it, giving up on
    /// waits over 90 seconds.
    static var defaultRetryPolicy: RetryPolicy {
        RetryPolicy.exponentialBackoff(.milliseconds(500))
            .and(.limitRetries(3))
            .capDelay(.seconds(8))
            .jitter(0.5...1)
            .and(.requestedDelay)
            .limitRetriesByDelay(.seconds(90))
    }

    // MARK: - Requests

    func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        baseURL.appending(path: path)
            .appending(
                queryItems: query.sorted { $0.key < $1.key }
                    .map { URLQueryItem(name: $0.key, value: $0.value) }
            )
    }

    /// One document.
    func document<Content: Decodable>(
        _ path: String,
        _ query: [String: String] = [:],
        as type: Content.Type = Content.self
    ) async -> Result<Document<Content>, StoreError> {
        await document(at: url(path, query), as: type)
    }

    func document<Content: Decodable>(
        at url: URL,
        as type: Content.Type
    ) async -> Result<Document<Content>, StoreError> {
        await signed(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
            .flatMap { JSONCoding.decode(Document<Content>.self, from: $0.body) }
    }

    /// The items of a list, page after page, each page turned into items by `read`. Stops after
    /// the last page, or after the first one `isEnough` accepts: a list sorted newest first
    /// need not be read past the dates asked for.
    func all<Content: Decodable, Item>(
        _ path: String,
        _ query: [String: String],
        read: (Document<Content>) -> [Item],
        until isEnough: ([Item]) -> Bool = { _ in false }
    ) async -> Result<[Item], StoreError> {
        var items: [Item] = []
        var next: URL? = url(path, query)
        while let url = next {
            let page = await document(at: url, as: Content.self)
            guard case .success(let document) = page else { return page.map { _ in [] } }
            let found = read(document)
            items += found
            next = isEnough(found) ? nil : document.links?.next.flatMap(onThisHost)
        }
        return .success(items)
    }

    /// A gzipped report the API itself serves.
    func report(
        _ path: String,
        _ query: [String: String]
    ) async -> Result<Data, StoreError> {
        await signed(
            HTTPRequest(
                url: url(path, query),
                headers: ["Accept": "application/a-gzip, application/json"]
            )
        )
        .flatMap { Gzip.unpacked($0.body) }
    }

    /// A gzipped report on the storage service a segment links to. The link is signed already,
    /// so the request goes without the API token, which that host must not see.
    func download(_ url: URL) async -> Result<Data, StoreError> {
        await send(HTTPRequest(url: url))
            .flatMap { Gzip.unpacked($0.body) }
    }

    /// Creates a resource.
    func post(_ path: String, body: some Encodable) async -> Result<Void, StoreError> {
        await JSONCoding.data(body)
            .flatMapAsync { body in
                await signed(
                    HTTPRequest(
                        method: "POST",
                        url: url(path),
                        headers: [
                            "Accept": "application/json", "Content-Type": "application/json",
                        ],
                        body: body
                    )
                )
            }
            .asUnit()
    }

    // MARK: - Sending

    /// Sends a request with the API token.
    private func signed(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        await tokens.token()
            .map { token in
                var request = request
                request.headers["Authorization"] = "Bearer \(token)"
                return request
            }
            .flatMapAsync { await send($0) }
            .tap(meter.record)
    }

    /// Sends a request, again after a transient failure. A POST is sent once: a lost answer
    /// does not say whether it was carried out.
    private func send(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        await withRetry(
            retryPolicy,
            while: { $0.isTransient && request.method == "GET" },
            requestedDelay: \.retryAfter
        ) {
            await transport.send(request).flatMap(Self.check)
        }
    }

    static func check(_ response: HTTPResponse) -> Result<HTTPResponse, StoreError> {
        response.isSuccess ? .success(response) : .failure(StoreError(response: response))
    }

    /// A next page elsewhere is not followed: the request for it carries the token.
    private func onThisHost(_ url: URL) -> URL? {
        url.host() == baseURL.host() && url.port == baseURL.port && url.scheme == baseURL.scheme
            ? url : nil
    }
}
