import FP
import Foundation

/// A downloaded report: lines of values under a line of column names.
///
/// Apple asks readers to go by names, as columns move and new ones come. Names match without
/// regard to case. Values are separated by tabs, or by commas when the header has no tab.
struct ReportTable: Sendable {
    let columns: [String: Int]
    let rows: [[Substring]]

    static func parse(_ data: Data) -> Result<ReportTable, StoreError> {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(whereSeparator: \.isNewline)
        guard let header = lines.first else { return .success(ReportTable(columns: [:], rows: [])) }
        let separator: Character = header.contains("\t") ? "\t" : ","
        let names = fields(header, separator).map(key)
        return .success(
            ReportTable(
                columns: Dictionary(
                    zip(names, names.indices),
                    uniquingKeysWith: { first, _ in first }
                ),
                rows: lines.dropFirst().map { fields($0, separator) }
            )
        )
    }

    static func fields(_ line: Substring, _ separator: Character) -> [Substring] {
        line.split(separator: separator, omittingEmptySubsequences: false)
    }

    static func key(_ name: some StringProtocol) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Where a column is. A report without rows can lack its header too.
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

    func decimal(_ column: Int) -> Decimal? {
        Decimal(string: text(column), locale: Locale(identifier: "en_US_POSIX"))
    }
}
