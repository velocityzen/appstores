import AppStoresKit
import ArgumentParser
import FP

/// Apple counts App Store crashes only for apps someone asked it to make analytics reports for.
struct AnalyticsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analytics",
        abstract: "Show or turn on Apple's analytics reports, which App Store crashes come from.",
        subcommands: [List.self, Enable.self],
        defaultSubcommand: List.self
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show which apps Apple makes analytics reports for."
        )

        @Argument(help: "Apps to show, by name, bundle ID or Apple ID. Defaults to all.")
        var apps: [String] = []

        @OptionGroup var connection: ConnectionOptions

        func run() async throws {
            let settings = try await Settings.load(for: apps, connection).get()
            for (app, access) in try await settings.monitor.analytics(settings.query).get() {
                print(
                    "\(app.name) (\(app.bundleID)): \(access.match(\.phrase, \.localizedDescription))"
                )
            }
        }
    }

    struct Enable: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Ask Apple to make analytics reports for apps, every day from now on.",
            discussion: """
                This changes your App Store Connect account: it adds a report request to each \
                app. It needs a key with the Admin role; reading the reports later does not. \
                The first reports come within two days.
                """
        )

        @Argument(help: "Apps to turn reports on for, by full name, bundle ID or Apple ID.")
        var apps: [String] = []

        @Flag(help: "Turn reports on for every app.")
        var all = false

        @OptionGroup var connection: ConnectionOptions

        func validate() throws {
            guard apps.isEmpty == all else {
                throw ValidationError("Name the apps to turn reports on for, or pass --all.")
            }
        }

        func run() async throws {
            // The settings' own list of apps must not decide what is changed.
            var settings = try await Settings.load(for: apps, connection).get()
            settings = settings.asking(for: apps)
            var failures = 0
            for (app, access) in try await settings.monitor.analytics(settings.query).get() {
                let outcome = await enable(app, access, settings.connect)
                failures += outcome.isFailure ? 1 : 0
                print(
                    "\(app.name) (\(app.bundleID)): \(outcome.match({ $0 }, \.localizedDescription))"
                )
            }
            if failures > 0 { throw ExitCode.failure }
        }

        /// Leaves an app alone that has reports already: Apple takes one request at a time.
        func enable(
            _ app: StoreApp,
            _ access: Result<AnalyticsAccess, StoreError>,
            _ connect: AppStoreConnect
        ) async -> Result<String, StoreError> {
            await access.flatMapAsync { access in
                if case .on = access { return .success("already on") }
                return await connect.requestAnalytics(for: app)
                    .as("turned on; the first reports come within two days")
            }
        }
    }
}

extension AnalyticsAccess {
    var phrase: String {
        switch self {
            case .on: "on"
            case .off: "off"
            case .stopped: "stopped by Apple, as nobody read the reports"
        }
    }
}

extension Settings {
    static func load(
        for apps: [String],
        _ connection: ConnectionOptions
    ) async -> Result<Settings, StoreError> {
        var overrides = connection.overrides
        overrides.apps = apps
        return await load(overrides, configFile: connection.configFile)
    }

    /// The same settings for these apps, named in full; none is every app.
    func asking(for apps: [String]) -> Settings {
        Settings(
            key: key,
            vendorNumber: vendorNumber,
            apiURL: apiURL,
            query: StatusQuery(
                apps: apps,
                namesExactly: true,
                days: query.days,
                concurrency: query.concurrency
            ),
            interval: interval,
            colored: colored,
            reportsProgramStatus: reportsProgramStatus,
            keepsReports: keepsReports
        )
    }
}
