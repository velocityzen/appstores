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
        try? files.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? data.write(to: file, options: .atomic)
        try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// The file for a name such as `sales/85012345/2026-12-23`. Each part becomes one path
    /// component, whatever it holds.
    func file(_ name: String) -> URL? {
        name.split(separator: "/").reduce(directory) { url, part in
            url?.appending(path: Self.component(part))
        }
    }

    static func component(_ part: Substring) -> String {
        let safe = part.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" }
        return String(safe)
    }
}
