import Foundation
import Synchronization

/// The requests an API key may make in a rolling hour, and how many are left.
public struct Quota: Sendable, Hashable, Codable {
    public let limit: Int
    public let remaining: Int

    public init(limit: Int, remaining: Int) {
        self.limit = limit
        self.remaining = remaining
    }

    /// Reads `X-Rate-Limit`: `user-hour-lim:3500;user-hour-rem:500;`.
    init?(header: String?) {
        guard let header else { return nil }
        let fields = Dictionary(
            header.split(separator: ";").compactMap { field -> (String, Int)? in
                let parts = field.split(separator: ":", maxSplits: 1)
                guard parts.count == 2,
                    let value = Int(parts[1].trimmingCharacters(in: .whitespaces))
                else { return nil }
                return (parts[0].trimmingCharacters(in: .whitespaces).lowercased(), value)
            },
            uniquingKeysWith: { _, last in last }
        )
        guard let limit = fields["user-hour-lim"], let remaining = fields["user-hour-rem"] else {
            return nil
        }
        self.init(limit: limit, remaining: remaining)
    }
}

/// Keeps the quota the latest response reported.
final class QuotaMeter: Sendable {
    private let latest = Mutex<Quota?>(nil)

    var quota: Quota? {
        latest.withLock { $0 }
    }

    func record(_ response: HTTPResponse) {
        guard let quota = Quota(header: response.header("x-rate-limit")) else { return }
        latest.withLock { $0 = quota }
    }
}
