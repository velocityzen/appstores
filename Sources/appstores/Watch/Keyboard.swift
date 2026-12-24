import Dispatch
import Foundation
import Synchronization

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// The keys typed in the terminal, each as it is typed, while a watch is on screen.
struct Keyboard: Sendable {
    /// The terminal's settings from before, to put back.
    let saved: termios

    /// Runs `body` with the keyboard, reading keys as they are typed and without echo, then
    /// puts the terminal back as it was. Only line editing and echo are turned off, so Ctrl-C
    /// and Ctrl-Z still work.
    ///
    /// Without a terminal on both standard input and output, such as when the output is piped
    /// to a pager that reads the keys itself, `body` gets nil and the terminal is left alone.
    static func reading<T>(_ body: (Keyboard?) async -> T) async -> T {
        var saved = termios()
        guard isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1,
            tcgetattr(STDIN_FILENO, &saved) == 0
        else { return await body(nil) }
        let keyboard = Keyboard(saved: saved)
        keyboard.takeKeys()
        defer { keyboard.restore() }
        return await body(keyboard)
    }

    /// Turns off line editing and echo, and has each read return as soon as a key comes.
    func takeKeys() {
        var settings = saved
        settings.c_lflag &= ~tcflag_t(ICANON | ECHO)
        withUnsafeMutableBytes(of: &settings.c_cc) { characters in
            characters[Int(VMIN)] = 1
            characters[Int(VTIME)] = 0
        }
        tcsetattr(STDIN_FILENO, TCSANOW, &settings)
    }

    /// Puts the terminal's settings back.
    func restore() {
        var saved = saved
        tcsetattr(STDIN_FILENO, TCSANOW, &saved)
    }

    /// The bytes typed, from when the stream is read until its reader stops. It finishes if
    /// the terminal goes away.
    var bytes: AsyncStream<UInt8> {
        AsyncStream { continuation in
            let source = DispatchSource.makeReadSource(
                fileDescriptor: STDIN_FILENO,
                queue: DispatchQueue(label: "appstores.keyboard")
            )
            source.setEventHandler {
                var buffer = [UInt8](repeating: 0, count: 64)
                let count = read(STDIN_FILENO, &buffer, buffer.count)
                if count > 0 {
                    for byte in buffer[..<count] { continuation.yield(byte) }
                } else if count == 0 || (errno != EINTR && errno != EAGAIN) {
                    continuation.finish()
                }
            }
            source.resume()
            let cancel = SourceCancel(source)
            continuation.onTermination = { _ in cancel() }
        }
    }
}

/// Cancels a dispatch source from whichever thread ends the stream. Linux's Dispatch doesn't
/// mark sources `Sendable`, so the source is kept behind a lock.
final class SourceCancel: Sendable {
    private let source: Mutex<any DispatchSourceRead>

    init(_ source: sending any DispatchSourceRead) {
        self.source = Mutex(source)
    }

    func callAsFunction() {
        source.withLock { $0.cancel() }
    }
}
