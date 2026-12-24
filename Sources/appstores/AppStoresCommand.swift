import AppStoresKit
import ArgumentParser

@main
struct AppStoresCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "appstores",
        abstract:
            "Watch how your apps do on the App Store: releases, downloads, crashes and reviews.",
        version: Version.current,
        subcommands: [
            StatusCommand.self, DownloadsCommand.self, CrashesCommand.self, CrashLogCommand.self,
            ReviewsCommand.self, AnalyticsCommand.self,
        ],
        defaultSubcommand: StatusCommand.self
    )
}
