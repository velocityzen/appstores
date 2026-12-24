import FP
import Foundation

/// A downloaded report: lines of values under a line of column names.
///
/// Apple asks readers to go by names, as columns move and new ones come. Names match without
/// regard to case. Values are separated by tabs, or by commas when the header has no tab. Only
/// a line feed ends a line: a name can hold any other character that breaks lines on a screen.
struct ReportTable: Sendable {
    let columns: [String: Int]
    let rows: [[Substring]]

    static func parse(_ data: Data) -> Result<ReportTable, StoreError> {
        // Some programs start a text with a mark that says it is UTF-8.
        let mark = Data([0xEF, 0xBB, 0xBF])
        let text = String(
            decoding: data.starts(with: mark) ? data.dropFirst(3) : data,
            as: UTF8.self
        )
        let header = text.utf8.prefix { $0 != UInt8(ascii: "\n") }
        let lines = header.contains(UInt8(ascii: "\t")) ? tabbed(text) : quoted(text)
        let names = (lines.first ?? []).map(key)
        return .success(
            ReportTable(
                columns: Dictionary(
                    zip(names, names.indices),
                    uniquingKeysWith: { first, _ in first }
                ),
                rows: Array(lines.dropFirst())
            )
        )
    }

    /// Lines of values with tabs between them, blank lines left out.
    private static func tabbed(_ text: String) -> [[Substring]] {
        text.utf8.split(separator: UInt8(ascii: "\n")).compactMap { line in
            let line = line.last == UInt8(ascii: "\r") ? line.dropLast() : line
            guard !line.isEmpty else { return nil }
            return line.split(separator: UInt8(ascii: "\t"), omittingEmptySubsequences: false)
                .map { Substring($0) }
        }
    }

    /// Lines of values with commas between them, blank lines left out. A value in quotes can
    /// hold commas and line breaks, and two quotes for one.
    private static func quoted(_ text: String) -> [[Substring]] {
        var rows: [[Substring]] = []
        var row: [Substring] = []
        var value: [UInt8] = []
        var isQuoted = false
        var bytes = text.utf8.makeIterator()
        var next = bytes.next()

        func endValue() {
            row.append(Substring(String(decoding: value, as: UTF8.self)))
            value = []
        }
        func endRow() {
            if value.last == UInt8(ascii: "\r") { value.removeLast() }
            endValue()
            if row != [""] { rows.append(row) }
            row = []
        }

        while let byte = next {
            next = bytes.next()
            switch byte {
                case UInt8(ascii: "\"") where isQuoted && next == byte:
                    value.append(byte)
                    next = bytes.next()
                case UInt8(ascii: "\"") where isQuoted: isQuoted = false
                case UInt8(ascii: "\"") where value.isEmpty: isQuoted = true
                case UInt8(ascii: ",") where !isQuoted: endValue()
                case UInt8(ascii: "\n") where !isQuoted: endRow()
                default: value.append(byte)
            }
        }
        endRow()
        return rows
    }

    static func key(_ name: some StringProtocol) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Where a column is.
    func column(_ name: String) -> Result<Int, StoreError> {
        .fromOptional(
            columns[Self.key(name)],
            error: .report("it has no column named \"\(name)\"")
        )
    }
}

extension [Substring] {
    /// The value in a column, without surrounding spaces; empty when the line is short.
    func text(_ column: Int) -> String {
        indices.contains(column) ? self[column].trimmingCharacters(in: .whitespaces) : ""
    }

    /// The decimal number in a column: digits with at most one point, after an optional sign.
    /// Nil for anything else. `Decimal` alone reads as far as it can, so `1,204` as 1.
    ///
    /// Nil too for a quadrillion and more, which no report has: products and sums of those can
    /// be more than a `Decimal` holds.
    func decimal(_ column: Int) -> Decimal? {
        let text = text(column)
        let digits = text.first == "-" || text.first == "+" ? text.dropFirst() : text[...]
        let parts = digits.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard digits != ".", !digits.isEmpty,
            parts.allSatisfy({
                $0.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
            })
        else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
            .flatMap { abs($0) < 1_000_000_000_000_000 ? $0 : nil }
    }
}
