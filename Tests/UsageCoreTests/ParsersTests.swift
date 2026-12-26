import Foundation
import Testing
@testable import UsageCore

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

/// Window lengths: 5 hours and a week.
private let h5: TimeInterval? = 5 * 3600
private let wk: TimeInterval? = 7 * 86400

@Suite struct ClaudeParserTests {
    @Test func parsesLimitsArrayIncludingScopedModel() throws {
        let r = try Parsers.claude(fixture("claude_usage"), plan: "Max 5x")
        #expect(r.windows.map(\.title) == ["5 hours", "Week", "Week · Fable"])
        #expect(r.windows.map(\.id) == ["claude-session", "claude-weekly_all", "claude-weekly_scoped-Fable"])
        #expect(r.windows[0].used == 0.19)
        #expect(r.windows[0].isShort)
        #expect(r.windows[1].used == 0.35)
        #expect(!r.windows[1].isShort)
        #expect(r.windows[0].resetsAt == ISO8601DateFormatter().date(from: "2026-10-18T14:19:59Z"))
        #expect(r.windows.map(\.duration) == [h5, wk, wk])
        #expect(r.plan == "Max 5x")
    }

    @Test func freeResetsGroupedByKindWithOwnExpiry() throws {
        let r = try Parsers.claude(fixture("claude_usage_resets"), plan: nil)
        let date = { ISO8601DateFormatter().date(from: $0) }
        // As on claude.ai/settings/usage: a full reset until Dec 10 and two Fable ones until Mar 9.
        #expect(r.freeResets == [FreeResets(kind: .full, count: 1, nextExpiry: date("2026-12-10T22:00:00Z")),
                                 FreeResets(kind: .fable, count: 2, nextExpiry: date("2027-03-09T07:59:00Z"))])
        #expect(try Parsers.claude(fixture("claude_usage"), plan: nil).freeResets.isEmpty)
    }

    @Test func pausedUsedOrIneligibleResetsAreSkipped() throws {
        func resets(_ status: String) throws -> [FreeResets] {
            let json = #"{"five_hour":{"utilization":1,"resets_at":null},"cedar_ember":"# + status + "}"
            return try Parsers.claude(Data(json.utf8), plan: nil).freeResets
        }
        #expect(try resets(#"{"eligible":false,"ineligible_reason":"surface","grants":[]}"#).isEmpty)
        #expect(try resets(#"{"eligible":true,"grants":[{"resets_left":0,"ends_at":"2026-12-10T22:00:00+00:00"},"#
                           + #"{"resets_left":2,"paused":true,"ends_at":"2026-12-01T00:00:00+00:00"}]}"#).isEmpty)
        #expect(try resets(#"{"eligible":true,"grants":[{"resets_left":0,"type":"full","ends_at":"2026-12-01T00:00:00+00:00"},"#
                           + #"{"resets_left":2,"type":"full","ends_at":"2027-03-09T07:59:00+00:00"}]}"#)
                == [FreeResets(kind: .full, count: 2, nextExpiry: ISO8601DateFormatter().date(from: "2027-03-09T07:59:00Z"))])
        #expect(try resets(#"{"eligible":true,"grants":[{"resets_left":9223372036854775807,"type":"full"},"#
                           + #"{"resets_left":1e300,"type":"full"}]}"#)
                == [FreeResets(kind: .full, count: 2000, nextExpiry: nil)])
    }

    @Test func resetKindFollowsClaudeCode() {
        func kind(_ grant: [String: Any]) -> FreeResets.Kind { Parsers.claudeResetKind(grant) }
        #expect(kind(["gives_back_weekly": true, "type": "full"]) == .fable)
        #expect(kind(["type": "weekly"]) == .weekly)
        #expect(kind(["clears": ["five_hour"]]) == .session)
        #expect(kind(["clears": ["seven_day"]]) == .weekly)
        #expect(kind(["clears": ["five_hour", "seven_day"]]) == .full)
        #expect(kind(["type": "new_kind"]) == .any)
        #expect(kind(["clears": ["new_limit"]]) == .any)
    }

    @Test func cliVersionFromInstalledPath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("claude-test-\(UUID().uuidString)")
        let versions = dir.appendingPathComponent("versions")
        try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let binary = versions.appendingPathComponent("2.3.4")
        FileManager.default.createFile(atPath: binary.path, contents: Data(), attributes: [.posixPermissions: 0o755])
        let link = dir.appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: binary)
        #expect(ClaudeSource.cliVersion(candidates: [link.path]) == "2.3.4")
        #expect(ClaudeSource.cliVersion(candidates: [dir.appendingPathComponent("none").path]) == "2.1.332")
    }

    @Test func fallsBackToNamedWindows() throws {
        let json = #"{"five_hour":{"utilization":12.5,"resets_at":"2026-10-18T14:20:00.394710+00:00"},"seven_day":null}"#
        let r = try Parsers.claude(Data(json.utf8), plan: nil)
        #expect(r.windows.count == 1)
        #expect(r.windows[0].used == 0.125)
        #expect(r.windows[0].isShort)
    }

    @Test func emptyResponseIsError() {
        #expect(throws: UsageError.self) { try Parsers.claude(Data("{}".utf8), plan: nil) }
    }

    @Test func planName() {
        #expect(Parsers.claudePlan(subscription: "max", tier: "default_claude_max_5x") == "Max 5x")
        #expect(Parsers.claudePlan(subscription: "pro", tier: nil) == "Pro")
        #expect(Parsers.claudePlan(subscription: nil, tier: "x") == nil)
    }
}

@Suite struct CodexParserTests {
    @Test func parsesPrimaryAndSecondary() throws {
        let r = try Parsers.codex(fixture("codex_ratelimits"))
        #expect(r.windows.map(\.title) == ["5 hours", "Week"])
        #expect(r.windows[0].used == 0.44)
        #expect(r.windows[0].isShort)
        #expect(r.windows[1].used == 0.22)
        #expect(r.windows[1].resetsAt == Date(timeIntervalSince1970: 1792875605))
        #expect(r.windows.map(\.duration) == [h5, wk])
        #expect(r.plan == "Plus")
    }

    @Test func freeResetsCountAndNearestExpiry() throws {
        let r = try Parsers.codex(fixture("codex_ratelimits"))
        #expect(r.freeResets == [FreeResets(count: 3, nextExpiry: Date(timeIntervalSince1970: 1792703236))])
    }

    @Test func noAvailableFreeResetsIsNil() throws {
        let json = #"""
        {"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":1,"windowDurationMins":300,"resetsAt":1}},
         "rateLimitResetCredits":{"credits":[{"status":"used","expiresAt":5}]}}}
        """#
        #expect(try Parsers.codex(Data(json.utf8)).freeResets.isEmpty)
    }

    @Test func extraLimitGetsPrefix() throws {
        let json = #"""
        {"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":300,"resetsAt":1}},
         "rateLimitsByLimitId":{"codex":{"limitId":"codex"},
           "spark":{"limitId":"spark","limitName":"Spark","secondary":{"usedPercent":50,"windowDurationMins":10080,"resetsAt":2}}}}}
        """#
        let r = try Parsers.codex(Data(json.utf8))
        #expect(r.windows.map(\.title) == ["5 hours", "Week · Spark"])
    }

    @Test func rpcErrorIsSurfaced() {
        let json = #"{"id":2,"error":{"code":-32000,"message":"not logged in"}}"#
        #expect(throws: UsageError.message("not logged in")) { try Parsers.codex(Data(json.utf8)) }
    }
}

@Suite struct AgyParserTests {
    @Test func parsesGroupsAndConvertsRemainingToUsed() throws {
        let r = try Parsers.agy(fixture("agy_usage"))
        #expect(r.windows.count == 5)
        #expect(r.windows.map(\.group) == ["Gemini", "Gemini", "Claude and GPT", "Claude and GPT", "Argon"])
        #expect(r.windows.map(\.title) == ["5 hours", "Week", "5 hours", "Week", "Week"])
        let argon = r.windows[4]
        #expect(abs(argon.used - 0.8994) < 0.001)
        #expect(argon.resetsAt == ISO8601DateFormatter().date(from: "2026-10-24T00:16:04Z"))
        #expect(r.windows[0].isShort && !r.windows[1].isShort)
        #expect(abs(r.windows[0].used - 0.0159) < 0.001)
        #expect(r.windows.map(\.duration) == [h5, wk, h5, wk, wk])
    }

    @Test func missingCommandDataIsError() {
        #expect(throws: UsageError.self) { try Parsers.agy(Data(#"{"status":"ERROR"}"#.utf8)) }
    }

    @Test func disabledBucketsAreSkipped() throws {
        func answer(_ disabled: Bool) -> Data {
            Data(#"""
                {"command": {"data": {"groups": [{"name": "Gemini models", "buckets": [
                 {"id": "w", "window": "weekly", "remaining_fraction": 0.25, "disabled": \#(disabled)},
                 {"id": "s", "window": "5h", "remaining_fraction": 0.5, "disabled": false}]}]}}}
                """#.utf8)
        }
        #expect(try Parsers.agy(answer(true)).windows.map(\.id) == ["agy-s"])
        #expect(try Parsers.agy(answer(false)).windows.map(\.id) == ["agy-s", "agy-w"])
        // Nothing but disabled ones: an error, not an empty list.
        let none = #"{"command": {"data": {"groups": [{"name": "x", "buckets": [{"window": "5h", "remaining_fraction": 1, "disabled": true}]}]}}}"#
        #expect(throws: UsageError.message("no limit windows in the response")) { try Parsers.agy(Data(none.utf8)) }
    }

    /// Invariant 10: without a bucket id the window id is the English title, as saved by earlier versions,
    /// whatever the language.
    @Test func fallbackIDIgnoresTheLanguage() throws {
        let json = #"""
            {"command": {"data": {"groups": [{"name": "Claude and GPT models",
             "buckets": [{"window": "5h", "remaining_fraction": 0.5}, {"window": "weekly", "remaining_fraction": "NaN"}]}]}}}
            """#
        let r = try Parsers.agy(Data(json.utf8))
        #expect(r.windows.map(\.id) == ["agy-Claude and GPT-5h"])  // "NaN" is no number: skipped
        #expect(Parsers.agyGroupTitle("Gemini models", translated: false) == "Gemini")
    }

    @Test func nonFiniteNumbersAreNone() {
        #expect(Parsers.number("NaN") == nil)
        #expect(Parsers.number("inf") == nil)
        #expect(Parsers.number(NSNumber(value: Double.infinity)) == nil)
        #expect(Parsers.number("0.25") == 0.25)
    }
}

@Suite struct WindowLogicTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func passedResetMeansEmpty() {
        let w = LimitWindow(id: "a", title: "t", used: 0.8, resetsAt: now.addingTimeInterval(-1), isShort: true)
        #expect(w.used(at: now) == 0)
        let future = LimitWindow(id: "b", title: "t", used: 0.8, resetsAt: now.addingTimeInterval(60), isShort: true)
        #expect(future.used(at: now) == 0.8)
    }

    @Test func paceIsElapsedShareOfWindow() {
        let w = LimitWindow(id: "a", title: "t", used: 0.5, resetsAt: now.addingTimeInterval(3600), isShort: true,
                            duration: 4 * 3600)
        #expect(w.pace(at: now) == 0.75)
        // The reset passed and the length is unknown: no marker.
        #expect(w.pace(at: now.addingTimeInterval(3601)) == nil)
        #expect(LimitWindow(id: "b", title: "t", used: 0.5, resetsAt: now.addingTimeInterval(60), isShort: true)
            .pace(at: now) == nil)
    }

    @Test func usedIsClamped() {
        #expect(LimitWindow(id: "a", title: "t", used: 1.4, resetsAt: nil, isShort: true).used == 1)
        #expect(LimitWindow(id: "a", title: "t", used: -0.1, resetsAt: nil, isShort: true).used == 0)
    }

    @Test func formats() {
        #expect(Format.resetIn(now.addingTimeInterval(3 * 86400 + 4 * 3600), now: now) == "in 3d 4h")
        #expect(Format.resetIn(now.addingTimeInterval(72 * 60), now: now) == "in 1h 12m")
        #expect(Format.resetIn(now.addingTimeInterval(4 * 60 + 1), now: now) == "in 5m")
        #expect(Format.resetIn(now.addingTimeInterval(8 * 86400 + 21 * 3600), now: now, days: true) == "in 8d")
        #expect(Format.resetIn(now.addingTimeInterval(72 * 60), now: now, days: true) == "in 1h 12m")
        #expect(Format.resetIn(now.addingTimeInterval(10), now: now) == "in 1m")
        // Round boundaries: no "0h" or "0m" tail, and the last minutes round up to the next unit.
        #expect(Format.resetIn(now.addingTimeInterval(86400), now: now) == "in 1d")
        #expect(Format.resetIn(now.addingTimeInterval(86400 - 30), now: now) == "in 1d")
        #expect(Format.resetIn(now.addingTimeInterval(86400 + 59 * 60), now: now) == "in 1d")
        #expect(Format.resetIn(now.addingTimeInterval(2 * 3600), now: now) == "in 2h")
        #expect(Format.resetIn(now.addingTimeInterval(2 * 3600 - 30), now: now) == "in 2h")
        #expect(Format.resetIn(now.addingTimeInterval(86400), now: now, days: true) == "in 1d")
        #expect(Format.resetIn(now, now: now) == "reset")
        #expect(Format.resetIn(now.addingTimeInterval(-5), now: now) == "reset")
        #expect(Format.percent(0.0074) == "1%")
        #expect(Format.ago(now.addingTimeInterval(-300), now: now) == "5 min ago")
    }
}
