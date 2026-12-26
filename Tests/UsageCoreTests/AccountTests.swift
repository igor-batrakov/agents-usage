import Foundation
import Testing
@testable import UsageCore

@Suite struct AccountTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    private func snapshot(_ windows: [LimitWindow]) -> Snapshot {
        Snapshot(report: UsageReport(windows: windows, plan: nil))
    }

    private let windows = [
        LimitWindow(id: "5h-a", title: "5h", used: 0.2, resetsAt: nil, isShort: true),
        LimitWindow(id: "5h-b", title: "5h b", used: 0.4, resetsAt: nil, isShort: true),
        LimitWindow(id: "week", title: "week", used: 0.9, resetsAt: nil, isShort: false),
    ]

    @Test func barIsMaxOfShortWindowsByDefault() {
        let a = Account(kind: .agy)
        #expect(a.barUsed(snapshot(windows), at: now) == 0.4)
        #expect(a.maxUsed(snapshot(windows), at: now) == 0.9)
        #expect(a.barUsed(Snapshot(), at: now) == nil)
    }

    @Test func chosenBarWindowWins() {
        let a = Account(kind: .agy, barWindowID: "week")
        #expect(a.barUsed(snapshot(windows), at: now) == 0.9)
        // The selected window disappeared from the response: fall back to auto.
        let gone = Account(kind: .agy, barWindowID: "nope")
        #expect(gone.barUsed(snapshot(windows), at: now) == 0.4)
    }

    @Test func hiddenWindowsDoNotCount() {
        let a = Account(kind: .agy, hiddenWindows: ["week", "5h-b"])
        #expect(a.visibleWindows(snapshot(windows)).map(\.id) == ["5h-a"])
        #expect(a.maxUsed(snapshot(windows), at: now) == 0.2)
        #expect(a.barUsed(snapshot(windows), at: now) == 0.2)
    }

    @Test func withoutShortWindowsBarUsesAll() {
        let a = Account(kind: .agy)
        let only = [LimitWindow(id: "w", title: "w", used: 0.7, resetsAt: nil, isShort: false)]
        #expect(a.barUsed(snapshot(only), at: now) == 0.7)
    }

    @Test func usageURLOverrideAndDefault() {
        #expect(Account(kind: .claude).resolvedUsageURL?.absoluteString == "https://claude.ai/settings/usage")
        #expect(Account(kind: .claude, usageURL: "https://example.com/u").resolvedUsageURL?.absoluteString
                == "https://example.com/u")
        #expect(Account(kind: .claude, usageURL: "").resolvedUsageURL?.absoluteString == "https://claude.ai/settings/usage")
        #expect(Account(kind: .agy).resolvedUsageURL == nil)
    }

    @Test func codableRoundTrip() throws {
        let list = [
            Account(kind: .claude, name: "Work", configDir: "~/.claude-work", hiddenWindows: ["x"], barWindowID: "y",
                    usageURL: "https://e.x", onPanel: false),
            Account(kind: .agy, enabled: false),
        ]
        let decoded = try JSONDecoder().decode([Account].self, from: JSONEncoder().encode(list))
        #expect(decoded == list)
    }
}

@Suite struct CatalogTests {
    @Test func defaultAccountsForInstalledOnly() {
        let accounts = Catalog.defaultAccounts(installed: { [.claude, .agy].contains($0) })
        #expect(accounts.map(\.kind) == [.claude, .agy])
        #expect(accounts.filter { !$0.enabled }.isEmpty)
        #expect(accounts.map(\.name) == ["Claude Code", "Antigravity"])
    }

    @Test func multipleAccountsOnlyWhereSupported() {
        let existing = [Account(kind: .claude), Account(kind: .agy)]
        #expect(Catalog.canAdd(.claude, to: existing))
        #expect(Catalog.canAdd(.codex, to: existing))
        #expect(!Catalog.canAdd(.agy, to: existing))
    }

    @Test func claudeKeychainServiceName() {
        #expect(ClaudeSource.keychainService(configDir: nil) == "Claude Code-credentials")
        // printf '%s' /Users/test/.claude-work | shasum -a 256 → 03abf0ee…
        #expect(ClaudeSource.keychainService(configDir: "/Users/test/.claude-work") == "Claude Code-credentials-03abf0ee")
    }

    @Test func trailingSlashVariantIsTried() {
        #expect(ClaudeSource.keychainServices(configDir: nil) == ["Claude Code-credentials"])
        #expect(ClaudeSource.keychainServices(configDir: "/Users/test/.claude-work")
                == ["Claude Code-credentials-03abf0ee"])
        let withSlash = ClaudeSource.keychainServices(configDir: "/Users/test/.claude-work/")
        #expect(withSlash.count == 2)
        #expect(withSlash.last == "Claude Code-credentials-03abf0ee")
    }

    @Test func everyKeychainAccountIsAsked() {
        let name = "Claude Code-credentials"
        #expect(ClaudeSource.keychainQueries(configDir: nil, user: "test") == [
            ["find-generic-password", "-s", name, "-a", "test", "-w"],
            ["find-generic-password", "-s", name, "-a", "unknown", "-w"],
            ["find-generic-password", "-s", name, "-w"],
        ])
        // Both spellings of the directory, three queries each.
        #expect(ClaudeSource.keychainQueries(configDir: "/Users/test/.claude-work/", user: "test").count == 6)
    }

    @Test func credentialsFileFollowsConfigDir() {
        #expect(ClaudeSource.credentialsFile(configDir: nil).path == NSHomeDirectory() + "/.claude/.credentials.json")
        #expect(ClaudeSource.credentialsFile(configDir: "/Users/test/.claude-work/").path
                == "/Users/test/.claude-work/.credentials.json")
    }

    @Test func freshestClaudeSignInWins() {
        func entry(_ token: String, _ expiresAt: Int?) -> Data {
            let expiry = expiresAt.map { ",\"expiresAt\":\($0)" } ?? ""
            return Data("{\"claudeAiOauth\":{\"accessToken\":\"\(token)\"\(expiry)}}".utf8)
        }
        func token(_ stored: [Data]) -> String? { ClaudeSource.freshest(stored)?.creds["accessToken"] as? String }

        #expect(token([entry("keychain", 1000), entry("file", 2000)]) == "file")
        #expect(token([entry("keychain", 2000), entry("file", 1000)]) == "keychain")
        #expect(token([entry("keychain", 1000), entry("file", 1000)]) == "keychain")
        #expect(token([entry("keychain", nil), entry("file", 1000)]) == "keychain")
        // Broken entries and ones without a token do not hide a good one.
        #expect(token([Data("{\"mcpOAuth\":{}}".utf8), Data("oops".utf8), entry("", 9000), entry("file", 1000)]) == "file")
        let badExpiry = Data(#"{"claudeAiOauth":{"accessToken":"bad","expiresAt":"invalid"}}"#.utf8)
        #expect(token([entry("keychain", 1000), badExpiry]) == "keychain")
        #expect(token([]) == nil)
    }

    @Test func tildeAndEmptyConfigDir() {
        #expect(expandedDir(nil) == nil)
        #expect(expandedDir("  ") == nil)
        #expect(expandedDir("~/.claude-work") == NSHomeDirectory() + "/.claude-work")
    }
}
