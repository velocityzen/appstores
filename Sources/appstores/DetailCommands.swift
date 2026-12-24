import AppStoresKit
import ArgumentParser
import FP

struct DownloadsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "downloads",
        abstract: "Show downloads, updates and proceeds, day by day.",
        discussion: "Needs your vendor number, and a key that can read sales reports."
    )

    @OptionGroup var query: QueryOptions
    @OptionGroup var connection: ConnectionOptions

    func run() async throws {
        let settings = try await Settings.load(query, connection).get()
        let text = await settings.monitor.sales(settings.query).flatMap { apps in
            query.json ? JSONCoding.encode(apps) : .success(settings.report.render(sales: apps))
        }
        print(try text.get())
    }
}

struct CrashesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "crashes",
        abstract: "Show crashes on the App Store by version, device and system, and in TestFlight.",
        discussion: "App Store crashes need `appstores analytics enable` once for each app."
    )

    @OptionGroup var query: QueryOptions
    @OptionGroup var connection: ConnectionOptions

    func run() async throws {
        let settings = try await Settings.load(query, connection).get()
        let text = await settings.monitor.crashes(settings.query).flatMap { apps in
            query.json ? JSONCoding.encode(apps) : .success(settings.report.render(crashes: apps))
        }
        print(try text.get())
    }
}

struct CrashLogCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "crash-log",
        abstract: "Print the crash log of a TestFlight crash."
    )

    @Argument(help: "The crash's ID, as `appstores crashes` lists it.")
    var crash: String

    @OptionGroup var connection: ConnectionOptions

    func run() async throws {
        let settings = try await Settings.load(
            connection.overrides,
            configFile: connection.configFile
        )
        .get()
        print(try await settings.connect.crashLog(of: crash).map(\.printable).get())
    }
}

struct ReviewsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "reviews",
        abstract: "Show what customers wrote, newest first."
    )

    @OptionGroup var query: QueryOptions
    @OptionGroup var connection: ConnectionOptions

    func run() async throws {
        let settings = try await Settings.load(query, connection).get()
        let text = await settings.monitor.reviews(settings.query).flatMap { apps in
            query.json ? JSONCoding.encode(apps) : .success(settings.report.render(reviews: apps))
        }
        print(try text.get())
    }
}
