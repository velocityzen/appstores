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

    /// Text reads as a day only when it is one in full: two digits for the month and the day,
    /// four for the year, and a day that the month has.
    @Test(.hegel(testCases: 1_000))
    func readsOnlyDays() throws {
        try property(reaching: ["a day", "no such day", "text around it"]) { tc in
            let year = try #draw(.element(of: [1_900, 2_000, 2_024, 2_026, 2_100]), from: tc)
            let month = try #draw(.int(in: 0...13), from: tc)
            let day = try #draw(
                .oneOf(.element(of: [0, 1, 28, 29, 30, 31, 32]), .int(in: 1...28)),
                from: tc
            )
            let around = try #draw(.element(of: ["", "", " ", "0", "-", "T00:00", "\n"]), from: tc)
            let isSales = try #draw(.bool(), from: tc)
            func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
            let text =
                isSales ? "\(two(month))/\(two(day))/\(year)" : "\(year)-\(two(month))-\(two(day))"
            let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            let lengths = [31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            let exists =
                (1...12).contains(month) && day >= 1 && day <= lengths[max(1, min(month, 12)) - 1]

            #expect((ReportDay(text) != nil) == exists, "\(text)")
            try tc.event(exists ? "a day" : "no such day")
            if !around.isEmpty {
                try tc.event("text around it")
                #expect(ReportDay(text + around) == nil, "text after it")
                #expect(ReportDay(around + text) == nil, "text before it")
            }
        }
    }

    /// The day at a time is the one a calendar of that time zone shows.
    @Test(.hegel(testCases: 500))
    func timeZones() throws {
        try property(reaching: ["another day than in Greenwich"]) { tc in
            let seconds = try #draw(.double(in: 0...4_102_444_800), from: tc)
            let name = try #draw(
                .element(of: [
                    "America/Los_Angeles", "Pacific/Kiritimati", "Asia/Kolkata",
                    "Pacific/Pago_Pago", "UTC",
                ]),
                from: tc
            )
            let zone = try #require(TimeZone(identifier: name))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let date = Date(timeIntervalSince1970: seconds)
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let day = ReportDay(date, in: zone)
            #expect(
                day.description.split(separator: "-").map { Int($0) } == [
                    parts.year, parts.month, parts.day,
                ]
            )
            if day != ReportDay(date, in: .gmt) { try tc.event("another day than in Greenwich") }
        }
    }
}
