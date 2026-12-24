import Foundation

/// What a row of a sales report counts.
public enum SaleKind: Sendable, Hashable {
    /// Someone got the app for the first time.
    case download
    case redownload
    case update
    case inAppPurchase
    /// App bundles, restored purchases, and whatever Apple adds.
    case other

    /// Reads a product type identifier. See
    /// https://developer.apple.com/help/app-store-connect/reference/reporting/product-type-identifiers
    init(productType: String) {
        switch productType {
            case "1", "1F", "1T", "1E", "1EP", "1EU", "F1": self = .download
            case "3", "3F", "3T", "F3": self = .redownload
            case "7", "7F", "7T", "F7": self = .update
            case "IA1", "IA1-M", "IA9", "IA9-M", "IAY", "IAY-M", "FI1": self = .inAppPurchase
            default: self = .other
        }
    }
}

/// A row of a sales report.
public struct Sale: Sendable, Hashable {
    public let kind: SaleKind
    /// The Apple ID of the app or in-app purchase.
    public let appleID: String
    /// The SKU of the app an in-app purchase belongs to.
    public let parentSKU: String?
    /// Refunds are negative.
    public let units: Decimal
    public let proceedsPerUnit: Decimal
    /// The currency the developer is paid in.
    public let currency: String
    /// Two letters.
    public let country: String

    public init(
        kind: SaleKind,
        appleID: String,
        parentSKU: String?,
        units: Decimal,
        proceedsPerUnit: Decimal,
        currency: String,
        country: String
    ) {
        self.kind = kind
        self.appleID = appleID
        self.parentSKU = parentSKU
        self.units = units
        self.proceedsPerUnit = proceedsPerUnit
        self.currency = currency
        self.country = country
    }

    func isOf(_ app: StoreApp) -> Bool {
        appleID == app.id || (parentSKU.map { $0 == app.sku } ?? false)
    }
}

/// Units and proceeds added up from rows of sales reports.
public struct SalesTotals: Sendable, Hashable, Encodable {
    public var downloads: Decimal = 0
    public var redownloads: Decimal = 0
    public var updates: Decimal = 0
    public var inAppPurchases: Decimal = 0
    /// What the developer earns, by currency. Apple converts it only when it pays.
    public var proceeds: [String: Decimal] = [:]

    public init() {}

    init(_ sales: some Sequence<Sale>) {
        for sale in sales { add(sale) }
    }

    enum CodingKeys: String, CodingKey {
        case downloads, redownloads, updates, proceeds
        case inAppPurchases = "in_app_purchases"
    }

    mutating func add(_ sale: Sale) {
        switch sale.kind {
            case .download: downloads += sale.units
            case .redownload: redownloads += sale.units
            case .update: updates += sale.units
            case .inAppPurchase: inAppPurchases += sale.units
            case .other: break
        }
        let earned = sale.units * sale.proceedsPerUnit
        if earned != 0 { proceeds[sale.currency, default: 0] += earned }
    }
}

/// One app's sales over some days, and over as many days before them.
public struct AppSales: Sendable, Hashable, Encodable {
    public struct Day: Sendable, Hashable, Encodable {
        public let day: ReportDay
        public let totals: SalesTotals
    }

    public struct Country: Sendable, Hashable, Encodable {
        /// Two letters.
        public let code: String
        public let downloads: Decimal
    }

    /// Oldest first, up to the last day Apple has reported on.
    public let days: [Day]
    public let total: SalesTotals
    /// The same number of days just before; nil when Apple has no reports for all of them.
    public let previous: SalesTotals?
    /// Countries with first-time downloads, most first.
    public let countries: [Country]

    enum CodingKeys: String, CodingKey {
        case days, total, previous, countries
    }

    /// The change in downloads from the days before, as a share: 0.12 for 12% more. Nil when
    /// there is nothing to compare with.
    public var trend: Double? {
        guard let previous, previous.downloads > 0 else { return nil }
        let change = (total.downloads - previous.downloads) / previous.downloads
        // By way of its digits, which gives the nearest Double: NSDecimalNumber makes 0.11
        // into 0.11000000000000001.
        return Double("\(change)")
    }
}
