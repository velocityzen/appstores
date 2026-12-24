import Foundation

extension StatusSnapshot {
    /// Versions Apple refused, or approved and left for the developer to release.
    public var versionsThatNeedDeveloper: [(app: StoreApp, version: AppVersion)] {
        apps.flatMap { status in
            (status.versions.value ?? [])
                .filter { $0.state.stage == .refused || $0.state == .pendingRelease }
                .map { (app: status.app, version: $0) }
        }
    }

    public var needsDeveloper: Bool {
        !versionsThatNeedDeveloper.isEmpty
    }

    /// `Wool iOS 2.5 is rejected`, or `3 apps · 1,204 downloads · 42 crashes`. What could not be
    /// read is left out.
    public var summary: String {
        guard versionsThatNeedDeveloper.isEmpty else {
            return
                versionsThatNeedDeveloper
                .map {
                    "\($0.app.name) \($0.version.platform.name) \($0.version.number) is \($0.version.state.phrase)"
                }
                .joined(separator: " · ")
        }
        let sales = apps.compactMap(\.sales.value)
        let crashes = apps.flatMap { status in
            [status.storeCrashes.value?.total, status.testFlightCrashes.value?.count]
                .compactMap(\.self)
        }
        return [
            counted(apps.count, "app"),
            sales.isEmpty
                ? nil : counted(sales.map(\.total.downloads).reduce(0, +), "download"),
            crashes.isEmpty ? nil : counted(crashes.reduce(0, +), "crash", "crashes"),
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
    }
}

extension WatchedStatus {
    /// The same snapshot with no changes on show.
    public var withoutChanges: WatchedStatus {
        WatchedStatus(snapshot: snapshot, changes: [], newCount: 0)
    }
}
