/// Colors text with ANSI escape codes, or leaves it plain.
public struct TerminalStyle: Sendable, Equatable {
    public let isColored: Bool

    public init(isColored: Bool) {
        self.isColored = isColored
    }

    public static let plain = TerminalStyle(isColored: false)
    public static let colored = TerminalStyle(isColored: true)

    /// Faint text, for what is there to help rather than to read.
    public func dim(_ text: String) -> String {
        paint(text, .dim)
    }

    func paint(_ text: String, _ color: ANSIColor) -> String {
        isColored && !text.isEmpty ? "\u{1B}[\(color.rawValue)m\(text)\u{1B}[0m" : text
    }
}

enum ANSIColor: String, Sendable {
    case bold = "1"
    case dim = "2"
    case red = "31"
    case green = "32"
    case yellow = "33"
    case blue = "34"
    case magenta = "35"
    case cyan = "36"
}

/// The symbol and color for a state, so a glance down the left edge tells the story.
struct Mark: Sendable, Equatable {
    let symbol: String
    let color: ANSIColor

    static let fine = Mark(symbol: "✓", color: .green)
    static let bad = Mark(symbol: "✗", color: .red)
    static let busy = Mark(symbol: "●", color: .yellow)
    static let yours = Mark(symbol: "◇", color: .magenta)
    static let quiet = Mark(symbol: "–", color: .dim)
    static let build = Mark(symbol: "↑", color: .blue)
    static let downloads = Mark(symbol: "↓", color: .cyan)
    static let review = Mark(symbol: "★", color: .yellow)
    static let warning = Mark(symbol: "⚠", color: .yellow)

    static func of(_ state: VersionState) -> Mark {
        switch state.stage {
            case .live: fine
            case .underway: busy
            case .refused: bad
            case .withDeveloper: yours
            case .past, .unknown: quiet
        }
    }

    static func of(_ build: Build) -> Mark {
        switch build.processing {
            case .failed, .invalid: bad
            case .processing: busy
            case .valid, nil: Mark.build
        }
    }
}
