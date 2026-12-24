import FP
import Foundation

/// JSON with ISO 8601 dates, with or without fractional seconds.
public enum JSONCoding {
    public static func decode<T: Decodable>(
        _ type: T.Type,
        from data: Data
    ) -> Result<T, StoreError> {
        Result { try decoder.decode(type, from: data) }
            .mapError { .decoding(String(describing: $0)) }
    }

    /// JSON to print. It has every control character escaped: JSON itself asks for that only
    /// below U+0020, but some terminals act on U+0080 to U+009F too.
    public static func encode<T: Encodable>(_ value: T) -> Result<String, StoreError> {
        data(value).map { data in
            String(decoding: data, as: UTF8.self).unicodeScalars.reduce(into: "") { json, scalar in
                if (0x7F...0x9F).contains(scalar.value) {
                    json += "\\u00" + String(scalar.value, radix: 16)
                } else {
                    json.unicodeScalars.append(scalar)
                }
            }
        }
    }

    static func data<T: Encodable>(_ value: T) -> Result<Data, StoreError> {
        Result { try encoder.encode(value) }
            .mapError { .encoding(String(describing: $0)) }
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(decodeDate)
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    @Sendable
    static func decodeDate(_ decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let date = parseDate(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not an ISO 8601 date: \(raw)"
            )
        }
        return date
    }

    /// The date a text is in full. Foundation alone reads past the end of a date, and takes
    /// February 30 for March 2.
    static func parseDate(_ raw: String) -> Date? {
        guard isDate(raw) else { return nil }
        return (try? Date(raw, strategy: .iso8601))
            ?? (try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    /// Whether a text is a day that exists, a time and a time zone, with nothing after them:
    /// `2026-12-24T10:00:00.5-08:00`.
    private static func isDate(_ raw: String) -> Bool {
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        let form = String(
            decoding: raw.utf8.map { digits.contains($0) ? digits.lowerBound : $0 },
            as: UTF8.self
        )
        guard form.hasPrefix("0000-00-00T00:00:00") else { return false }
        var zone = form.dropFirst(19)
        if zone.first == "." {
            let fraction = zone.dropFirst().prefix { $0 == "0" }
            guard !fraction.isEmpty else { return false }
            zone = zone.dropFirst(fraction.count + 1)
        }
        guard ["Z", "+00:00", "-00:00", "+0000", "-0000"].contains(zone) else { return false }

        func isTime(_ text: Substring) -> Bool {
            let numbers = text.filter(\.isNumber)
            return (Int(numbers.prefix(2)) ?? 0) < 24
                && (Int(numbers.dropFirst(2).prefix(2)) ?? 0) < 60
                && (Int(numbers.dropFirst(4)) ?? 0) < 60
        }
        return ReportDay(raw.prefix(10)) != nil && isTime(raw.dropFirst(11).prefix(8))
            && isTime(raw.suffix(zone.count))
    }
}
