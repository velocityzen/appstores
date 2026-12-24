import AppStoresKit
import FP
import Foundation

/// What the command line sets. `nil` or empty means not given, which leaves it to the config.
struct Overrides: Sendable {
    var apps: [String] = []
    var days: Int?
    var concurrency: Int?
    var interval: Int?
    var color: Bool?
    var programStatus: Bool?
    var cache: Bool?
    var apiURL: URL?
}

/// Everything a command needs: the command line first, then the config, then defaults.
struct Settings: Sendable {
    let key: APIKey
    let vendorNumber: String?
    let apiURL: URL
    let query: StatusQuery
    /// Seconds between snapshots with `--watch`.
    let interval: Int
    let colored: Bool
    /// Whether to report to the terminal with the Program Status Protocol.
    let reportsProgramStatus: Bool
    /// Whether to keep reports on disk between runs.
    let keepsReports: Bool

    static func load(
        _ given: Overrides,
        configFile: String?
    ) async -> Result<Settings, StoreError> {
        let sources = ConfigSources.current(configFile: configFile)
        return await sources.config().flatMap { config in
            resolve(
                given,
                from: config,
                keyFiles: { id in
                    APIKey.defaultFiles(id: id, home: sources.home, directory: sources.directory)
                },
                directory: sources.directory,
                home: sources.home,
                isTerminal: isatty(STDOUT_FILENO) != 0
            )
        }
    }

    /// - Parameter keyFiles: Where the private key of a key ID can be when no setting says.
    static func resolve(
        _ given: Overrides,
        from config: Config,
        keyFiles: (String) -> [URL],
        directory: URL,
        home: URL,
        isTerminal: Bool
    ) -> Result<Settings, StoreError> {
        flatten(
            apiKey(config, keyFiles: keyFiles, directory: directory, home: home),
            query(given, config),
            config.number(given.interval, .interval, default: 300, in: 60...86_400),
            config.flag(given.color, .color, default: isTerminal && config.text(.noColor) == nil),
            config.flag(given.programStatus, .programStatus, default: true),
            config.flag(given.cache, .cache, default: true)
        )
        .map { key, query, interval, colored, programStatus, cache in
            Settings(
                key: key,
                vendorNumber: config.text(.vendorNumber),
                apiURL: given.apiURL ?? AppStoreConnect.defaultBaseURL,
                query: query,
                interval: interval,
                colored: colored,
                reportsProgramStatus: programStatus,
                keepsReports: cache
            )
        }
    }

    static func query(_ given: Overrides, _ config: Config) -> Result<StatusQuery, StoreError> {
        flatten(
            config.number(given.days, .days, default: 7, in: 1...90),
            config.number(given.concurrency, .concurrency, default: 4, in: 1...16)
        )
        .map { days, concurrency in
            StatusQuery(
                apps: given.apps.isEmpty ? config.list(.apps) : given.apps,
                days: days,
                concurrency: concurrency
            )
        }
    }

    /// App Store Connect, asked with these settings.
    var connect: AppStoreConnect {
        AppStoreConnect(
            key: key,
            vendorNumber: vendorNumber,
            baseURL: apiURL,
            cache: keepsReports ? ReportCache(directory: Self.cacheDirectory) : .off
        )
    }

    /// `~/Library/Caches/appstores` on macOS, `~/.cache/appstores` on Linux.
    static var cacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "appstores")
    }
}

// MARK: - The API key

extension Settings {
    static let keyHelp =
        "create one in App Store Connect under Users and Access → Integrations, then set "
        + "\(SettingKey.keyID) and \(SettingKey.issuerID)"

    static func apiKey(
        _ config: Config,
        keyFiles: (String) -> [URL],
        directory: URL,
        home: URL
    ) -> Result<APIKey, StoreError> {
        Result.fromOptional(
            config.text(.keyID),
            error: StoreError.configuration("there is no API key ID; \(keyHelp)")
        )
        .flatMap { id in
            privateKey(config, id: id, keyFiles: keyFiles, directory: directory, home: home)
                .flatMap { APIKey.read(id: id, issuerID: config.text(.issuerID), pem: $0) }
        }
    }

    /// The private key's text: from the environment, the file a setting names, or the first of
    /// the files where Apple's tools look.
    static func privateKey(
        _ config: Config,
        id: String,
        keyFiles: (String) -> [URL],
        directory: URL,
        home: URL
    ) -> Result<String, StoreError> {
        if let text = config.text([.key], isSecret: true)?.value { return .success(text) }
        if let path = config.text(.keyPath) {
            return APIKey.pem(at: file(path, directory: directory, home: home))
        }
        let files = keyFiles(id)
        return Result.fromOptional(
            files.first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
            error: StoreError.configuration(
                "there is no private key for key ID \(id): set \(SettingKey.keyPath), or put "
                    + "AuthKey_\(id).p8 in ~/.appstoreconnect/private_keys"
            )
        )
        .flatMap(APIKey.pem)
    }

    /// A path as a shell reads it: `~` is the home folder, and a relative one starts in
    /// `directory`.
    static func file(_ path: String, directory: URL, home: URL) -> URL {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home.appending(path: String(path.dropFirst(2))) }
        return path.hasPrefix("/") ? URL(filePath: path) : directory.appending(path: path)
    }
}
