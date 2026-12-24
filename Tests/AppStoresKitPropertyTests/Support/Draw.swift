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

    static let counts: Gen<Int> = .oneOf(
        .element(of: [0, 1, 5, Int(Int32.max)]),
        .int(in: 0...1_000_000)
    )

    /// Text a report's cell can hold: anything but the tab and the line breaks that end cells
    /// and lines. Other characters that break lines on a screen are part of the text.
    static let cells: Gen<String> = Gen<String>.oneOf(
        .element(of: [
            "", "2.4", "iPhone", "Acme, Inc.", "say \"hi\"", "\"", "a\u{2028}b", "a\u{0B}b",
        ]),
        .string(of: .characters("aZ09 ,.;\"'-é\u{85}\u{2028}\u{0C}"), count: 0...8),
        .string(count: 0...6)
    )
    .map { text in
        text.filter { !$0.unicodeScalars.contains { "\t\n\r".unicodeScalars.contains($0) } }
            .trimmingCharacters(in: .whitespaces)
    }

    /// The numbers of `0..<count` in a drawn order.
    static func order(_ count: Int) -> Gen<[Int]> {
        Gen { tc in
            var left = Array(0..<count)
            return try (0..<count).map { _ in
                left.remove(at: try tc.draw(.int(in: 0..<left.count)))
            }
        }
    }

    static let whole: Gen<Decimal> = Gen<Int>.oneOf(
        .element(of: [0, 1, -1]),
        .int(in: -50...1_000),
        .int(in: -1_000_000...1_000_000_000)
    )
    .map { Decimal($0) }

    static let cents: Gen<Decimal> = Gen<Int>.oneOf(.just(0), .int(in: -10_000...1_000_000))
        .map { Decimal($0) / 100 }

    /// Apple's product types, bundles, and one it may add.
    static let productTypes = [
        "1", "1F", "1T", "1E", "1EP", "1EU", "F1", "3", "3F", "3T", "F3", "7", "7F", "7T", "F7",
        "IA1", "IA1-M", "IA9", "IA9-M", "IAY", "IAY-M", "FI1", "IA3", "1-B", "F1-B", "NEW",
    ]
}

extension StoreApp {
    static let acorn = StoreApp(
        id: "111",
        name: "Acorn",
        bundleID: "com.example.acorn",
        sku: "ACORN"
    )
}

extension Date {
    /// 2026-12-24 20:00 GMT, noon in California.
    static let noon = Date(timeIntervalSince1970: 1_798_142_400)
}
