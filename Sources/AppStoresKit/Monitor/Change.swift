import Foundation

/// Something that happened to an app between two snapshots.
public struct Change: Sendable, Hashable {
    public enum Event: Sendable, Hashable {
        /// A version moved to another state, or appeared in one when `from` is nil.
        case version(AppVersion, from: VersionState?)
        /// A build was uploaded, or got through processing.
        case build(Build)
        case crash(TestFlightCrash)
        case review(Review)
    }

    public let app: StoreApp
    public let event: Event
    /// When it was noticed.
    public let seenAt: Date
}

/// What a watch knows of each app, so it can tell what is new.
///
/// Each part is compared with the last time it could be read, so a refresh that failed halfway
/// hides nothing: what happened meanwhile shows once the part can be read again. The first
/// reading of a part is where it starts from, and gives no changes.
struct KnownStatus: Sendable {
    private struct App: Sendable {
        /// The state of each version by ID. Ones that left the list stay known.
        var versions: [String: VersionState]?
        var builds: [String: Build.Processing?]?
        var crashes: Set<String>?
        var reviews: Set<String>?
    }

    private var apps: [String: App] = [:]

    /// Takes in a snapshot and gives what is new in it, app by app.
    mutating func record(_ snapshot: StatusSnapshot) -> [Change] {
        snapshot.apps.flatMap { status in
            events(status).map { Change(app: status.app, event: $0, seenAt: snapshot.fetchedAt) }
        }
    }

    private mutating func events(_ status: AppStatus) -> [Change.Event] {
        var known = apps[status.app.id] ?? App()
        defer { apps[status.app.id] = known }
        return Self.versions(status.versions.value, &known.versions)
            + Self.builds(status.builds.value, &known.builds)
            + Self.new(status.testFlightCrashes.value, &known.crashes, id: \.id).map(
                Change.Event.crash
            )
            + Self.new(status.reviews.value, &known.reviews, id: \.id).map(Change.Event.review)
    }

    private static func versions(
        _ versions: [AppVersion]?,
        _ known: inout [String: VersionState]?
    ) -> [Change.Event] {
        guard let versions else { return [] }
        let before = known
        let states = Dictionary(versions.map { ($0.id, $0.state) }, uniquingKeysWith: { a, _ in a })
        known = (before ?? [:]).merging(states) { _, new in new }
        guard let before else { return [] }
        return versions.filter { before[$0.id] != $0.state }
            .map { .version($0, from: before[$0.id]) }
    }

    private static func builds(
        _ builds: [Build]?,
        _ known: inout [String: Build.Processing?]?
    ) -> [Change.Event] {
        guard let builds else { return [] }
        let before = known
        let states = Dictionary(
            builds.map { ($0.id, $0.processing) },
            uniquingKeysWith: { a, _ in a }
        )
        known = (before ?? [:]).merging(states) { _, new in new }
        guard let before else { return [] }
        return builds.filter { before[$0.id] != .some($0.processing) }.map { .build($0) }
    }

    /// The items whose ID was never seen before.
    private static func new<Item>(
        _ items: [Item]?,
        _ known: inout Set<String>?,
        id: KeyPath<Item, String>
    ) -> [Item] {
        guard let items else { return [] }
        let before = known
        known = (before ?? []).union(items.map { $0[keyPath: id] })
        guard let before else { return [] }
        return items.filter { !before.contains($0[keyPath: id]) }
    }
}
