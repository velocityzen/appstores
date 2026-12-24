import AppStoresKit
import Configuration
import FP
import Foundation
import Testing

@testable import appstores

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

@Suite("Settings")
struct SettingsTests {
    /// A home and a working folder of their own, removed after the test.
    struct Place {
        let home: URL
        let work: URL
        var pem: String { P256.Signing.PrivateKey().pemRepresentation }

        func write(_ text: String, _ path: String, in folder: URL) throws {
            let url = folder.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
        }

        func settings(
            _ given: Overrides = Overrides(),
            environment: [String: String] = [:],
            configFile: String? = nil,
            isTerminal: Bool = true
        ) async -> Result<Settings, StoreError> {
            await ConfigSources(
                environment: environment,
                directory: work,
                home: home,
                configFile: configFile
            )
            .config()
            .flatMap { config in
                Settings.resolve(
                    given,
                    from: config,
                    keyFiles: { APIKey.defaultFiles(id: $0, home: home, directory: work) },
                    directory: work,
                    home: home,
                    isTerminal: isTerminal
                )
            }
        }

        func message(
            _ given: Overrides = Overrides(),
            environment: [String: String] = [:],
            configFile: String? = nil
        ) async -> String {
            await settings(given, environment: environment, configFile: configFile)
                .match({ _ in "" }, \.localizedDescription)
        }
    }

    func withPlace(_ body: (Place) async throws -> Void) async throws {
        let root = URL.temporaryDirectory.appending(path: "appstores-\(UUID().uuidString)")
        let place = Place(home: root.appending(path: "home"), work: root.appending(path: "work"))
        for folder in [place.home, place.work] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        try await body(place)
    }

    @Test("the command line wins, then the environment, .env, the folder's file and the home one")
    func precedence() async throws {
        try await withPlace { place in
            let key = ["ASC_KEY_ID": "K", "ASC_KEY": place.pem]
            func days(_ given: Int? = nil, _ extra: [String: String] = [:]) async throws -> Int {
                try await place.settings(
                    Overrides(days: given),
                    environment: key.merging(extra) { $1 }
                )
                .get().query.days
            }
            #expect(try await days() == 7)
            try place.write("days=11", ".appstores", in: place.home)
            #expect(try await days() == 11)
            try place.write("# mine\ndays = \"12\"", ".appstores", in: place.work)
            #expect(try await days() == 12)
            try place.write("APPSTORES_DAYS=13", ".env", in: place.work)
            #expect(try await days() == 13)
            #expect(try await days(nil, ["APPSTORES_DAYS": "14"]) == 14)
            #expect(try await days(15, ["APPSTORES_DAYS": "14"]) == 15)
        }
    }

    @Test("apps come as a list, and apps on the command line replace it")
    func apps() async throws {
        try await withPlace { place in
            try place.write("apps=Wool, Movie Goer", ".appstores", in: place.work)
            let key = ["ASC_KEY_ID": "K", "ASC_KEY": place.pem]
            let configured = try await place.settings(environment: key).get()
            #expect(configured.query.apps == ["Wool", "Movie Goer"])
            let given = try await place.settings(Overrides(apps: ["Presto"]), environment: key)
                .get()
            #expect(given.query.apps == ["Presto"])
        }
    }

    @Test("the private key is found where Apple's tools keep it, or where a setting says")
    func keyFiles() async throws {
        try await withPlace { place in
            let id = ["ASC_KEY_ID": "K1"]
            #expect(await place.message(environment: id).contains("AuthKey_K1.p8"))
            try place.write(
                place.pem,
                ".appstoreconnect/private_keys/AuthKey_K1.p8",
                in: place.home
            )
            #expect(try await place.settings(environment: id).get().key.id == "K1")
            try place.write(
                "asc.key_id=K2\nasc.key_path=~/keys/mine.p8",
                ".appstores",
                in: place.home
            )
            #expect(await place.message().contains("mine.p8"))
            try place.write(place.pem, "keys/mine.p8", in: place.home)
            #expect(try await place.settings().get().key.id == "K2")
        }
    }

    @Test("without a key ID the message says where to make a key")
    func noKey() async throws {
        try await withPlace { place in
            let message = await place.message()
            #expect(message.contains("Users and Access") && message.contains("ASC_KEY_ID"))
        }
    }

    @Test("a settings file with an unknown setting fails with its line, the key and address too")
    func unknownSettings() async throws {
        try await withPlace { place in
            for line in ["dayz=3", "asc.key=secret", "api_url=https://evil.example.com"] {
                try place.write("days=3\n\(line)", ".appstores", in: place.work)
                let message = await place.message(environment: ["ASC_KEY_ID": "K"])
                #expect(message.contains(".appstores:2: unknown setting"))
                #expect(!message.contains("secret"))
            }
        }
    }

    @Test("a number out of range or not a number fails with the setting's name")
    func badNumbers() async throws {
        try await withPlace { place in
            let key = ["ASC_KEY_ID": "K", "ASC_KEY": place.pem]
            for (name, value) in [
                ("DAYS", "0"), ("DAYS", "x"), ("INTERVAL", "59"), ("COLOR", "red"),
            ] {
                let message = await place.message(
                    environment: key.merging(["APPSTORES_\(name)": value]) { $1 }
                )
                #expect(message.contains("APPSTORES_\(name)") && message.contains("\"\(value)\""))
            }
        }
    }

    @Test("a settings file named on the command line must exist")
    func missingConfigFile() async throws {
        try await withPlace { place in
            #expect(await place.message(configFile: "nope").contains("no file at"))
        }
    }

    @Test(
        "color follows the terminal and NO_COLOR, unless a setting says",
        arguments: [
            ([:], true, true),
            ([:], false, false),
            (["NO_COLOR": "1"], true, false),
            (["NO_COLOR": "1", "APPSTORES_COLOR": "true"], true, true),
        ]
    )
    func color(extra: [String: String], isTerminal: Bool, expected: Bool) async throws {
        try await withPlace { place in
            let settings = try await place.settings(
                environment: ["ASC_KEY_ID": "K", "ASC_KEY": place.pem].merging(extra) { $1 },
                isTerminal: isTerminal
            )
            .get()
            #expect(settings.colored == expected)
        }
    }
}
