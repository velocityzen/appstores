import AppStoresKit
import ArgumentParser
import Foundation

/// How to reach App Store Connect and print, which every command takes.
struct ConnectionOptions: ParsableArguments {
    @Flag(
        inversion: .prefixedNo,
        help: "Color the output. (default: when printing to a terminal and NO_COLOR is unset)"
    )
    var color: Bool?

    @Flag(
        inversion: .prefixedNo,
        help: "Keep downloaded reports between runs; Apple never changes them. (default: --cache)"
    )
    var cache: Bool?

    @Option(name: .customLong("config"), help: "Settings file to read instead of ./.appstores.")
    var configFile: String?

    @Option(
        name: .customLong("api-url"),
        help: ArgumentHelp(
            "Another address for the App Store Connect API, such as a proxy's. It gets your API token.",
            visibility: .hidden
        )
    )
    var apiURL: String?

    func validate() throws {
        if let apiURL, URL(string: apiURL)?.host() == nil {
            throw ValidationError("--api-url takes a URL.")
        }
    }

    var overrides: Overrides {
        Overrides(color: color, cache: cache, apiURL: apiURL.flatMap(URL.init(string:)))
    }
}

/// Which apps to look at, and how far back.
struct QueryOptions: ParsableArguments {
    @Argument(help: "Apps to show, by name, bundle ID or Apple ID. Defaults to all.")
    var apps: [String] = []

    @Option(
        name: .shortAndLong,
        help: "How many days of downloads, crashes and reviews to show, 1–90. (default: 7)"
    )
    var days: Int?

    @Option(
        name: .shortAndLong,
        help: "How many apps to read at the same time, 1–16. (default: 4)"
    )
    var concurrency: Int?

    @Flag(help: "Print JSON.")
    var json = false

    func validate() throws {
        if let days, !(1...90).contains(days) {
            throw ValidationError("--days must be between 1 and 90.")
        }
        if let concurrency, !(1...16).contains(concurrency) {
            throw ValidationError("--concurrency must be between 1 and 16.")
        }
    }

    func overrides(_ connection: ConnectionOptions) -> Overrides {
        var overrides = connection.overrides
        overrides.apps = apps
        overrides.days = days
        overrides.concurrency = concurrency
        return overrides
    }
}

extension Settings {
    /// The settings, for a command that reads and prints once.
    static func load(
        _ query: QueryOptions,
        _ connection: ConnectionOptions
    ) async -> Result<Settings, StoreError> {
        await load(query.overrides(connection), configFile: connection.configFile)
    }

    var monitor: StoreMonitor {
        StoreMonitor(connect: connect)
    }

    var report: TextReport {
        TextReport(style: TerminalStyle(isColored: colored))
    }
}
