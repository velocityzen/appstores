import FP
import FPRetry
import Foundation

/// Reads apps and how they do from App Store Connect.
///
/// It only reads, but for ``requestAnalytics(for:)``, which asks Apple to start making reports.
public struct AppStoreConnect: Sendable {
    let client: ConnectClient
    /// The number sales reports are filed under; without one there are no sales to read.
    let vendorNumber: String?
    let cache: ReportCache
    let now: @Sendable () -> Date

    public init(
        key: APIKey,
        vendorNumber: String?,
        baseURL: URL = AppStoreConnect.defaultBaseURL,
        transport: any HTTPTransport = URLSessionTransport(),
        cache: ReportCache = .off,
        retryPolicy: RetryPolicy = AppStoreConnect.defaultRetryPolicy,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        client = ConnectClient(
            baseURL: baseURL,
            tokens: TokenSource(key: key, now: now),
            transport: transport,
            retryPolicy: retryPolicy
        )
        self.vendorNumber = vendorNumber
        self.cache = cache
        self.now = now
    }

    public static var defaultBaseURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.appstoreconnect.apple.com"
        return components.url ?? URL(filePath: "/")
    }

    public static var defaultRetryPolicy: RetryPolicy {
        ConnectClient.defaultRetryPolicy
    }

    /// The API key's hourly quota, as the latest response reported it.
    public var quota: Quota? {
        client.meter.quota
    }

    /// Every app the key can see, by name.
    public func apps() async -> Result<[StoreApp], StoreError> {
        await client.all(
            "v1/apps",
            ["fields[apps]": "name,bundleId,sku", "sort": "name", "limit": "200"]
        ) { (document: Document<[Resource<AppAttributes>]>) in
            document.data.map(StoreApp.init)
        }
    }
}

struct AppAttributes: Decodable {
    let name: String?
    let bundleId: String?
    let sku: String?
}

extension StoreApp {
    init(_ resource: Resource<AppAttributes>) {
        self.init(
            id: resource.id,
            name: resource.attributes.name ?? resource.id,
            bundleID: resource.attributes.bundleId ?? "",
            sku: resource.attributes.sku ?? ""
        )
    }
}
