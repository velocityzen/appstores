import Foundation
import HegelTesting

@testable import AppStoresKit

/// Generators the property suites share.
enum Draw {
    /// Any day of the Gregorian calendar, which began in October 1582, with four digits to its
    /// year: Apple's reports have no others. Leap days and the ends of years come often.
    static let days: Gen<ReportDay> = Gen<Int>.oneOf(
        .element(of: edges.compactMap { ReportDay($0)?.number }),
        .int(in: 18_262...25_566),
        .int(in: -141_349...2_932_896)
    )
    .map { ReportDay(number: $0) }

    static let edges = [
        "2024-02-29", "2024-03-01", "2000-02-29", "2100-02-28", "2100-03-01", "2026-12-31",
        "2027-01-01", "1970-01-01", "1969-12-31",
    ]

    /// Text as people write it, with what a terminal would act on mixed in.
    static let peopleText: Gen<String> = .oneOf(
        .string(
            of: .characters("ab \u{1B}[2J\n\r\t\u{7}\u{9B}\u{85}\u{2028}\u{0}é👩‍👩‍👧"),
            count: 0...30
        ),
        .string(count: 0...20)
    )

    static let counts: Gen<Int> = .oneOf(.element(of: [0, 1, 5]), .int(in: 0...1_000_000))
}
