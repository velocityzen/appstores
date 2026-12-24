import FP
import Foundation

/// Reports kept on disk between runs. Apple never changes a report once it is out, so one
/// that was read needs no request again.
///
/// The files hold sales figures, so only the user can read them. It is best effort: a report
/// that cannot be saved or read back is downloaded again.
public struct ReportCache: Sendable {
    /// Nil keeps nothing.
    let directory: URL?

    public init(directory: URL?) {
        self.directory = directory
    }

    public static let off = ReportCache(directory: nil)

    func data(_ name: String) -> Data? {
        file(name).flatMap { try? Data(contentsOf: $0) }
    }

    func store(_ data: Data, as name: String) {
        guard let file = file(name) else { return }
        let files = FileManager.default
        let folder = file.deletingLastPathComponent()
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Before the file is there, which others could read until its own permissions are set.
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try? data.write(to: file, options: .atomic)
        try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// The file for a name such as `sales/85012345/2026-12-23`. Each part becomes one path
    /// component, whatever it holds, and different names never share a file.
    func file(_ name: String) -> URL? {
        name.split(separator: "/").reduce(directory) { url, part in
            url?.appending(path: Self.component(part))
        }
    }

    /// Small letters, digits and `-` as they are, and any other byte as `_` and its number, as
    /// macOS takes `a` and `A` for the same file.
    static func component(_ part: Substring) -> String {
        part.utf8.map { byte in
            switch byte {
                case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                    UInt8(ascii: "-"):
                    String(UnicodeScalar(byte))
                default: "_" + (byte < 16 ? "0" : "") + String(byte, radix: 16)
            }
        }
        .joined()
    }
}
