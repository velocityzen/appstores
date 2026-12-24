import FP
import Foundation
import HegelTesting
import Testing

@testable import appstores

@Suite("Settings file properties", .hegel)
struct SettingsFileProperties {
    /// A value as a person writes one: any text on one line, `=` and `#` included.
    static let values: Gen<String> = Gen<String>.oneOf(
        .element(of: ["", "7", "Acorn, Harbor", "a=b", "#1", "\"", "it's", "~/keys/a b.p8"]),
        .string(of: .characters("aZ09 =#\"',~/.é"), count: 0...8)
    )
    .map { $0.trimmingCharacters(in: .whitespaces) }

    /// Each setting has the value of its last line, whatever the spaces around names and
    /// values, the comments and the blank lines between, and the quotes around a value.
    @Test(.hegel(testCases: 500))
    func readsBack() throws {
        try property(reaching: ["set twice", "in quotes"]) { tc in
            let lines = try #draw(
                .array(
                    of: Gen { tc in
                        (
                            key: try tc.draw(.element(of: SettingKey.inFiles.map(\.fileName))),
                            value: try tc.draw(Self.values),
                            quote: try tc.draw(.element(of: ["\"", "'"])),
                            space: try tc.draw(.element(of: ["", " ", "\t"])),
                            before: try tc.draw(.element(of: ["", "\n", "# days=99\n", "  # x\n"]))
                        )
                    },
                    count: 0...6
                ),
                from: tc
            )
            let text = lines.map { line in
                "\(line.before)\(line.space)\(line.key)\(line.space)=\(line.space)"
                    + "\(line.quote)\(line.value)\(line.quote)\(line.space)\n"
            }
            .joined()
            var expected: [String: String] = [:]
            for line in lines {
                if expected[line.key] != nil { try tc.event("set twice") }
                if !line.value.isEmpty { try tc.event("in quotes") }
                expected[line.key] = line.value
            }
            let read = try SettingsFile.parse(text, path: "f").get()
            #expect(
                Dictionary(uniqueKeysWithValues: read.map { ($0.key.fileName, $0.value) })
                    == expected
            )
        }
    }

    /// A line that is not `key=value`, or names no setting, fails with the number of that line,
    /// and a name is one only when it is spelled in full.
    @Test(.hegel(testCases: 300))
    func badLine() throws {
        try property { tc in
            let before = try #draw(
                .array(of: .element(of: ["", "days=3", "# x"]), count: 0...5),
                from: tc
            )
            let bad = try #draw(
                .element(of: [
                    "days", "day=3", "dayss=3", "DAYS=3", "=3", "asc.key=x", "appstores.days=3",
                    "days 3",
                    "api_url=https://example.com",
                ]),
                from: tc
            )
            let after = try #draw(.element(of: ["", "\ndays=4"]), from: tc)
            let text = (before + [bad]).joined(separator: "\n") + after
            let message = SettingsFile.parse(text, path: "f").match(
                { _ in "read" },
                \.localizedDescription
            )
            #expect(message.contains("f:\(before.count + 1):"), "\(message)")
        }
    }

    /// A value of `true` or `false` is one in every case and in no other spelling.
    @Test(.hegel(testCases: 300))
    func bools() throws {
        try property(reaching: ["true", "false", "neither"]) { tc in
            let word = try #draw(
                .oneOf(
                    .element(of: ["true", "yes", "on", "1", "false", "no", "off", "0"]),
                    .string(of: .characters("truefalsnoy01 "), count: 0...5)
                ),
                from: tc
            )
            let isShouted = try #draw(.bool(), from: tc)
            let read = Config.bool(isShouted ? word.uppercased() : word)
            let expected: Bool? =
                ["true", "yes", "on", "1"].contains(word)
                ? true : ["false", "no", "off", "0"].contains(word) ? false : nil
            try tc.event(expected.map { "\($0)" } ?? "neither")
            #expect(read == expected)
        }
    }

    /// A path means what a shell takes it for: `~` alone or before a `/` is the home folder, a
    /// `/` at the start is the root, and any other path starts in the working folder.
    @Test(.hegel(testCases: 300))
    func paths() throws {
        try property(reaching: ["home", "root", "working folder"]) { tc in
            let start = try #draw(.element(of: ["~", "~/", "/", "", "./", "~a/"]), from: tc)
            let drawn = try #draw(
                .array(of: .string(of: .characters("aZ9 é~_%"), count: 1...4), count: 0...3),
                from: tc
            )
            // `~` stands alone here, and an empty path is no path.
            let parts = start == "~" ? [] : start.isEmpty && drawn.isEmpty ? ["a"] : drawn
            let rest = parts.joined(separator: "/")
            // A first part that is only `~` is the home folder too, which `~` and `~/` cover.
            guard !(start.isEmpty && parts.first == "~") else { return }
            let file = Settings.file(
                start + rest,
                directory: URL(filePath: "/work"),
                home: URL(filePath: "/home/me")
            )
            let isHome = start == "~" || start == "~/"
            try tc.event(isHome ? "home" : start == "/" ? "root" : "working folder")
            let base =
                isHome ? "/home/me" : start == "/" ? "" : start == "~a/" ? "/work/~a" : "/work"
            let expected = parts.isEmpty ? base : base + "/" + rest
            let path = file.standardized.path(percentEncoded: false)
            #expect(path.trimmingSuffix { $0 == "/" } == expected[...])
        }
    }
}

extension String {
    fileprivate func trimmingSuffix(while isPart: (Character) -> Bool) -> Substring {
        var text = self[...]
        while let last = text.last, isPart(last) { text.removeLast() }
        return text
    }
}
