import CZlib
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

    /// Data packed by zlib, whose level 0 only wraps it.
    static func pack(_ data: [UInt8], level: Int) throws -> Data {
        var stream = z_stream()
        let version = Int32(MemoryLayout<z_stream>.size)
        // 16 more than the largest window has zlib write a gzip header.
        try #require(
            deflateInit2_(
                &stream,
                Int32(level),
                Z_DEFLATED,
                15 + 16,
                8,
                Z_DEFAULT_STRATEGY,
                ZLIB_VERSION,
                version
            ) == Z_OK
        )
        defer { deflateEnd(&stream) }
        var data = data
        var packed = [UInt8](repeating: 0, count: Int(deflateBound(&stream, UInt(data.count))) + 32)
        let size = packed.count
        let status = data.withUnsafeMutableBufferPointer { input in
            packed.withUnsafeMutableBufferPointer { output in
                stream.next_in = input.baseAddress
                stream.avail_in = UInt32(input.count)
                stream.next_out = output.baseAddress
                stream.avail_out = UInt32(output.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        try #require(status == Z_STREAM_END)
        return Data(packed.prefix(size - Int(stream.avail_out)))
    }

    /// What was packed comes out, from any number of members one after another, unless it is
    /// more than the limit.
    @Test(.hegel(testCases: 200))
    func unpacks() throws {
        try property(reaching: ["over the limit", "larger than one buffer", "several members"]) {
            tc in
            let members = try #draw(
                .array(
                    of: .oneOf(
                        .bytes(count: 0...20),
                        Gen<Int>.element(of: [65_535, 65_536, 65_537])
                            .map { [UInt8](repeating: 7, count: $0) }
                    ),
                    count: 1...3
                ),
                from: tc
            )
            let text = members.flatMap(\.self)
            let limit = try #draw(.oneOf(.just(text.count), .int(in: 0...200_000)), from: tc)
            if text.count > 65_536 { try tc.event("larger than one buffer") }
            if members.count > 1 { try tc.event("several members") }
            let level = try #draw(.int(in: 0...9), from: tc)
            let packed = try members.map { try Self.pack($0, level: level) }
            let unpacked = Gzip.unpacked(packed.reduce(Data(), +), limit: limit)
            if text.count > limit {
                try tc.event("over the limit")
                #expect(unpacked.isFailure)
            } else {
                #expect(unpacked == .success(Data(text)))
            }
        }
    }
}
