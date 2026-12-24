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
    ///
    /// An item is there once, also when a new one moved it to the next page meanwhile.
    func all<Content: Decodable, Item: Identifiable>(
        _ path: String,
        _ query: [String: String],
        read: (Document<Content>) -> [Item],
        until isEnough: ([Item]) -> Bool = { _ in false }
    ) async -> Result<[Item], StoreError> {
        var items: [Item] = []
        var known: Set<Item.ID> = []
        var visited: Set<URL> = []
        var next: URL? = url(path, query)
        while let url = next, visited.insert(url).inserted {
            let page = await document(at: url, as: Content.self)
            guard case .success(let document) = page else { return page.map { _ in [] } }
            let found = read(document)
            items += found.filter { known.insert($0.id).inserted }
            next = nil
            if let link = document.links?.next, !isEnough(found) {
                guard let page = onThisHost(link) else {
                    return .failure(.invalidURL(link.absoluteString))
                }
                next = page
            }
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
        let request = HTTPRequest(url: url)
        return await retrying(request) { await transport.send(request) }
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
        await retrying(request) {
            // Each attempt takes the token anew: one can expire while a retry waits.
            await tokens.token()
                .map { token in
                    var request = request
                    request.headers["Authorization"] = "Bearer \(token)"
                    return request
                }
                .flatMapAsync { await transport.send($0) }
                .tap(meter.record)
        }
    }

    /// Sends a request with `attempt`, again after a transient failure. A POST is sent once: a
    /// lost answer does not say whether it was carried out.
    private func retrying(
        _ request: HTTPRequest,
        _ attempt: () async -> Result<HTTPResponse, StoreError>
    ) async -> Result<HTTPResponse, StoreError> {
        await withRetry(
            retryPolicy,
            while: { $0.isTransient && request.method == "GET" },
            requestedDelay: \.retryAfter
        ) {
            await attempt().flatMap(Self.check)
        }
    }

    static func check(_ response: HTTPResponse) -> Result<HTTPResponse, StoreError> {
        response.isSuccess ? .success(response) : .failure(StoreError(response: response))
    }

    /// The page a link names, asked of this host whatever host the link has: the request for it
    /// carries the token.
    private func onThisHost(_ link: URL) -> URL? {
        guard
            let link = URLComponents(url: link, resolvingAgainstBaseURL: true),
            var page = URLComponents(url: baseURL, resolvingAgainstBaseURL: true)
        else { return nil }
        page.percentEncodedPath = link.percentEncodedPath
        page.percentEncodedQuery = link.percentEncodedQuery
        return page.url
    }
}
