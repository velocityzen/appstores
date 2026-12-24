import FP
import Foundation

extension TextReport {
    public func render(_ snapshot: StatusSnapshot) -> String {
        ([header(snapshot)] + snapshot.apps.flatMap(appLines) + footer(snapshot.quota))
            .joined(separator: "\n")
    }

    /// One screen of a watch: the apps, then what changed since it began.
    public func render(_ watched: WatchedStatus) -> String {
        let snapshot = watched.snapshot
        return
            ([header(snapshot)] + snapshot.apps.flatMap(appLines) + changeLines(watched)
            + footer(snapshot.quota))
            .joined(separator: "\n")
    }

    /// The last screen once a refresh has failed: as it was, with what went wrong beneath it.
    public func render(
        _ watched: WatchedStatus,
        refreshFailed error: StoreError,
        lastAttempt: Date
    ) -> String {
        let taken = watched.snapshot.fetchedAt
        let asTaken = TextReport(style: style, now: taken)
        return [
            asTaken.render(watched), "",
            style.paint("⚠ \(error.localizedDescription.singleLine())", .yellow),
            style.dim(
                "Showing the apps as of \(time(taken)) · retrying, last attempt \(time(lastAttempt))"
            ),
        ]
        .joined(separator: "\n")
    }

    func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }

    /// `3 apps on the App Store · last 7 days · 10:42:13`
    func header(_ snapshot: StatusSnapshot) -> String {
        style.paint("\(counted(snapshot.apps.count, "app")) in App Store Connect", .bold)
            + style.dim(" · \(Self.period(snapshot.days)) · \(time(snapshot.fetchedAt))")
    }

    /// `API quota 3,420/3,500 an hour`, after a blank line.
    func footer(_ quota: Quota?) -> [String] {
        quota.map {
            [
                "",
                style.dim("API quota \($0.remaining.formatted())/\($0.limit.formatted()) an hour"),
            ]
        } ?? []
    }

    /// ```
    /// Wool  com.example.wool
    ///   ✓ iOS 2.4.1 on the App Store · phased release, day 3 of 7
    ///   ● iOS 2.5 in review
    ///   ↑ build 2.5 (118) ready to test · 3h ago
    ///   ↓ 1,204 downloads +12% ▂▃▅▇▅▃▂ · 88 redownloads · 3,410 updates · $412.10
    ///   ✗ 42 crashes ▁▁▂█▃▁▁ · 2.4.1: 38, 2.4: 4 · through Dec 22
    ///   ✗ 2 TestFlight crashes · latest 2h ago in 2.5 (118) on iPhone17,1, iOS 27.2
    ///   ★ 4.6 from 8 reviews · latest ★★☆☆☆ Sync broke, 1d ago
    /// ```
    func appLines(_ status: AppStatus) -> [String] {
        heading(status.app)
            + status.versions.result.match(
                { $0.map(versionLine) },
                { [unavailable("Versions", $0)] }
            )
            + status.builds.result.match(
                { $0.first.map { [buildLine($0)] } ?? [] },
                { [unavailable("Builds", $0)] }
            )
            + [
                status.sales.result.match(salesLine) { unavailable("Downloads", $0) },
                status.storeCrashes.result.match(crashesLine) { unavailable("Crashes", $0) },
                status.testFlightCrashes.result.match(testFlightLine) {
                    unavailable("TestFlight crashes", $0)
                },
                status.reviews.result.match(reviewsLine) { unavailable("Reviews", $0) },
            ]
    }

    func versionLine(_ version: AppVersion) -> String {
        let details = [version.state.phrase, version.phasedRelease.flatMap(phasedRelease)]
            .compactMap(\.self)
            .joined(separator: " · ")
        return line(
            Mark.of(version.state),
            "\(version.title) \(style.dim(details.singleLine()))"
        )
    }

    func phasedRelease(_ release: PhasedRelease) -> String? {
        switch release.state {
            case .active: "phased release" + (release.day.map { ", day \($0) of 7" } ?? "")
            case .paused: "phased release paused"
            case .inactive, .complete: nil
        }
    }

    func buildLine(_ build: Build) -> String {
        let details = [
            build.expired ? "expired" : build.processing?.phrase,
            build.uploadedAt.map { "uploaded \(ago($0))" },
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
        return line(Mark.of(build), "build \(build.title.singleLine()) \(style.dim(details))")
    }

    func salesLine(_ sales: AppSales) -> String {
        guard !sales.days.isEmpty else {
            return line(.quiet, style.dim("no sales reports yet"))
        }
        let total = sales.total
        let others = [
            total.redownloads == 0 ? nil : counted(total.redownloads, "redownload"),
            total.updates == 0 ? nil : counted(total.updates, "update"),
            total.inAppPurchases == 0 ? nil : counted(total.inAppPurchases, "in-app purchase"),
            Self.money(total.proceeds).nonEmpty,
            sales.days.last.map { "through \($0.day.short)" },
        ]
        .compactMap(\.self)
        let bars = Sparkline.draw(
            sales.days.map { NSDecimalNumber(decimal: $0.totals.downloads).doubleValue }
        )
        let headline = [counted(total.downloads, "download"), sales.trend.map(trend), bars]
            .compactMap(\.self)
            .joined(separator: " ")
        let isQuiet = sales.days.allSatisfy { $0.totals.downloads == 0 }
        return line(
            isQuiet ? .quiet : .downloads,
            (isQuiet ? "no downloads" : headline)
                + style.dim(" · " + others.joined(separator: " · "))
        )
    }

    /// `+12%` in green, `-8%` in red, and a faint `0%`.
    func trend(_ change: Double) -> String {
        let rounded = (change * 100).rounded() / 100
        guard rounded != 0 else { return style.dim("0%") }
        let text = rounded.formatted(
            .percent.precision(.fractionLength(0)).sign(strategy: .always())
        )
        return style.paint(text, change < 0 ? .red : .green)
    }

    func crashesLine(_ crashes: StoreCrashes) -> String {
        guard let through = crashes.reportedThrough else {
            return line(
                .quiet,
                style.dim(
                    "no App Store crash reports yet; the first take up to 2 days, and Apple "
                        + "leaves out counts of fewer than 5 users"
                )
            )
        }
        guard crashes.total > 0 else {
            return line(.fine, "no App Store crashes" + style.dim(" · through \(through.short)"))
        }
        let versions = crashes.ranked(by: \.version).prefix(3)
            .map { "\($0.name.singleLine()): \($0.crashes.formatted())" }
            .joined(separator: ", ")
        let bars = Sparkline.draw(crashes.perDay.map(Double.init))
        return line(
            .bad,
            "\(counted(crashes.total, "App Store crash", "App Store crashes")) \(bars)"
                + style.dim(" · \(versions) · through \(through.short)")
        )
    }

    func testFlightLine(_ crashes: [TestFlightCrash]) -> String {
        guard let latest = crashes.first else { return line(.fine, "no TestFlight crashes") }
        return line(
            .bad,
            counted(crashes.count, "TestFlight crash", "TestFlight crashes")
                + style.dim(" · latest \(ago(latest.createdAt))\(place(latest))")
        )
    }

    /// ` in 2.5 (118) on iPhone17,1, iOS 27.2`
    func place(_ crash: TestFlightCrash) -> String {
        let system = crash.osVersion.map { version in
            [crash.platform?.name, version].compactMap(\.self).joined(separator: " ")
        }
        let device = [crash.deviceModel, system].compactMap(\.self).joined(separator: ", ")
        return (crash.build.map { " in \($0.singleLine())" } ?? "")
            + (device.isEmpty ? "" : " on \(device.singleLine())")
    }

    func reviewsLine(_ reviews: [Review]) -> String {
        guard let latest = reviews.first, let average = reviews.averageRating else {
            return line(.quiet, style.dim("no new reviews"))
        }
        let title = latest.title.map { " \($0.singleLine(limit: 60))" } ?? ""
        return line(
            .review,
            "\(average.formatted(.number.precision(.fractionLength(1)))) from "
                + counted(reviews.count, "review")
                + style.dim(
                    " · latest \(Self.stars(latest.rating))\(title), \(ago(latest.createdAt))"
                )
        )
    }
}

extension AppVersion {
    /// `iOS 2.5`
    var title: String {
        "\(platform.name) \(number)".singleLine()
    }
}
