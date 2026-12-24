import Foundation

/// A review a customer wrote on the App Store. Ratings without words are not among them.
public struct Review: Sendable, Hashable, Encodable, Identifiable {
    public let id: String
    /// 1 to 5 stars.
    public let rating: Int
    public let title: String?
    public let body: String?
    public let nickname: String?
    /// The App Store's country or region, as three letters.
    public let territory: String?
    public let createdAt: Date

    public init(
        id: String,
        rating: Int,
        title: String?,
        body: String?,
        nickname: String?,
        territory: String?,
        createdAt: Date
    ) {
        self.id = id
        self.rating = rating
        self.title = title
        self.body = body
        self.nickname = nickname
        self.territory = territory
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, rating, title, body, nickname, territory
        case createdAt = "created_at"
    }
}

extension [Review] {
    /// The mean rating, or nil without reviews.
    public var averageRating: Double? {
        isEmpty ? nil : Double(map(\.rating).reduce(0, +)) / Double(count)
    }
}
