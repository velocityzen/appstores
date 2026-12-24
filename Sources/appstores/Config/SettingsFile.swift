import AppStoresKit
import Configuration
import FP
import Foundation

/// An `.appstores` file: one `key=value` per line, such as `days=14` or `asc.key_id=…`. Lists
/// are comma-separated, `#` starts a comment line, and values may be quoted.
enum SettingsFile {
    /// The settings in the file at `url`. A missing file has none, unless it is `required`.
    static func read(
        _ url: URL,
        required: Bool
    ) -> Result<InMemoryProvider, StoreError> {
        text(url, required: required)
            .flatMap {
                parse($0, path: url.standardizedFileURL.path(percentEncoded: false))
            }
            .map(provider)
    }

    static func text(_ url: URL, required: Bool) -> Result<String, StoreError> {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return required ? .failure(.configuration("no file at \(path)")) : .success("")
        }
        return Result { try String(contentsOf: url, encoding: .utf8) }
            .mapError { .configuration("cannot read \(path): \($0.localizedDescription)") }
    }

    /// The settings in `text`; a later line overrides an earlier one with the same key.
    static func parse(
        _ text: String,
        path: String
    ) -> Result<[SettingKey: String], StoreError> {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .enumerated()
            .map {
                (
                    location: "\(path):\($0.offset + 1)",
                    line: $0.element.trimmingCharacters(in: .whitespaces)
                )
            }
            .filter { !$0.line.isEmpty && !$0.line.hasPrefix("#") }
            .traverse { entry($0.line, at: $0.location) }
            .map { Dictionary($0, uniquingKeysWith: { _, last in last }) }
    }

    static func entry(
        _ line: String,
        at location: String
    ) -> Result<(SettingKey, String), StoreError> {
        guard let separator = line.firstIndex(of: "=") else {
            return .failure(.configuration("\(location): expected key=value"))
        }
        let name = line[..<separator].trimmingCharacters(in: .whitespaces)
        let value = unquoted(
            line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
        )
        return Result.fromOptional(
            SettingKey.inFiles.first { $0.fileName == name },
            error: unknown(name, at: location)
        )
        .map { ($0, value) }
    }

    static func unquoted(_ value: String) -> String {
        guard value.count >= 2, let quote = value.first, quote == "\"" || quote == "'",
            value.last == quote
        else {
            return value
        }
        return String(value.dropFirst().dropLast())
    }

    static func unknown(_ name: String, at location: String) -> StoreError {
        let known = SettingKey.inFiles.map(\.fileName).joined(separator: ", ")
        return .configuration("\(location): unknown setting \"\(name)\"; the settings are \(known)")
    }

    static func provider(_ settings: [SettingKey: String]) -> InMemoryProvider {
        InMemoryProvider(
            values: Dictionary(
                uniqueKeysWithValues: settings.map { key, value in
                    (
                        AbsoluteConfigKey(key.configKey),
                        ConfigValue(.string(value), isSecret: false)
                    )
                }
            )
        )
    }
}
