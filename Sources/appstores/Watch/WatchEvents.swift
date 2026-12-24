import AppStoresKit

/// A key that does something while watching.
enum WatchKey: Sendable, Equatable, CaseIterable {
    /// `r`: forget the changes on show.
    case clearChanges
    /// `q`: stop watching, as Ctrl-C does.
    case quit

    /// The key for a byte typed, either case, or nil for one that does nothing.
    init?(_ byte: UInt8) {
        switch byte {
            case UInt8(ascii: "r"), UInt8(ascii: "R"): self = .clearChanges
            case UInt8(ascii: "q"), UInt8(ascii: "Q"): self = .quit
            default: return nil
        }
    }

    /// `r clear changes`, for the line of keys under a watch.
    var hint: String {
        switch self {
            case .clearChanges: "r clear changes"
            case .quit: "q quit"
        }
    }
}

/// What a watch reacts to: a refresh, a key, or going on after being stopped (Ctrl-Z, then
/// `fg`).
enum WatchEvent<Snapshot: Sendable>: Sendable {
    case refreshed(Result<Snapshot, StoreError>)
    case pressed(WatchKey)
    case continued
}

/// Hands each refresh, each of `keys` in the bytes `typed`, and each signal in `continues`, to
/// `handle`, in the order they come, until `handle` returns false or the task is cancelled.
/// Then stops them all, and returns once they have stopped.
func watching<Snapshot: Sendable>(
    _ refreshes: some AsyncSequence<Result<Snapshot, StoreError>, Never> & Sendable,
    typed: AsyncStream<UInt8>?,
    keys: Set<WatchKey>,
    continues: AsyncStream<Int32>? = nil,
    _ handle: (WatchEvent<Snapshot>) async -> Bool
) async {
    let (events, continuation) = AsyncStream.makeStream(of: WatchEvent<Snapshot>.self)
    await withDiscardingTaskGroup { group in
        group.addTask {
            for await result in refreshes {
                continuation.yield(.refreshed(result))
            }
        }
        if let typed {
            group.addTask {
                for await byte in typed {
                    if let key = WatchKey(byte), keys.contains(key) {
                        continuation.yield(.pressed(key))
                    }
                }
            }
        }
        if let continues {
            group.addTask {
                for await _ in continues {
                    continuation.yield(.continued)
                }
            }
        }
        for await event in events {
            guard await handle(event) else { break }
        }
        group.cancelAll()
    }
}
