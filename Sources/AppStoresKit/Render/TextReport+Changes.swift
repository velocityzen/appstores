import Foundation

extension TextReport {
    /// What a watch noticed, newest first, with this refresh's in bold.
    func changeLines(_ watched: WatchedStatus) -> [String] {
        guard !watched.changes.isEmpty else { return [] }
        return ["", style.paint("New since the watch began", .bold)]
            + watched.changes.enumerated().map { index, change in
                changeLine(change, isNew: index < watched.newCount)
            }
    }

    /// `  ✗ 10:42:13  Wool  TestFlight crash in 2.5 (118) on iPhone17,1, iOS 27.2`
    func changeLine(_ change: Change, isNew: Bool) -> String {
        let text = "\(change.app.name.singleLine())  \(change.summary(self))"
        return line(
            change.mark,
            style.dim(time(change.seenAt)) + "  " + (isNew ? style.paint(text, .bold) : text)
        )
    }
}

extension Change {
    var mark: Mark {
        switch event {
            case .version(let version, _): Mark.of(version.state)
            case .build(let build): Mark.of(build)
            case .crash: .bad
            case .review: .review
        }
    }

    func summary(_ report: TextReport) -> String {
        switch event {
            case .version(let version, _):
                "\(version.title) is \(version.state.phrase.singleLine())"
            case .build(let build):
                "build \(build.title.singleLine())"
                    + (build.processing.map { " is \($0.phrase)" } ?? "")
            case .crash(let crash): "TestFlight crash\(report.place(crash))"
            case .review(let review):
                "\(TextReport.stars(review.rating)) "
                    + (review.title ?? "review").singleLine(limit: 60)
        }
    }
}
