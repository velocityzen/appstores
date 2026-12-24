import AppStoresKit
import FP
import Foundation
import ProcessSignals

/// One `appstores status`: a check, or a watch, shown on screen and reported to the terminal.
struct StatusSession: Sendable {
    let settings: Settings
    let json: Bool
    let status: TerminalStatus

    /// Takes one snapshot and prints it.
    func check() async -> Ending {
        status.send(.checking)
        let result = await settings.monitor.snapshot(settings.query)
        status.send(.checked(result))
        return .finished(
            result.flatMap { json ? $0.json() : .success(settings.report.render($0)) }
                .map { print($0) }
        )
    }

    /// Redraws the screen with a new snapshot, the interval after the last one finished, until
    /// cancelled or `q`. A failed refresh, such as while offline, leaves the last snapshot on
    /// screen with the failure beneath it. `r` drops the changes on show, with no request.
    func watch() async -> Ending {
        let log = ChangeLog()
        let screen = WatchScreen(style: TerminalStyle(isColored: settings.colored))
        var shown = WatchScreen.Content()
        let continues = await processSignals([SIGCONT])

        await Keyboard.reading { keyboard in
            let hint = keyboard.map { _ in screen.hint(WatchKey.allCases) }
            await watching(
                settings.monitor.watch(
                    settings.query,
                    every: .seconds(settings.interval),
                    keeping: log
                ),
                typed: keyboard?.bytes,
                keys: Set(WatchKey.allCases),
                continues: continues
            ) { event in
                switch event {
                    case .refreshed(let result):
                        shown.take(result, at: Date())
                        status.send(.watching(result))
                    case .pressed(.clearChanges):
                        log.clear()
                        shown.clearChanges()
                    case .pressed(.quit):
                        return false
                    case .continued:
                        // The shell can have put the terminal back the way it likes.
                        keyboard?.takeKeys()
                }
                screen.render(shown, at: Date()).map { Screen.redraw($0, hint: hint) }
                return true
            }
        }
        status.send(.stopped)
        return .finished(.success(()))
    }
}

/// Turns what a watch has to show into a screen.
struct WatchScreen: Sendable {
    /// The last snapshot that could be taken, and what went wrong since.
    struct Content: Sendable {
        var watched: WatchedStatus?
        var failure: (error: StoreError, at: Date)?

        mutating func take(_ result: Result<WatchedStatus, StoreError>, at now: Date) {
            switch result {
                case .success(let watched):
                    self.watched = watched
                    failure = nil
                case .failure(let error):
                    failure = (error, now)
            }
        }

        mutating func clearChanges() {
            watched = watched?.withoutChanges
        }
    }

    let style: TerminalStyle

    /// Nil before there is anything to show.
    func render(_ content: Content, at now: Date) -> String? {
        let report = TextReport(style: style, now: now)
        switch (content.watched, content.failure) {
            case (let watched?, let failure?):
                return report.render(watched, refreshFailed: failure.error, lastAttempt: failure.at)
            case (let watched?, nil):
                return report.render(watched)
            case (nil, let failure?):
                let time = failure.at.formatted(date: .omitted, time: .standard)
                return
                    "\(failure.error.localizedDescription)\n\nRetrying… (last attempt \(time))"
            case (nil, nil):
                return nil
        }
    }

    /// `r clear changes · q quit`, for the keys a watch reacts to.
    func hint(_ keys: [WatchKey]) -> String {
        style.dim(keys.map(\.hint).joined(separator: " · "))
    }
}
