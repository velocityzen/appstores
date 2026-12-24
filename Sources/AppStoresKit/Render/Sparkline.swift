/// A row of numbers as bars one character high: `▁▃▇█`.
enum Sparkline {
    static let bars: [Character] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

    /// Each value's height is its share of the largest. Zero and below take the lowest bar,
    /// and anything above zero a higher one, so a day with one crash differs from none.
    static func draw(_ values: [Double]) -> String {
        let top = values.max() ?? 0
        return String(values.map { bar($0, top: top) })
    }

    private static func bar(_ value: Double, top: Double) -> Character {
        guard value > 0, top > 0 else { return bars[0] }
        let height = Int((value / top * Double(bars.count - 1)).rounded(.up))
        return bars[min(max(height, 1), bars.count - 1)]
    }
}
