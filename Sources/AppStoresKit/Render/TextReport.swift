import Foundation

/// Renders what was read for the terminal.
public struct TextReport: Sendable {
    public let style: TerminalStyle
    public let now: Date

    public init(style: TerminalStyle = .plain, now: Date = Date()) {
        self.style = style
        self.now = now
    }

    func mark(_ mark: Mark) -> String {
        style.paint(mark.symbol, mark.color)
    }

    /// `  ✓ text`
    func line(_ mark: Mark, _ text: String) -> String {
        "  \(self.mark(mark)) \(text)"
    }

    /// `Wool  com.example.wool`, after a blank line.
    func heading(_ app: StoreApp) -> [String] {
        [
            "",
            style.paint(app.name.singleLine(), .bold) + "  " + style.dim(app.bundleID.singleLine()),
        ]
    }

    /// A part that could not be read: faint when it only needs turning on.
    func unavailable(_ what: String, _ error: StoreError) -> String {
        if case .notSetUp(let action) = error {
            return line(.quiet, style.dim(action.singleLine()))
        }
        return line(.warning, "\(what): \(error.localizedDescription.singleLine(limit: 300))")
    }

    /// `last 7 days`, `last day`
    static func period(_ days: Int) -> String {
        days == 1 ? "last day" : "last \(days) days"
    }

    /// `$412.10, €88.20`, largest amounts first; empty without proceeds.
    static func money(_ proceeds: [String: Decimal]) -> String {
        proceeds.filter { $0.value != 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { $0.value.formatted(.currency(code: $0.key)).singleLine() }
            .joined(separator: ", ")
    }

    static func stars(_ rating: Int) -> String {
        let full = min(max(rating, 0), 5)
        return String(repeating: "★", count: full) + String(repeating: "☆", count: 5 - full)
    }

    func ago(_ date: Date) -> String {
        Elapsed.since(date, now)
    }
}
