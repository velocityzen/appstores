import Foundation

/// `1 crash`, `1,204 downloads`.
func counted(_ count: Decimal, _ singular: String, _ plural: String? = nil) -> String {
    "\(count.formatted()) " + (count == 1 ? singular : plural ?? singular + "s")
}

func counted(_ count: Int, _ singular: String, _ plural: String? = nil) -> String {
    counted(Decimal(count), singular, plural)
}

/// Compact times: `42s`, `5m`, `3h`, `2d`.
enum Elapsed {
    static func format(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        return switch seconds {
            case ..<60: "\(seconds)s"
            case ..<3_600: "\(seconds / 60)m"
            case ..<86_400: "\(seconds / 3_600)h"
            default: "\(seconds / 86_400)d"
        }
    }

    static func since(_ date: Date, _ now: Date) -> String {
        "\(format(now.timeIntervalSince(date))) ago"
    }
}

extension String {
    /// Text from a person on one line, without control characters, which could move the
    /// cursor or change colors, cut to `limit` characters.
    func singleLine(limit: Int? = nil) -> String {
        let clean = printable.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let limit, clean.count > limit else { return clean }
        return limit > 0 ? clean.prefix(limit - 1) + "…" : ""
    }

    /// The text without control characters other than tabs and line breaks, of which every
    /// kind becomes a line feed.
    public var printable: String {
        // An array first: a text that grows by each character is copied each time.
        let scalars = flatMap { character -> [Unicode.Scalar] in
            switch character {
                case "\r\n", "\r", "\u{0B}", "\u{0C}", "\u{85}": ["\n"]
                default:
                    character.unicodeScalars.filter { scalar in
                        scalar == "\n" || scalar == "\t"
                            || scalar.properties.generalCategory != .control
                    }
            }
        }
        return String(UnicodeScalarView(scalars))
    }

    func padded(to width: Int) -> String {
        self + String(repeating: " ", count: max(0, width - count))
    }

    func leftPadded(to width: Int) -> String {
        String(repeating: " ", count: max(0, width - count)) + self
    }

    func trimmingTrailingSpaces() -> String {
        String(reversed().drop { $0 == " " }.reversed())
    }
}

/// Lines of columns, each as wide as its widest value.
enum Columns {
    enum Alignment {
        case left
        case right
    }

    static func lines(_ rows: [[String]], _ alignments: [Alignment]) -> [String] {
        let widths = alignments.indices.map { column in
            rows.map { $0.indices.contains(column) ? $0[column].count : 0 }.max() ?? 0
        }
        return rows.map { row in
            zip(row, zip(widths, alignments)).map { value, format in
                format.1 == .left ? value.padded(to: format.0) : value.leftPadded(to: format.0)
            }
            .joined(separator: "  ")
            .trimmingTrailingSpaces()
        }
    }
}
