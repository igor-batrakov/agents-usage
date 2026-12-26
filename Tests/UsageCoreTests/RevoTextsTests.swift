import Foundation
import Testing
@testable import UsageCore

/// The texts of the Review chain tab and the popover line, on made-up chains.
@Suite struct RevoTextsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func block(_ id: String, _ engine: String = "codex", _ model: String = "default", required: Bool = false,
                       on: Bool = true, takesOver: String = RevoTakesOver.anyFail, project: String? = nil) -> RevoBlock {
        var b = RevoBlock(id: id, engine: engine, model: model, effort: "high", on: on,
                          role: required ? RevoRole.required : RevoRole.fallback,
                          takesOver: required ? RevoTakesOver.none : takesOver)
        b.project = project
        return b
    }

    private func engines() throws -> [String: RevoEngine] {
        let json = #"""
            [{"name": "codex", "display": "Codex CLI", "vendor": "Codex", "efforts": ["low", "high"], "models": ["default", "gpt-a", "gpt-b"],
              "unusable": ["gpt-odd"], "custom_model": true, "model_pattern": "^[a-z0-9-]+$", "installed": true},
             {"name": "claude", "display": "Claude", "efforts": ["high"], "models": ["default"], "custom_model": false, "installed": false},
             {"name": "agy", "display": "Gemini", "vendor": "Gemini", "efforts": ["high"], "models": ["default"], "custom_model": false,
              "installed": true},
             {"name": "vertex", "display": "Gemini Vertex", "vendor": "Gemini", "efforts": ["high"], "models": ["default"],
              "custom_model": false, "installed": true, "block_fields": ["project"], "project_pattern": "^[a-z][a-z0-9-]+$",
              "projects": [{"id": "review-1", "name": "Review"}, {"id": "same", "name": "same"}]}]
            """#
        let list = try JSONDecoder().decode([RevoEngine].self, from: Data(json.utf8))
        return Dictionary(uniqueKeysWithValues: list.map { ($0.name, $0) })
    }

    /// A chain as `revo ls` reports it; `limits` are seconds from `now`.
    private func chain(_ blocks: [RevoBlock], limits: [String: TimeInterval] = [:]) throws -> RevoChain {
        var c = try JSONDecoder().decode(RevoChain.self, from: Data(#"{"config_path": "/c", "config_rev": "r", "chain": []}"#.utf8))
        c.chain = blocks
        c.state = limits.mapValues { RevoBlockState(limitUntil: Int(now.timeIntervalSince1970 + $0), active: true) }
        return c
    }

    private func texts(_ blocks: [RevoBlock] = [], limits: [String: TimeInterval] = [:]) throws -> RevoTexts {
        try RevoTexts(engines: engines(), loaded: chain(blocks, limits: limits), known: [blocks])
    }

    private func diff(_ json: String) throws -> RevoDiff { try JSONDecoder().decode(RevoDiff.self, from: Data(json.utf8)) }

    // MARK: Names

    @Test func engineNamesBeforeAndAfterLoading() throws {
        let empty = RevoTexts(engines: [:], loaded: nil, known: [])
        #expect(["codex", "claude", "agy", "gemini", "vertex", "new"].map(empty.engineName)
                == ["Codex", "Claude Code", "Gemini", "Gemini", "Gemini", "new"])
        // The vendor revo reports; an older revo gives only `display`.
        #expect(try texts().engineName("codex") == "Codex")
        #expect(try texts().engineName("claude") == "Claude")
    }

    @Test func nameTellsBlocksOfOneVendorApart() throws {
        let t = try texts()
        let a = block("a", "codex", "gpt-a"), b = block("b", "codex", "gpt-b"), twin = block("c", "codex", "gpt-a")
        #expect(t.name(a) == "Codex")
        #expect(t.name(a, among: [a, block("x", "agy")]) == "Codex")
        #expect(t.name(a, among: [a, b]) == "Codex · gpt-a")
        #expect(t.name(a, among: [a, b, twin]) == "Codex · gpt-a (a)")
        // A block not applied yet has a temporary id: never shown.
        let new = block(RevoDraft.newID(), "codex", "gpt-a")
        #expect(t.name(new, among: [a, new]) == "Codex · gpt-a")
        // Two engines of one vendor are twins too.
        let gemini = block("g", "agy"), vertex = block("v", "vertex")
        #expect(t.name(vertex, among: [gemini, vertex]) == "Gemini · default (v)")
    }

    @Test func blockNameTakesTheFirstListThatHasIt() throws {
        let draft = [block("a", "codex", "gpt-a")], applied = [block("a", "agy"), block("old", "claude")]
        let t = try RevoTexts(engines: engines(), loaded: nil, known: [draft, applied])
        #expect(t.blockName("a") == "Codex")
        #expect(t.blockName("old") == "Claude")
        #expect(t.blockName("gone") == "gone")
    }

    @Test func projectNames() throws {
        let t = try texts()
        #expect(t.projectName(nil, engine: "vertex") == "default (gcloud)")
        #expect(t.projectName("review-1", engine: "vertex") == "Review — review-1")
        #expect(t.projectName("same", engine: "vertex") == "same")
        #expect(t.projectName("other", engine: "vertex") == "other")
        #expect(t.projectName("review-1", engine: "codex") == "review-1")
    }

    // MARK: Note

    private func note(_ blocks: [RevoBlock], _ index: Int = 0, limits: [String: TimeInterval] = [:]) throws -> String? {
        try texts(blocks, limits: limits).note(index, in: blocks, now: now).map { ($0.warning ? "! " : "") + $0.text }
    }

    @Test func noteOfAHealthyChain() throws {
        let blocks = [block("a", required: true), block("b", "agy"), block("c", "agy", on: false)]
        #expect(try note(blocks, 0) == nil)
        #expect(try note(blocks, 1) == "↳ for Codex")
        #expect(try note(blocks, 2) == nil)   // disabled: covers nobody
    }

    @Test func noteWarnings() throws {
        let fallback = block("f", "agy")
        #expect(try note([block("a", required: true), fallback], limits: ["a": 7200]) == "! limit, resets in 2h")
        #expect(try note([block("a", required: true), fallback], limits: ["a": -1]) == nil)   // the reset has passed
        #expect(try note([block("a", "claude", required: true), fallback]) == "! CLI not found")
        #expect(try note([block("a", "codex", "gpt-odd", required: true), fallback]) == "! model has no effort levels revo passes")
        #expect(try note([block("a", "codex", "Bad Name", required: true), fallback]) == "! invalid model name")
        #expect(try note([block("a", "vertex", required: true, project: "Bad!"), fallback]) == "! invalid project ID")
        #expect(try note([block("a", "vertex", required: true, project: "review-1"), fallback]) == nil)
        #expect(try note([fallback, block("a", required: true)]) == "! never runs: no required reviewer above it")
        #expect(try note([block("a", required: true)]) == "! no fallback below it")
        // Several at once, in this order.
        #expect(try note([block("a", "claude", required: true)], limits: ["a": 60])
                == "! limit, resets in 1m · CLI not found · no fallback below it")
    }

    @Test func noteWithoutEnginesDoesNotGuess() throws {
        let blocks = [block("a", "codex", "Bad Name", required: true), block("b", "agy")]
        let t = RevoTexts(engines: [:], loaded: nil, known: [])
        #expect(t.note(0, in: blocks, now: now) == nil)
        #expect(t.note(1, in: blocks, now: now)?.text == "↳ for Codex")
    }

    // MARK: Confirmation

    @Test func describesARealDiff() throws {
        let result: RevoApplyResult = try Revo.decode((0, fixture("revo_apply_check")))
        let loaded: RevoChain = try Revo.decode((0, fixture("revo_ls")))
        // As in the tab: the draft first (the new block still has its temporary id there), then the applied chain.
        let draft = loaded.chain.filter { $0.id != "astra" } + [block(RevoDraft.newID(), "claude", "claude-opus-5-5", required: true)]
        let t = RevoTexts(engines: [:], loaded: loaded, known: [draft, loaded.chain, result.diff.added])
        let codex = try #require(loaded.chain.first { $0.id == "astra" }).model
        #expect(t.describe(result.diff) == [
            "Remove Codex · \(codex)",
            "Add Claude Code: claude-opus-5-5, high, required",
            "Order: Codex → Gemini → Claude Code · claude-fable-5-1 → Claude Code",
            "Claude Code · claude-fable-5-1: steps in if it gives no review",
            "No review from a required reviewer: commit with a note",
        ])
    }

    @Test func describesEveryBlockField() throws {
        let t = try texts([block("a", required: true), block("v", "vertex")])
        func line(_ field: String, _ old: String, _ new: String, id: String = "a") throws -> [String] {
            t.describe(try diff(#"{"changes": [{"id": "\#(id)", "field": "\#(field)", "old": \#(old), "new": \#(new)}]}"#))
        }
        #expect(try line("on", "false", "true") == ["Codex: turn on"])
        #expect(try line("on", "true", "false") == ["Codex: turn off"])
        #expect(try line("model", #""default""#, #""gpt-b""#) == ["Codex: model default → gpt-b"])
        #expect(try line("effort", #""low""#, #""high""#) == ["Codex: effort low → high"])
        #expect(try line("role", #""required""#, #""fallback""#) == ["Codex: required → fallback"])
        #expect(try line("takes_over", #""any_fail""#, #""limit""#) == ["Codex: steps in if it hits a limit"])
        // Becoming required sets `-`: the role line says it.
        #expect(try line("takes_over", #""limit""#, #""-""#) == [])
        #expect(try line("project", "null", #""review-1""#, id: "v")
                == ["Gemini: Google Cloud project default (gcloud) → Review — review-1"])
        #expect(try line("project", #""other""#, "null", id: "v") == ["Gemini: Google Cloud project other → default (gcloud)"])
        // A field this version does not know is still shown, not hidden.
        #expect(try line("future", "null", "5") == ["Codex: future — → 5"])
    }

    @Test func describesSettings() throws {
        func line(_ field: String, _ old: String, _ new: String) throws -> [String] {
            try texts().describe(diff(#"{"settings": [{"field": "\#(field)", "old": \#(old), "new": \#(new)}]}"#))
        }
        #expect(try line("review_rounds", "2", "3") == ["Review rounds: 2 → 3"])
        #expect(try line("review_timeout_min", "30", "45") == ["Review time limit: 30 → 45 min"])
        #expect(try line("lang", "null", #""ru""#) == ["Review language: System default → Русский"])
        #expect(try line("missing_review", #""note""#, #""ask""#) == ["No review from a required reviewer: wait for my decision"])
        #expect(try line("future", "1", "true") == ["future: 1 → true"])
    }

    @Test func describesAnAddedBlockWithItsProject() throws {
        let d = try diff(#"""
            {"added": [{"id": "v", "engine": "vertex", "model": "default", "effort": "high", "on": true, "role": "fallback",
                        "takes_over": "limit", "project": "review-1"}]}
            """#)
        #expect(try texts().describe(d) == ["Add Gemini: default, high, fallback, if it hits a limit",
                                            "Gemini: Google Cloud project Review — review-1"])
        #expect(try texts().describe(diff("{}")) == [])
    }

    // MARK: Popover line

    @Test func limitedReviewersWithTheirFallback() throws {
        let blocks = [block("a", required: true), block("b", "agy"), block("d", "claude", required: true)]
        let limited = try chain(blocks, limits: ["a": 3600, "b": -60, "d": 7200]).limitedReviewers(now: now)
        #expect(limited.map(\.required.id) == ["a", "d"])
        #expect(limited.map(\.until) == [now.addingTimeInterval(3600), now.addingTimeInterval(7200)])
        #expect(limited.map { $0.by?.id } == ["b", nil])   // b is above d and its own limit is over
        // A fallback on a limit is not a missing reviewer.
        #expect(try chain(blocks, limits: ["b": 3600]).limitedReviewers(now: now).isEmpty)
        #expect(try chain(blocks).limitedReviewers(now: now).isEmpty)
    }
}
