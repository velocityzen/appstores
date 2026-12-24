import FP
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Sends requests with `URLSession`, bypassing its cache so every refresh sees fresh data.
public struct URLSessionTransport: HTTPTransport {
    let session: URLSession

    public init(session: URLSession = URLSessionTransport.shared) {
        self.session = session
    }

    /// The uncached session every transport shares, kept for the life of the process: on Linux,
    /// FoundationNetworking aborts when a session that sent requests is deallocated.
    public static let shared = uncachedSession()

    static func uncachedSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    public func send(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        await load(request.urlRequest)
            .flatMap(HTTPResponse.from)
    }

    private func load(_ request: URLRequest) async -> Result<(Data, URLResponse), StoreError> {
        await Result.fromAsync { try await session.data(for: request) }
            .mapError { .transport($0.localizedDescription) }
    }
}

extension HTTPRequest {
    var urlRequest: URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }
}

extension HTTPResponse {
    static func from(_ loaded: (Data, URLResponse)) -> Result<HTTPResponse, StoreError> {
        Result.fromOptional(loaded.1 as? HTTPURLResponse, error: .transport("not an HTTP response"))
            .map { HTTPResponse(status: $0.statusCode, headers: $0.stringHeaders, body: loaded.0) }
    }
}

extension HTTPURLResponse {
    var stringHeaders: [String: String] {
        Dictionary(
            allHeaderFields.compactMap { key, value in
                (key as? String).map { ($0, "\(value)") }
            },
            uniquingKeysWith: { _, last in last }
        )
    }
}
