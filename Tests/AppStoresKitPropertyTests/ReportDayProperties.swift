import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Day properties", .hegel)
struct ReportDayProperties {
    /// A day reads back from its text, and from the way sales reports write it.
    @Test(.hegel(testCases: 500))
    func readsBack() throws {
        try property(reaching: ["a leap day"]) { tc in
            let day = try #draw(Draw.days, from: tc)
            let text = day.description
            if text.hasSuffix("-02-29") { try tc.event("a leap day") }
            #expect(ReportDay(text) == day, "from \(text)")
            let parts = text.split(separator: "-")
            try #require(parts.count == 3)
            #expect(ReportDay("\(parts[1])/\(parts[2])/\(parts[0])") == day, "as sales reports do")
        }
    }

    /// Days are in the same order as their text, which is how Apple's dates sort.
    @Test(.hegel(testCases: 500))
    func ordered() throws {
        try property { tc in
            let first = try #draw(Draw.days, from: tc)
            let second = try #draw(Draw.days, from: tc)
            #expect((first < second) == (first.description < second.description))
        }
    }

    /// The last days before a day follow one another, and end with it.
    @Test
    func last() throws {
        try property(reaching: ["over the end of a year"]) { tc in
            let day = try #draw(Draw.days, from: tc)
            let count = try #draw(
                .oneOf(.element(of: [0, 1, 7, 90, 181]), .int(in: 0...200)),
                from: tc
            )
            let days = day.last(count)
            #expect(days.count == count)
            #expect(days.last == (count == 0 ? nil : day))
            #expect(zip(days, days.dropFirst()).allSatisfy { $0.adding(days: 1) == $1 })
            if Set(days.map { $0.description.prefix(4) }).count > 1 {
                try tc.event("over the end of a year")
            }
        }
    }
}
