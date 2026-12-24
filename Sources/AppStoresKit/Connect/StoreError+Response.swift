import FP
import Foundation

/// The body App Store Connect sends with an error status.
struct ConnectErrors: Decodable {
    struct Item: Decodable {
        let code: String?
        let title: String?
        let detail: String?
    }

    let errors: [Item]

    static func first(in body: Data) -> Item? {
        JSONCoding.decode(ConnectErrors.self, from: body).map(\.errors.first).getOrElse(nil)
    }
}

extension StoreError {
    /// The error a response that is not a success means.
    init(response: HTTPResponse) {
        let error = ConnectErrors.first(in: response.body)
        let message =
            error?.detail ?? error?.title ?? "HTTP \(response.status)"
        switch response.status {
            case 401: self = .unauthorized(message)
            case 403: self = .forbidden(message)
            case 404: self = .notFound(message)
            case 429 where error?.code == "RATE_LIMIT_EXCEEDED" || response.isQuotaSpent:
                self = .rateLimited
            case 429: self = .throttled(retryAfter: response.retryAfter)
            case 500...:
                self = .server(
                    status: response.status,
                    message: message,
                    retryAfter: response.retryAfter
                )
            default: self = .unexpectedStatus(response.status, message: message)
        }
    }
}

extension HTTPResponse {
    var isQuotaSpent: Bool {
        Quota(header: header("x-rate-limit")).map { $0.remaining <= 0 } ?? false
    }

    var retryAfter: Duration? {
        header("retry-after").flatMap(Int64.init).map(Duration.seconds)
    }
}
