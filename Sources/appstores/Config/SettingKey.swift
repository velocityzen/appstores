import AppStoresKit
import Configuration

/// The name of a setting.
///
/// The environment and `.env` spell it in capitals with underscores: `APPSTORES_DAYS`,
/// `ASC_KEY_ID`. `.appstores` files spell it as here, without the `appstores.` prefix: `days`,
/// `asc.key_id`.
struct SettingKey: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    let name: String

    init(stringLiteral name: String) {
        self.name = name
    }

    var configKey: ConfigKey {
        ConfigKey(name)
    }

    var environmentName: String {
        String(name.uppercased().map { $0.isLetter || $0.isNumber ? $0 : "_" })
    }

    var fileName: String {
        name.hasPrefix(Self.prefix) ? String(name.dropFirst(Self.prefix.count)) : name
    }

    var description: String {
        "\(fileName) (\(environmentName))"
    }

    /// The failure for a value this setting cannot take.
    func invalid(_ value: String, expected: String) -> StoreError {
        .configuration("\(self) is \"\(value)\", expected \(expected)")
    }

    private static let prefix = "appstores."
}

extension SettingKey {
    static let apps: SettingKey = "appstores.apps"
    static let days: SettingKey = "appstores.days"
    static let concurrency: SettingKey = "appstores.concurrency"
    static let interval: SettingKey = "appstores.interval"
    static let color: SettingKey = "appstores.color"
    static let programStatus: SettingKey = "appstores.program_status"
    static let cache: SettingKey = "appstores.cache"

    static let keyID: SettingKey = "asc.key_id"
    static let issuerID: SettingKey = "asc.issuer_id"
    static let keyPath: SettingKey = "asc.key_path"
    static let vendorNumber: SettingKey = "asc.vendor_number"
    /// The private key itself. Only the environment sets it: a key does not belong in a
    /// settings file.
    static let key: SettingKey = "asc.key"
    /// Another tool's convention, so only the environment sets it.
    static let noColor: SettingKey = "no_color"

    /// What an `.appstores` file may set.
    static let inFiles: [SettingKey] = [
        .apps, .days, .concurrency, .interval, .color, .programStatus, .cache, .keyID, .issuerID,
        .keyPath, .vendorNumber,
    ]
}
