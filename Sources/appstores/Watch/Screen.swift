import Foundation

/// The terminal, redrawn in place for `--watch`.
enum Screen {
    static let clear = "\u{1B}[H\u{1B}[2J\u{1B}[3J"

    /// Replaces what is on screen, with `hint` beneath it after a blank line when there is
    /// one. Written in one piece, unbuffered, so a pipe sees each screen as it is drawn.
    static func redraw(_ text: String, hint: String? = nil) {
        let screen = text + (hint.map { "\n\n" + $0 } ?? "")
        FileHandle.standardOutput.write(Data((clear + screen + "\n").utf8))
    }
}
