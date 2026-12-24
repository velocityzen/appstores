import FP
import Foundation

/// Reads a Summary Sales Report. See
/// https://developer.apple.com/help/app-store-connect/reference/reporting/summary-sales-report
enum SalesReport {
    static func sales(in data: Data) -> Result<[Sale], StoreError> {
        ReportTable.parse(data).flatMap(sales)
    }

    static func sales(in table: ReportTable) -> Result<[Sale], StoreError> {
        guard !table.rows.isEmpty else { return .success([]) }
        return flatten(
            table.column("Product Type Identifier"),
            table.column("Units"),
            table.column("Developer Proceeds"),
            table.column("Currency of Proceeds"),
            table.column("Country Code"),
            table.column("Apple Identifier"),
            table.column("Parent Identifier")
        )
        .flatMap { type, units, proceeds, currency, country, appleID, parent in
            table.rows.traverse { row in
                number(row, units, "Units").flatMap { units in
                    number(row, proceeds, "Developer Proceeds").map { proceeds in
                        Sale(
                            kind: SaleKind(productType: row.text(type)),
                            appleID: row.text(appleID),
                            parentSKU: row.text(parent).nonEmpty,
                            units: units,
                            proceedsPerUnit: proceeds,
                            currency: row.text(currency),
                            country: row.text(country)
                        )
                    }
                }
            }
        }
    }

    /// The number in a column; an empty value is 0.
    static func number(
        _ row: [Substring],
        _ column: Int,
        _ name: String
    ) -> Result<Decimal, StoreError> {
        row.text(column).isEmpty
            ? .success(0)
            : .fromOptional(
                row.decimal(column),
                error: .report("\(name) is \"\(row.text(column))\", not a number")
            )
    }
}

extension AppSales {
    /// One app's sales from daily reports in any order. The last `count` reported days are
    /// compared with the ones before them.
    init(
        of app: StoreApp,
        in reports: [(day: ReportDay, sales: [Sale])],
        last count: Int
    ) {
        let own = reports.sorted { $0.day < $1.day }
            .map { (day: $0.day, sales: $0.sales.filter { $0.isOf(app) }) }
        let current = own.suffix(count)
        let before = own.dropLast(count).suffix(count)
        self.init(
            days: current.map { Day(day: $0.day, totals: SalesTotals($0.sales)) },
            total: SalesTotals(current.flatMap(\.sales)),
            previous: before.count == count ? SalesTotals(before.flatMap(\.sales)) : nil,
            countries: Self.countries(current.flatMap(\.sales))
        )
    }

    static func countries(_ sales: [Sale]) -> [Country] {
        Dictionary(grouping: sales.filter { $0.kind == .download }, by: \.country)
            .map { Country(code: $0.key, downloads: $0.value.map(\.units).reduce(0, +)) }
            .filter { $0.downloads > 0 }
            .sorted { lhs, rhs in
                lhs.downloads == rhs.downloads
                    ? lhs.code < rhs.code : lhs.downloads > rhs.downloads
            }
    }
}

extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
