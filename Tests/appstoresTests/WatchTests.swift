import FP
import Foundation
import OSC
import Testing

@testable import AppStoresKit
@testable import appstores

@Suite("Watch screen")
struct WatchScreenTests {
    static func snapshot(_ state: VersionState = .live) -> StatusSnapshot {
        let version = AppVersion(id: "v", platform: .iOS, number: "2.5", state: state)
        let app = StoreApp(id: "111", name: "Wool", bundleID: "com.example.wool", sku: "WOOL")
        return StatusSnapshot(
            apps: [
                AppStatus(
                    app: app,
                    versions: Reading(.success([version])),
                    builds: Reading(.success([])),
                    sales: Reading(.failure(.notSetUp("no vendor number"))),
                    storeCrashes: Reading(.failure(.notSetUp("off"))),
                    testFlightCrashes: Reading(.success([])),
                    reviews: Reading(.success([]))
                )
            ],
            days: 7,
            quota: nil,
            fetchedAt: Date(timeIntervalSince1970: 1_798_142_400)
        )
    }

    /// A watch that saw version 2.5 get refused.
    static var watched: WatchedStatus {
        let log = ChangeLog()
        _ = log.record(snapshot())
        return log.record(snapshot(.rejected))
    }

    let screen = WatchScreen(style: .plain)

    @Test("the screen is empty at first, then shows a failure, then the apps")
    func content() throws {
        var content = WatchScreen.Content()
        #expect(screen.render(content, at: Date()) == nil)
        content.take(.failure(.rateLimited), at: Date())
        #expect(try #require(screen.render(content, at: Date())).contains("Retrying…"))
        content.take(.success(Self.watched), at: Date())
        let text = try #require(screen.render(content, at: Date()))
        #expect(text.contains("Wool") && !text.contains("etrying"))
    }

    @Test("a failed refresh leaves the apps on screen, and clearing drops the changes")
    func failureAndClear() throws {
        var content = WatchScreen.Content()
        content.take(.success(Self.watched), at: Date())
        content.take(.failure(.rateLimited), at: Date())
        let failed = try #require(screen.render(content, at: Date()))
        #expect(failed.contains("Wool") && failed.contains("retrying"))
        #expect(failed.contains("New since"))
        content.clearChanges()
        #expect(try #require(screen.render(content, at: Date())).contains("New since") == false)
    }

    @Test("the keys work in either case, and other bytes do nothing")
    func keys() {
        #expect("rRqQ".utf8.map(WatchKey.init) == [.clearChanges, .clearChanges, .quit, .quit])
        #expect((UInt8.min...UInt8.max).compactMap(WatchKey.init).count == 4)
        #expect(screen.hint(WatchKey.allCases) == "r clear changes · q quit")
    }

    @Test("refreshes and keys are handled until one ends the watch", .timeLimit(.minutes(1)))
    func events() async {
        let (refreshes, refresh) = AsyncStream.makeStream(of: Result<Int, StoreError>.self)
        let (typed, type) = AsyncStream.makeStream(of: UInt8.self)
        refresh.yield(.success(1))
        var log: [String] = []
        await watching(refreshes, typed: typed, keys: Set(WatchKey.allCases)) { event in
            switch event {
                case .refreshed(let result):
                    log.append("refreshed \(result.getOrElse(0))")
                    for byte in "xrq".utf8 { type.yield(byte) }
                case .pressed(let key):
                    log.append("\(key)")
                    return key != .quit
                case .continued:
                    log.append("continued")
            }
            return true
        }
        #expect(log == ["refreshed 1", "clearChanges", "quit"])
    }

    @Test("the terminal hears that a watch waits for the developer when a version is refused")
    func programStatus() {
        guard case .blocked = StatusReport.watching(.success(Self.watched)).state else {
            Issue.record("not blocked")
            return
        }
        guard
            case .idle = StatusReport.watching(
                .success(Self.watched.with(Self.snapshot()))
            ).state
        else {
            Issue.record("not idle")
            return
        }
        guard case .error = StatusReport.checked(.failure(.rateLimited)).state else {
            Issue.record("not an error")
            return
        }
    }
}

extension WatchedStatus {
    func with(_ snapshot: StatusSnapshot) -> WatchedStatus {
        WatchedStatus(snapshot: snapshot, changes: changes, newCount: newCount)
    }
}
