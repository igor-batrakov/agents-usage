import Foundation

/// What the app says about a review chain: block names, the line under a block, the confirmation of an edit.
/// A value built from what revo reported, so it is tested without the UI.
public struct RevoTexts: Sendable {
    /// By name; empty until the tab has loaded them.
    let engines: [String: RevoEngine]
    /// The chain as revo last reported it: limits and the engines of applied blocks.
    let loaded: RevoChain?
    /// Lists of blocks to look an id up in, the first match wins (the draft, then the applied chain…).
    let known: [[RevoBlock]]

    public init(engines: [String: RevoEngine], loaded: RevoChain?, known: [[RevoBlock]]) {
        self.engines = engines
        self.loaded = loaded
        self.known = known
    }

    /// Before the tab has loaded the engines, the popover still needs names (as revo's `vendor`).
    private static let knownEngines = ["codex": "Codex", "claude": "Claude Code", "agy": "Gemini", "gemini": "Gemini",
                                       "vertex": "Gemini"]

    /// The vendor: "Claude Code", "Codex", "Gemini".
    public func engineName(_ name: String) -> String {
        engines[name]?.title ?? Self.knownEngines[name] ?? name
    }

    /// The vendor, told apart by the model when the chain it is in has another block of the same vendor.
    public func blockName(_ id: String) -> String {
        for blocks in known {
            if let block = blocks.first(where: { $0.id == id }) { return name(block, among: blocks) }
        }
        return id
    }

    /// Just the vendor ("Codex"), with no id: next to the model field it needs nothing more. In a line of text,
    /// `among` the blocks of its chain, a second block of the same vendor adds the model ("Codex · gpt-6.1-sol"),
    /// and one with the same model too adds the id, so the confirmation never shows two blocks alike.
    public func name(_ block: RevoBlock, among blocks: [RevoBlock] = []) -> String {
        let vendor = engineName(block.engine)
        let twins = blocks.filter { $0.id != block.id && engineName($0.engine) == vendor }
        if twins.isEmpty { return vendor }
        let model = modelName(block.model)
        // A block not applied yet has only a temporary id: the model is all there is to show.
        if RevoDraft.isNew(block.id) || !twins.contains(where: { $0.model == block.model }) { return "\(vendor) · \(model)" }
        return "\(vendor) · \(model) (\(block.id))"
    }

    public func modelName(_ model: String) -> String { model == "default" ? L("default") : model }

    /// The line under a block's controls and whether it is a warning: limit, missing CLI, chain warnings, and for
    /// a fallback the required reviewer it goes for first.
    public func note(_ index: Int, in blocks: [RevoBlock], now: Date) -> (text: String, warning: Bool)? {
        let block = blocks[index]
        var warnings: [String] = []
        // `active` is as of the last reload; the tab may stay open past the reset.
        if let until = loaded?.limit(block.id, now: now) { warnings.append(L("limit, resets %@", Format.resetIn(until, now: now))) }
        if engines[block.engine]?.installed == false { warnings.append(L("CLI not found")) }
        if engines[block.engine]?.unusable.contains(block.model) == true {
            warnings.append(L("model has no effort levels revo passes"))
        } else if let engine = engines[block.engine], !engine.accepts(block.model) {
            warnings.append(L("invalid model name"))
        }
        if let project = block.project, let engine = engines[block.engine], !engine.acceptsProject(project) {
            warnings.append(L("invalid project ID"))
        }
        switch blocks.warning(at: index) {
        case .neverRuns?: warnings.append(L("never runs: no required reviewer above it"))
        case .noFallback?: warnings.append(L("no fallback below it"))
        case nil: break
        }
        if !warnings.isEmpty { return (warnings.joined(separator: " · "), true) }
        if block.on, let covered = blocks.coveredFirst(at: index) {
            return (L("↳ for %@", name(covered, among: blocks)), false)
        }
        return nil
    }

    /// The confirmation lines for `apply --check`.
    public func describe(_ diff: RevoDiff) -> [String] {
        func value(_ v: RevoValue?) -> String {
            guard let v else { return "—" }
            return v == .string("default") ? L("default") : v.description
        }
        func language(_ v: RevoValue?) -> String {
            guard case .string(let code)? = v else { return L("System default") }
            return Localization.name(code)
        }
        func role(_ v: RevoValue?) -> String { v == .string(RevoRole.required) ? L("required") : L("fallback") }
        var lines: [String] = []
        for id in diff.removed { lines.append(L("Remove %@", blockName(id))) }
        for block in diff.added {
            lines.append(L("Add %@: %@, %@, %@", name(block), modelName(block.model), block.effort, roleText(block)))
            if block.project != nil {
                lines.append(L("%@: Google Cloud project %@", name(block), projectName(block.project, engine: block.engine)))
            }
        }
        if let order = diff.order {
            lines.append(L("Order: %@", order.new.map(blockName).joined(separator: " → ")))
        }
        for c in diff.changes {
            let name = blockName(c.id ?? "?")
            switch c.field {
            case "on": lines.append(c.new == .bool(true) ? L("%@: turn on", name) : L("%@: turn off", name))
            case "model": lines.append(L("%@: model %@ → %@", name, value(c.old), value(c.new)))
            case "effort": lines.append(L("%@: effort %@ → %@", name, value(c.old), value(c.new)))
            case "role": lines.append(L("%@: %@ → %@", name, role(c.old), role(c.new)))
            // Becoming required sets `-`: the role line already says it.
            case "takes_over" where c.new != .string(RevoTakesOver.none):
                lines.append(L("%@: steps in %@", name, condition(c.new?.description ?? "")))
            case "takes_over": break
            case "project":
                // A removed project comes as null: the default again.
                let blocks: [RevoBlock] = loaded?.chain ?? []
                let engine: String = blocks.first(where: { $0.id == c.id })?.engine ?? "vertex"
                func project(_ v: RevoValue?) -> String {
                    guard case .string(let id)? = v else { return L("default (gcloud)") }
                    return projectName(id, engine: engine)
                }
                lines.append(L("%@: Google Cloud project %@ → %@", name, project(c.old), project(c.new)))
            default: lines.append("\(name): \(c.field) \(value(c.old)) → \(value(c.new))")
            }
        }
        for c in diff.settings {
            switch c.field {
            case "review_rounds": lines.append(L("Review rounds: %@ → %@", value(c.old), value(c.new)))
            case "review_timeout_min":
                lines.append(L("Review time limit: %@ → %@ min", value(c.old), value(c.new)))
            case "lang": lines.append(L("Review language: %@ → %@", language(c.old), language(c.new)))
            case "missing_review":
                lines.append(L("No review from a required reviewer: %@", missingReview(c.new?.description ?? "")))
            default: lines.append("\(c.field): \(value(c.old)) → \(value(c.new))")
            }
        }
        return lines
    }

    /// "required" or "fallback, if it hits a limit".
    public func roleText(_ block: RevoBlock) -> String {
        block.isRequired ? L("required") : L("fallback") + ", " + condition(block.takesOver)
    }

    /// `-` on a fallback reads as `any_fail` in revo.
    public func condition(_ takesOver: String) -> String {
        takesOver == RevoTakesOver.limit ? L("if it hits a limit") : L("if it gives no review")
    }

    public func missingReview(_ value: String) -> String {
        value == "note" ? L("commit with a note") : L("wait for my decision")
    }

    /// "My project — my-project-123" when the id is in the account's list, else the id as it is.
    public func projectName(_ id: String?, engine: String) -> String {
        guard let id else { return L("default (gcloud)") }
        guard let project = engines[engine]?.projects.first(where: { $0.id == id }), project.name != id else { return id }
        return "\(project.name) — \(id)"
    }
}

extension RevoChain {
    /// Enabled required reviewers on a limit at `now`, with the fallback that reviews instead (nil: nobody).
    public func limitedReviewers(now: Date) -> [(required: RevoBlock, until: Date, by: RevoBlock?)] {
        let limited = Set(chain.compactMap { limit($0.id, now: now) == nil ? nil : $0.id })
        return chain.cover(limited: limited).compactMap { item in
            limit(item.required.id, now: now).map { (item.required, $0, item.by) }
        }
    }
}
