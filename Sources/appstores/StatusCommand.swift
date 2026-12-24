import AppStoresKit
import ArgumentParser
import FP
import Foundation
import ProcessSignals

struct StatusCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show each app's releases, downloads, crashes and reviews at a glance."
    )

    @OptionGroup var query: QueryOptions

    @Flag(name: .shortAndLong, help: "Refresh until interrupted, and list what changes.")
    var watch = false

    @Option(
        name: .shortAndLong,
        help: "Seconds between refreshes with --watch, 60–86400. (default: 300)"
    )
    var interval: Int?

    @Flag(
        inversion: .prefixedNo,
        help:
            "Report status to the terminal with the Program Status Protocol (OSC 7501). (default: --program-status)"
    )
    var programStatus: Bool?

    @OptionGroup var connection: ConnectionOptions

    func validate() throws {
        if let interval, !(60...86_400).contains(interval) {
            throw ValidationError("--interval must be between 60 and 86400 seconds.")
        }
        guard !(query.json && watch) else {
            throw ValidationError("--json and --watch cannot be combined.")
        }
    }

    func run() async throws {
        var overrides = query.overrides(connection)
        overrides.interval = interval
        overrides.programStatus = programStatus
        let settings = try await Settings.load(overrides, configFile: connection.configFile).get()
        let session = StatusSession(
            settings: settings,
            json: query.json,
            status: TerminalStatus(enabled: settings.reportsProgramStatus)
        )
        let watches = watch
        let signals = await processSignals([SIGINT, SIGTERM])

        // Whichever ends first: the session, or a signal. `withAny` cancels the other and
        // returns once it stops, so the session cleans up after a signal. A signal stream that
        // ends without a signal fails, and a failure never wins.
        let ending = await withAny(
            await .success(watches ? session.watch() : session.check()),
            await Result.fromOptional(signals.first { _ in true }, error: NoSignal())
                .map { Ending.interrupted(signal: $0) }
        )
        // Only the signals can fail, so the session always gives a value.
        switch ending.getOrElse({ _ in .finished(.success(())) }) {
            case .finished(let result):
                try result.get()
            case .interrupted(let signal):
                session.status.send(.stopped)
                throw ExitCode(128 + signal)
        }
    }
}

/// How a command ended: on its own, or stopped by the user.
enum Ending: Sendable {
    case finished(Result<Void, StoreError>)
    case interrupted(signal: Int32)
}

/// The signals stream ended without a signal: it was cancelled, or could not subscribe.
private struct NoSignal: Error {}
