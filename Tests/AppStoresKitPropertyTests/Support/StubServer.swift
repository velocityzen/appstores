import FP
import FPRetry
import Foundation
import Synchronization

@testable import AppStoresKit

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

extension APIKey {
    /// The same key in every run, so that a failure replays.
    static let fixed: APIKey? =
        (try? P256.Signing.PrivateKey(
            rawRepresentation: Data(repeating: 1, count: 32)
        ))
        .map { APIKey(id: "KEY", issuerID: "ISSUER", privateKey: $0) }
}

/// Answers each request from a function of its URL, and keeps what was asked for.
final class StubServer: HTTPTransport {
    private let answer: @Sendable (URL) -> HTTPResponse
    private let log = Mutex<[URL]>([])

    init(_ answer: @escaping @Sendable (URL) -> HTTPResponse) {
        self.answer = answer
    }

    var asked: [URL] { log.withLock { $0 } }

    func send(_ request: HTTPRequest) async -> Result<HTTPResponse, StoreError> {
        log.withLock { $0.append(request.url) }
        return .success(answer(request.url))
    }

    func connect(key: APIKey, cache: ReportCache = .off) -> AppStoreConnect {
        AppStoreConnect(
            key: key,
            vendorNumber: "850",
            transport: self,
            cache: cache,
            retryPolicy: .limitRetries(0),
            now: { .noon }
        )
    }
}

extension URL {
    func query(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == name }?.value
    }
}

extension HTTPResponse {
    static func json(_ body: [String: Any], status: Int = 200) -> HTTPResponse {
        HTTPResponse(
            status: status,
            body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        )
    }

    static func error(_ status: Int, _ detail: String) -> HTTPResponse {
        json(["errors": [["code": "NOT_FOUND", "detail": detail]]], status: status)
    }
}
