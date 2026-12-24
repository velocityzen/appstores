import FP
import Foundation
import Synchronization

/// A snapshot a watch took, with what changed since the watch began.
public struct WatchedStatus: Sendable, Equatable {
    public let snapshot: StatusSnapshot
    /// Newest first.
    public let changes: [Change]
    /// How many of ``changes``, from the first, are new in this snapshot.
    public let newCount: Int
}

/// The changes a watch keeps on show, which its reader can clear while it watches.
public final class ChangeLog: Sendable {
    /// More would push the apps off the screen.
    static let capacity = 20

    private struct State {
        var known = KnownStatus()
        var changes: [Change] = []
    }

    private let state = Mutex(State())

    public init() {}

    public func clear() {
        state.withLock { $0.changes = [] }
    }

    func record(_ snapshot: StatusSnapshot) -> WatchedStatus {
        state.withLock { state in
            let new = state.known.record(snapshot)
            state.changes = Array((new + state.changes).prefix(Self.capacity))
            return WatchedStatus(
                snapshot: snapshot,
                changes: state.changes,
                newCount: min(new.count, Self.capacity)
            )
        }
    }
}

extension StoreMonitor {
    /// A snapshot each time the sequence is read, the first at once, then with at least
    /// `interval` between the end of one and the start of the next. A failure is an element
    /// rather than the end: the next read tries again. What changed since the first snapshot
    /// is kept in `log`. The sequence finishes when the reading task is cancelled.
    public func watch(
        _ query: StatusQuery,
        every interval: Duration,
        keeping log: ChangeLog = ChangeLog()
    ) -> some AsyncSequence<Result<WatchedStatus, StoreError>, Never> & Sendable {
        withRepeat(interval: interval, from: .finish) {
            await snapshot(query).map(log.record)
        }
    }
}
