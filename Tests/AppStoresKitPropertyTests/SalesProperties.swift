import FP
import Foundation
import HegelTesting
import Testing

@testable import AppStoresKit

/// A row of a sales report as Apple writes it.
struct SalesRow: Sendable, Equatable {
    let type: String
    let units: Decimal
    let proceeds: Decimal
    let currency: String
    let country: String
    let appleID: String
    let parent: String

    static let gen: Gen<SalesRow> = Gen { tc in
        SalesRow(
            type: try tc.draw(.oneOf(.just("1F"), .element(of: Draw.productTypes))),
            units: try tc.draw(Draw.whole),
            proceeds: try tc.draw(Draw.cents),
            currency: try tc.draw(.element(of: ["USD", "EUR", "JPY"])),
            country: try tc.draw(.element(of: ["US", "DE", "JP"])),
            appleID: try tc.draw(.element(of: ["111", "222", "999"])),
            parent: try tc.draw(.element(of: ["", "ACORN", "OTHER"]))
        )
    }

    var sale: Sale {
        Sale(
            kind: SaleKind(productType: type),
            appleID: appleID,
            parentSKU: parent.isEmpty ? nil : parent,
            units: units,
            proceedsPerUnit: proceeds,
            currency: currency,
            country: country
        )
    }

    /// Apple's column names with this row's values.
    var cells: [(name: String, value: String)] {
        [
            ("Product Type Identifier", type), ("Units", "\(units)"),
            ("Developer Proceeds", "\(proceeds)"), ("Currency of Proceeds", currency),
            ("Country Code", country), ("Apple Identifier", appleID),
            ("Parent Identifier", parent.isEmpty ? " " : parent),
        ]
    }
}

@Suite("Sales properties", .hegel)
struct SalesProperties {
    /// Rows read back from a report whatever the order and case of its columns, with a column
    /// this library does not know among them, and with either kind of line break.
    @Test(.hegel(testCases: 300))
    func readsBack() throws {
        try property(reaching: ["several rows"]) { tc in
            let rows = try #draw(.array(of: SalesRow.gen, count: 0...6), from: tc)
            let title = try #draw(Draw.cells, from: tc)
            let order = try #draw(Draw.order(8), from: tc)
            let shouts = try #draw(.bool(), from: tc)
            let lineBreak = try #draw(.element(of: ["\n", "\r\n"]), from: tc)
            func line(_ cells: [String]) -> String {
                order.map { (cells + [title])[$0] }.joined(separator: "\t")
            }
            let names = SalesRow(
                type: "",
                units: 0,
                proceeds: 0,
                currency: "",
                country: "",
                appleID: "",
                parent: ""
            )
            .cells.map { shouts ? $0.name.uppercased() : $0.name }
            let head = order.map { (names + ["Title"])[$0] }.joined(separator: "\t")
            let text = ([head] + rows.map { line($0.cells.map(\.value)) })
                .map { $0 + lineBreak }.joined()
            if rows.count > 1 { try tc.event("several rows") }
            #expect(SalesReport.sales(in: Data(text.utf8)) == .success(rows.map(\.sale)))
        }
    }

    /// A value that is not a number in full fails, and is never read as the number it starts
    /// with: `1,204` is not 1. An empty one is 0.
    @Test(.hegel(testCases: 1_000))
    func numbers() throws {
        try property(reaching: ["a number", "not a number", "starts with a number"]) { tc in
            let text = try #draw(
                .oneOf(
                    .element(of: [
                        "1,204", "12abc", "1.2.3", "1 204", "--1", "", "-", ".", "3-", "0x10",
                    ]),
                    .string(of: .characters("0123456789.,-+ex %"), count: 0...7)
                ),
                from: tc
            )
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            let read = SalesReport.number([Substring(text)], 0, "Units")
            if trimmed.isEmpty {
                #expect(read == .success(0), "an empty value is 0")
            } else if let match = trimmed.wholeMatch(of: /([+-]?)(\d+)(?:\.(\d+))?/) {
                try tc.event("a number")
                let fraction = match.3.map(String.init) ?? ""
                let all = String(match.2) + fraction
                let digits = try #require(Int(all))
                let scale = fraction.reduce(Decimal(1)) { scale, _ in scale * 10 }
                let value = Decimal(digits) / scale * (match.1 == "-" ? -1 : 1)
                #expect(read == .success(value))
            } else if trimmed.wholeMatch(of: /[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/) == nil {
                try tc.event("not a number")
                if trimmed.first?.isNumber == true { try tc.event("starts with a number") }
                #expect(read.isFailure, "\(text) is not a number")
            }
        }
    }

    /// Reports of consecutive days, each with some rows.
    static let reports: Gen<[(day: ReportDay, sales: [Sale])]> = Gen { tc in
        try tc.draw(.array(of: .array(of: SalesRow.gen, count: 0...4), count: 0...9))
            .enumerated()
            .map { (day: ReportDay(number: 20_000 + $0.offset), sales: $0.element.map(\.sale)) }
    }

    static func isAcorns(_ sale: Sale) -> Bool {
        sale.appleID == "111" || sale.parentSKU == "ACORN"
    }

    /// The days on show are the last `count` reported ones, and the total is what they add up
    /// to, for this app and its in-app purchases only.
    @Test(.hegel(testCases: 300))
    func totals() throws {
        try property(reaching: ["fewer days than asked for", "older days left out"]) { tc in
            let reports = try #draw(Self.reports, from: tc)
            let count = try #draw(.int(in: 1...10), from: tc)
            let sales = AppSales(of: .acorn, in: reports, last: count)
            if reports.count < count { try tc.event("fewer days than asked for") }
            if reports.count > count { try tc.event("older days left out") }

            #expect(sales.days.map(\.day) == reports.map(\.day).suffix(count))
            let shown = reports.suffix(count).flatMap(\.sales).filter(Self.isAcorns)
            func units(_ kind: SaleKind) -> Decimal {
                shown.filter { $0.kind == kind }.reduce(0) { $0 + $1.units }
            }
            #expect(sales.total.downloads == units(.download))
            #expect(sales.total.redownloads == units(.redownload))
            #expect(sales.total.updates == units(.update))
            #expect(sales.total.inAppPurchases == units(.inAppPurchase))
            #expect(
                sales.days.reduce(0) { $0 + $1.totals.downloads } == sales.total.downloads,
                "the days add up to the total"
            )
            for currency in ["USD", "EUR", "JPY"] {
                let earned = shown.filter { $0.currency == currency }
                    .reduce(Decimal(0)) { $0 + $1.units * $1.proceedsPerUnit }
                #expect(sales.total.proceeds[currency, default: 0] == earned, "\(currency)")
            }
        }
    }

    /// The days before are there only when as many as those on show were reported, and a trend
    /// only when they had downloads. Its sign says whether there were more or fewer.
    @Test(.hegel(testCases: 300))
    func trend() throws {
        try property(reaching: ["more", "fewer", "nothing to compare with"]) { tc in
            let reports = try #draw(Self.reports, from: tc)
            let count = try #draw(.int(in: 1...5), from: tc)
            let sales = AppSales(of: .acorn, in: reports, last: count)
            #expect((sales.previous != nil) == (reports.count >= 2 * count))
            guard let previous = sales.previous?.downloads, previous > 0 else {
                try tc.event("nothing to compare with")
                #expect(sales.trend == nil)
                return
            }
            let trend = try #require(sales.trend)
            if trend > 0 { try tc.event("more") }
            if trend < 0 { try tc.event("fewer") }
            #expect((trend > 0) == (sales.total.downloads > previous))
            #expect((trend < 0) == (sales.total.downloads < previous))
        }
    }

    /// A trend is the change as a share: 0.12 for 12% more, exactly.
    @Test(.hegel(testCases: 300))
    func trendValue() throws {
        try property { tc in
            let percent = try #draw(.int(in: -100...1_000), from: tc)
            let hundreds = try #draw(.int(in: 1...10_000), from: tc)
            func day(_ number: Int, _ units: Int) -> (day: ReportDay, sales: [Sale]) {
                (
                    day: ReportDay(number: number),
                    sales: [
                        Sale(
                            kind: .download,
                            appleID: "111",
                            parentSKU: nil,
                            units: Decimal(units),
                            proceedsPerUnit: 0,
                            currency: "USD",
                            country: "US"
                        )
                    ]
                )
            }
            let sales = AppSales(
                of: .acorn,
                in: [day(1, hundreds * 100), day(2, hundreds * (100 + percent))],
                last: 1
            )
            #expect(sales.trend == Double(percent) / 100)
        }
    }

    /// The order the reports come in changes nothing.
    @Test
    func orderOfReports() throws {
        try property { tc in
            let reports = try #draw(Self.reports, from: tc)
            let order = try tc.draw(Draw.order(reports.count), named: "order")
            let count = try #draw(.int(in: 1...5), from: tc)
            #expect(
                AppSales(of: .acorn, in: order.map { reports[$0] }, last: count)
                    == AppSales(of: .acorn, in: reports, last: count)
            )
        }
    }

    /// The countries are those with first-time downloads, each with its own number, most first.
    @Test(.hegel(testCases: 300))
    func countries() throws {
        try property(reaching: ["a country with refunds only", "two countries"]) { tc in
            let reports = try #draw(Self.reports, from: tc)
            let sales = AppSales(of: .acorn, in: reports, last: 9)
            let downloads = reports.flatMap(\.sales)
                .filter { Self.isAcorns($0) && $0.kind == .download }
            for code in ["US", "DE", "JP"] {
                let units = downloads.filter { $0.country == code }.reduce(0) { $0 + $1.units }
                if units < 0 { try tc.event("a country with refunds only") }
                #expect(
                    sales.countries.filter { $0.code == code }.map(\.downloads)
                        == (units > 0 ? [units] : []),
                    "\(code)"
                )
            }
            if sales.countries.count > 1 { try tc.event("two countries") }
            let numbers = sales.countries.map(\.downloads)
            #expect(numbers == numbers.sorted(by: >), "most first")
        }
    }

    /// Whatever numbers a report has, it is refused or its totals are numbers, which JSON can
    /// hold.
    @Test(.hegel(testCases: 500))
    func hugeNumbers() throws {
        try property(reaching: ["refused", "read"]) { tc in
            let digits = Gen<String>.oneOf(
                .string(of: .characters("0123456789"), count: 1...130),
                Gen<Int>.int(in: 1...130).map { String(repeating: "9", count: $0) }
            )
            let units = try #draw(digits, from: tc)
            let proceeds = try #draw(digits, from: tc)
            let count = try #draw(.int(in: 1...20), from: tc)
            let row = SalesRow(
                type: "1F",
                units: 0,
                proceeds: 0,
                currency: "USD",
                country: "US",
                appleID: "111",
                parent: ""
            )
            let cells = row.cells.map { cell in
                cell.name == "Units"
                    ? units : cell.name == "Developer Proceeds" ? proceeds : cell.value
            }
            let line = cells.joined(separator: "\t") + "\n"
            let text =
                row.cells.map(\.name).joined(separator: "\t") + "\n"
                + String(repeating: line, count: count)
            guard case .success(let sales) = SalesReport.sales(in: Data(text.utf8)) else {
                try tc.event("refused")
                return
            }
            try tc.event("read")
            let totals = AppSales(
                of: .acorn,
                in: [(day: ReportDay(number: 1), sales: sales)],
                last: 1
            )
            let json = try JSONCoding.data(totals).get()
            #expect(throws: Never.self) { try JSONSerialization.jsonObject(with: json) }
        }
    }
}
