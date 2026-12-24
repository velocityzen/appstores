import AppStoresKit
import FP
import OSC

/// Sends reports to the controlling terminal, when that is turned on. Reporting is
/// best-effort: without a terminal, or with one that does not know the protocol, nothing
/// shows and nothing fails.
struct TerminalStatus: Sendable {
    let reporter: ProgramStatusReporter?

    init(enabled: Bool, reporter: ProgramStatusReporter = ProgramStatusReporter(app: "appstores")) {
        self.reporter = enabled ? reporter : nil
    }

    func send(_ report: StatusReport) {
        reporter?.send(report)
    }
}

/// What `appstores` tells the terminal through the Program Status Protocol (OSC 7501).
extension StatusReport {
    static let checking = StatusReport.working("Checking App Store Connect")
    static let stopped = StatusReport.idle("Stopped")

    /// When a one-off check ends.
    static func checked(_ result: Result<StatusSnapshot, StoreError>) -> StatusReport {
        result.match({ .done(StatusText.singleLine($0.summary)) }, failed)
    }

    /// While watching: blocked while a version waits for the developer to act, idle otherwise.
    static func watching(_ result: Result<WatchedStatus, StoreError>) -> StatusReport {
        result.match(
            { watched in
                let text = StatusText.singleLine(watched.snapshot.summary)
                return watched.snapshot.needsDeveloper
                    ? .blocked(text, kind: .permission) : .idle(text)
            },
            failed
        )
    }

    static func failed(_ error: StoreError) -> StatusReport {
        .error(StatusText.singleLine(String(error.localizedDescription.prefix(500))))
    }
}
