import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Rendering properties", .hegel)
struct RenderProperties {
    static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control
    }

    /// Text from a person is one line that the terminal only shows, within its limit.
    @Test(.hegel(testCases: 500))
    func singleLine() throws {
        try property(reaching: ["had control characters", "was cut"]) { tc in
            let text = try #draw(Draw.peopleText, from: tc)
            let limit = try #draw(.optional(.int(in: 1...20)), from: tc)
            let line = text.singleLine(limit: limit)
            let controls = line.unicodeScalars.filter(Self.isControl)
            #expect(controls.isEmpty, "nothing to act on")
            let lineBreaks = line.filter(\.isNewline)
            #expect(lineBreaks.isEmpty, "one line")
            if let limit { #expect(line.count <= limit, "at most \(limit) characters") }
            if text.unicodeScalars.contains(where: Self.isControl) {
                try tc.event("had control characters")
            }
            if line != text.singleLine() { try tc.event("was cut") }
        }
    }

    /// Text on several lines keeps its line breaks and tabs, and every other character that is
    /// not a control character.
    @Test(.hegel(testCases: 500))
    func printable() throws {
        try property { tc in
            let text = try #draw(Draw.peopleText, from: tc)
            let kept = Array(text.printable.unicodeScalars)
            let expected = text.unicodeScalars.filter {
                !Self.isControl($0) || $0 == "\n" || $0 == "\t"
            }
            #expect(kept == Array(expected))
        }
    }

    /// Bars are as many as the values and in their order: a larger value never has a lower bar,
    /// the largest has the highest, and only zero and below have the lowest.
    @Test(.hegel(testCases: 500))
    func sparkline() throws {
        try property(reaching: ["a refund day", "a tiny share"]) { tc in
            let values = try #draw(
                .array(
                    of: .oneOf(
                        .element(of: [0, 1, -3, 1e-9, 1e12]),
                        .double(in: -10...1_000)
                    ),
                    count: 0...14
                ),
                from: tc
            )
            let heights = try Sparkline.draw(values).map { bar in
                try #require(Sparkline.bars.firstIndex(of: bar))
            }
            try #require(heights.count == values.count)
            for (value, height) in zip(values, heights) {
                #expect((height == 0) == (value <= 0), "only zero and below are lowest")
                if value < 0 { try tc.event("a refund day") }
                if value > 0, height == 1 { try tc.event("a tiny share") }
            }
            let sorted = zip(values, heights).sorted { $0.0 < $1.0 }.map(\.1)
            #expect(sorted == sorted.sorted(), "in the order of the values")
            if let top = values.max(), top > 0 {
                #expect(heights.max() == Sparkline.bars.count - 1, "the largest is highest")
            }
        }
    }
}
