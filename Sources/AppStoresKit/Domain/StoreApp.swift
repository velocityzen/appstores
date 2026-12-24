import Foundation

/// An app in App Store Connect.
public struct StoreApp: Sendable, Hashable, Encodable, Identifiable {
    /// Its Apple ID, the number in its App Store link.
    public let id: String
    public let name: String
    public let bundleID: String
    /// The product identifier its in-app purchases name as their parent in sales reports.
    public let sku: String

    public init(id: String, name: String, bundleID: String, sku: String) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.sku = sku
    }

    enum CodingKeys: String, CodingKey {
        case id, name, sku
        case bundleID = "bundle_id"
    }
}

extension StoreApp {
    /// Whether `text` is its Apple ID, bundle ID or name, without regard to case.
    func isNamed(_ text: String) -> Bool {
        id == text || bundleID.caseless == text.caseless || name.caseless == text.caseless
    }

    /// Whether `text` is part of its name or bundle ID.
    func mentions(_ text: String) -> Bool {
        name.localizedStandardContains(text) || bundleID.localizedStandardContains(text)
    }

    /// The apps that `names` pick, in the order listed: those a name matches exactly or, when
    /// there are none and `exactly` is false, those it is part of. No names pick every app. A
    /// name that picks nothing is a failure that lists what there is.
    public static func picked(
        by names: [String],
        exactly: Bool = false,
        from apps: [StoreApp]
    ) -> Result<[StoreApp], StoreError> {
        guard !names.isEmpty else { return .success(apps) }
        var picked: Set<String> = []
        for name in names {
            let exact = apps.filter { $0.isNamed(name) }
            let found = exact.isEmpty && !exactly ? apps.filter { $0.mentions(name) } : exact
            guard !found.isEmpty else { return .failure(unknown(name, among: apps)) }
            picked.formUnion(found.map(\.id))
        }
        return .success(apps.filter { picked.contains($0.id) })
    }

    static func unknown(_ name: String, among apps: [StoreApp]) -> StoreError {
        let known = apps.map { "\($0.name) (\($0.bundleID))" }.joined(separator: ", ")
        return .configuration(
            "no app matches \"\(name)\"; "
                + (known.isEmpty ? "the API key sees no apps" : "the apps are \(known)")
        )
    }
}

extension String {
    /// The same for every spelling in capitals and small letters: `straße` is `STRASSE`, and a
    /// Greek word ends in one kind of sigma.
    fileprivate var caseless: String {
        lowercased().uppercased()
    }
}
