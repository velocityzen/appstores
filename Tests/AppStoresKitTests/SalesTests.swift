import FP
import Foundation
import Testing

@testable import AppStoresKit

@Suite("Sales")
struct SalesTests {
    @Test("a report is read by column names, whatever their order or case")
    func columns() throws {
        let text = """
            UNITS\tapple identifier\tNew Column\tProduct Type Identifier\tDeveloper Proceeds\tCurrency of Proceeds\tCountry Code\tParent Identifier
            3\t111\tx\t1F\t0.70\tUSD\tUS\t
            """
        let sales = try SalesReport.sales(in: Data(text.utf8)).get()
        #expect(sales.count == 1)
        #expect(sales.first?.units == 3)
        #expect(sales.first?.proceedsPerUnit == Decimal(string: "0.70"))
        #expect(sales.first?.parentSKU == nil)
    }

    @Test("a missing column or a bad number fails and names it")
    func malformed() {
        let noUnits = SalesReport.sales(in: Data("Provider\nAPPLE".utf8))
        #expect(
            noUnits.match({ _ in "" }, \.localizedDescription).contains("Product Type Identifier")
        )
        let bad = SalesFixture.report(SalesFixture.row("1F", units: "many"))
        #expect(
            SalesReport.sales(in: Data(bad.utf8))
                == .failure(.report("Units is \"many\", not a number"))
        )
    }

    @Test("a number with a comma in it fails, and is not read up to the comma")
    func groupedNumber() {
        let report = SalesFixture.report(SalesFixture.row("1F", units: "1,204"))
        #expect(
            SalesReport.sales(in: Data(report.utf8))
                == .failure(.report("Units is \"1,204\", not a number"))
        )
    }

    @Test(
        "product types count as what Apple says they are",
        arguments: [
            (["1", "1F", "1T", "1E", "1EP", "1EU", "F1"], SaleKind.download),
            (["3", "3F", "3T", "F3"], .redownload),
            (["7", "7F", "7T", "F7"], .update),
            (["IA1", "IA1-M", "IA9", "IA9-M", "IAY", "IAY-M", "FI1"], .inAppPurchase),
            (["IA3", "IA3-M", "1-B", "F1-B", "NEW", "", "1f"], .other),
        ]
    )
    func kinds(types: [String], kind: SaleKind) {
        for type in types { #expect(SaleKind(productType: type) == kind, "\(type)") }
    }

    @Test("an app's totals take in its in-app purchases and refunds, and no other app's")
    func totals() throws {
        let report = SalesFixture.report(
            SalesFixture.row("1F", units: "10"),
            SalesFixture.row("1F", units: "4", country: "DE", currency: "EUR"),
            SalesFixture.row("7F", units: "50"),
            SalesFixture.row("IAY", units: "3", proceeds: "3.49", appleID: "999", parent: "WOOL"),
            SalesFixture.row("IAY", units: "-1", proceeds: "3.49", appleID: "999", parent: "WOOL"),
            SalesFixture.row("1F", units: "1000", proceeds: "5", appleID: "222")
        )
        let sales = try SalesReport.sales(in: Data(report.utf8)).get()
        let wool = AppSales(
            of: .wool,
            in: [DailySales(day: .day("2026-12-23"), sales: sales)],
            last: 7
        )
        #expect(wool.total.downloads == 14)
        #expect(wool.total.updates == 50)
        #expect(wool.total.inAppPurchases == 2)
        #expect(wool.total.proceeds == ["USD": Decimal(string: "6.98")!])
        #expect(wool.countries.map(\.code) == ["US", "DE"])
        #expect(wool.previous == nil && wool.trend == nil)
    }

    @Test("the last days are compared with as many before them")
    func trend() {
        let days = ReportDay.day("2026-12-23").last(5).enumerated().map { index, day in
            DailySales(day: day, sales: [Self.downloads([1000, 10, 10, 15, 15][index])])
        }
        let sales = AppSales(of: .wool, in: days.shuffled(), last: 2)
        #expect(sales.days.map(\.day.description) == ["2026-12-22", "2026-12-23"])
        #expect(sales.total.downloads == 30 && sales.previous?.downloads == 20)
        #expect(sales.trend == 0.5)
    }

    static func downloads(_ units: Decimal) -> Sale {
        Sale(
            kind: .download,
            appleID: "111",
            parentSKU: nil,
            units: units,
            proceedsPerUnit: 0,
            currency: "USD",
            country: "US"
        )
    }

    // MARK: - Downloading

    /// 2026-12-23 is not out yet, 12-20 had no sales, and every other day had one download.
    static func responder(_ request: HTTPRequest, _: Int) -> HTTPResponse {
        switch request.query("filter[reportDate]") {
            case "2026-12-23": .error(404, "Report is not available yet.")
            case "2026-12-20": .error(404, "There were no sales for the date specified.")
            default: .ok(SalesFixture.report(SalesFixture.row("1F", units: "1")))
        }
    }

    @Test("a day not out yet is left out, and a day without sales counts as zero")
    func missingDays() async throws {
        let transport = StubTransport(Self.responder)
        let sales = try await AppStoreConnect.stubbed(transport).sales(last: 2).get()
        #expect(
            sales.map(\.day.description) == [
                "2026-12-19", "2026-12-20", "2026-12-21", "2026-12-22",
            ]
        )
        #expect(sales.map(\.sales.count) == [1, 0, 1, 1])
        #expect(transport.requests.allSatisfy { $0.query("filter[vendorNumber]") == "850" })
    }

    @Test("the latest report is for the day before in California, not in Greenwich")
    func pacificTime() async throws {
        let transport = StubTransport(Self.responder)
        // 04:00 on the 24th in Greenwich is 20:00 on the 23rd in California.
        let connect = AppStoreConnect.stubbed(transport, now: .hoursAgo(16))
        _ = try await connect.sales(last: 1).get()
        let asked = transport.requests.compactMap { $0.query("filter[reportDate]") }
        #expect(asked.max() == "2026-12-22")
    }

    @Test("a report that was read is not asked for again, one that was missing is")
    func cached() async throws {
        try await withTemporaryFolder { folder in
            let cache = ReportCache(directory: folder)
            let first = StubTransport(Self.responder)
            let before = try await AppStoreConnect.stubbed(first, cache: cache).sales(last: 2).get()
            let second = StubTransport(Self.responder)
            let after = try await AppStoreConnect.stubbed(second, cache: cache).sales(last: 2).get()
            #expect(before == after)
            #expect(first.requests.count == 7)
            #expect(second.requests.map { $0.query("filter[reportDate]") } == ["2026-12-23"])
        }
    }

    @Test("a damaged file in the cache is downloaded again")
    func damagedCache() async throws {
        try await withTemporaryFolder { folder in
            let cache = ReportCache(directory: folder)
            cache.store(Data("damaged\nfile".utf8), as: "sales/850/2026-12-22")
            let transport = StubTransport(Self.responder)
            let sales = try await AppStoreConnect.stubbed(transport, cache: cache).sales(last: 1)
                .get()
            #expect(sales.last?.sales.count == 1)
        }
    }

    @Test("only the user can read cached reports, and a name cannot leave the folder")
    func cacheFiles() async throws {
        try await withTemporaryFolder { folder in
            let cache = ReportCache(directory: folder)
            cache.store(Data("x".utf8), as: "sales/../../850")
            let file = try #require(cache.file("sales/../../850"))
            #expect(file.path().hasPrefix(folder.path()) && !file.path().contains(".."))
            let mode = try FileManager.default.attributesOfItem(atPath: file.path())[
                .posixPermissions
            ]
            #expect(mode as? Int == 0o600)
        }
    }

    @Test("without a vendor number nothing is asked, and the failure says how to set it")
    func noVendor() async {
        let transport = StubTransport { _, _ in .empty }
        let result = await AppStoreConnect.stubbed(transport, vendor: nil).sales(last: 1)
        #expect(result.match({ _ in "" }, \.localizedDescription).contains("ASC_VENDOR_NUMBER"))
        #expect(transport.requests.isEmpty)
    }
}
