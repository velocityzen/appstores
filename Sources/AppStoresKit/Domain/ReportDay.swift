import Foundation

/// A calendar day in a report: `2026-12-24`, with no time zone of its own.
public struct ReportDay: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    /// Days since 1970-01-01.
    let number: Int

    init(number: Int) {
        self.number = number
    }

    /// The day it is at `date` in `timeZone`.
    public init(_ date: Date, in timeZone: TimeZone) {
        let seconds = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        self.init(number: Int((seconds / 86_400).rounded(.down)))
    }

    /// Reads `2026-12-24`, as analytics reports write days, or `12/24/2026`, as sales reports
    /// do; nil for anything else, or a day that does not exist.
    public init?(_ text: some StringProtocol) {
        if let match = String(text).wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/) {
            self.init(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        } else if let match = String(text).wholeMatch(of: /(\d{2})\/(\d{2})\/(\d{4})/) {
            self.init(year: Int(match.3), month: Int(match.1), day: Int(match.2))
        } else {
            return nil
        }
    }

    private init?(year: Int?, month: Int?, day: Int?) {
        let parts = DateComponents(year: year, month: month, day: day)
        guard let date = Self.calendar.date(from: parts),
            Self.calendar.dateComponents([.year, .month, .day], from: date) == parts
        else { return nil }
        self.init(number: Int((date.timeIntervalSince1970 / 86_400).rounded(.down)))
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Sales reports split days at midnight Pacific Time.
    public static let salesTimeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt

    /// Midnight GMT at the start of the day, for formatting in GMT.
    var date: Date {
        Date(timeIntervalSince1970: Double(number) * 86_400)
    }

    public func adding(days: Int) -> ReportDay {
        ReportDay(number: number + days)
    }

    /// The `count` days that end with this one, oldest first.
    public func last(_ count: Int) -> [ReportDay] {
        (0..<max(0, count)).reversed().map { adding(days: -$0) }
    }

    public static func < (lhs: ReportDay, rhs: ReportDay) -> Bool {
        lhs.number < rhs.number
    }

    /// `2026-12-24`
    public var description: String {
        date.formatted(.iso8601.year().month().day())
    }

    /// `Dec 24`
    public var short: String {
        date.formatted(
            Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()
        )
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let day = ReportDay(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not a day: \(raw)"
            )
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
