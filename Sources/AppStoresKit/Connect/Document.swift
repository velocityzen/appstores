import Foundation

/// A JSON:API document: the resources asked for, those included with them, and where the next
/// page is.
struct Document<Content: Decodable>: Decodable {
    struct Links: Decodable {
        let next: URL?
    }

    let data: Content
    let included: [IncludedResource]?
    let links: Links?
}

struct Resource<Attributes: Decodable>: Decodable, Identifiable {
    let id: String
    let attributes: Attributes
    let relationships: [String: Relationship]?

    /// The ID of the one resource a relationship names, when the response carries it.
    func related(_ name: String) -> String? {
        relationships?[name]?.id
    }
}

/// A relationship to one resource. One to many, or one the response only links to, has no ID.
struct Relationship: Decodable {
    struct Identifier: Decodable {
        let id: String
    }

    enum CodingKeys: CodingKey {
        case data
    }

    let id: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(Identifier.self, forKey: .data))?.id
    }
}

/// A resource sent along with the ones asked for. It can be of any type, so its attributes are
/// the ones this library reads from any of them, each optional.
struct IncludedResource: Decodable {
    struct Attributes: Decodable {
        // preReleaseVersions, builds
        let version: String?
        let platform: Platform?
        // appStoreVersionPhasedReleases
        let phasedReleaseState: String?
        let currentDayNumber: Int?
    }

    let id: String
    let type: String
    let attributes: Attributes?
}

extension Document {
    /// The included resources of one type, by ID.
    func included(_ type: String) -> [String: IncludedResource.Attributes] {
        Dictionary(
            (included ?? []).filter { $0.type == type }
                .compactMap { resource in resource.attributes.map { (resource.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }
}
