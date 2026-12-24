import FP
import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

@Suite("Gzip properties", .hegel)
struct GzipProperties {
    static let text = Data("hello\n".utf8)
    /// `printf 'hello\n' | gzip -n`
    static let packed = Data(base64Encoded: "H4sIAAAAAAAAA8tIzcnJ5wIAIDA6NgYAAAA=") ?? Data()

    /// A report damaged on its way never reads as another report: one changed byte or a cut
    /// gives a failure or the same text. Without gzip's first two bytes it is taken as plain.
    @Test(.hegel(testCases: 500))
    func damage() throws {
        try property(reaching: ["failed", "harmless", "plain"]) { tc in
            var data = Self.packed
            let index = try #draw(.int(in: 0..<data.count), from: tc)
            if try #draw(.bool(), from: tc) {
                data = data.prefix(index)
            } else {
                data[index] ^= try tc.draw(.integer(in: UInt8(1)...UInt8.max), named: "flip")
            }
            let isPlain = !data.starts(with: [0x1F, 0x8B])
            switch Gzip.unpacked(data) {
                case .failure: try tc.event("failed")
                case .success(let unpacked):
                    try tc.event(isPlain ? "plain" : "harmless")
                    #expect(unpacked == (isPlain ? data : Self.text))
            }
        }
    }
}
