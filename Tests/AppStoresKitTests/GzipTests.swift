import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("Gzip")
struct GzipTests {
    /// `printf 'hello\n' | gzip -n`
    static let hello =
        Data(
            base64Encoded: "H4sIAAAAAAAAA8tIzcnJ5wIAIDA6NgYAAAA="
        ) ?? Data()

    @Test("gzip is unpacked, several members after one another too")
    func unpacks() throws {
        #expect(try Gzip.unpacked(Self.hello).get() == Data("hello\n".utf8))
        #expect(try Gzip.unpacked(Self.hello + Self.hello).get() == Data("hello\nhello\n".utf8))
    }

    @Test("data that is not gzip stays as it is")
    func plain() throws {
        #expect(try Gzip.unpacked(Data("Date\tCrashes".utf8)).get() == Data("Date\tCrashes".utf8))
        #expect(try Gzip.unpacked(Data()).get() == Data())
    }

    @Test("damaged, cut short and oversized data fail")
    func failures() {
        var damaged = Self.hello
        damaged[12] ^= 0xFF
        #expect(Gzip.unpacked(damaged).isFailure)
        #expect(Gzip.unpacked(Self.hello.dropLast(9)).isFailure)
        #expect(Gzip.unpacked(Self.hello, limit: 5) == .failure(.report("it is too large")))
    }
}
