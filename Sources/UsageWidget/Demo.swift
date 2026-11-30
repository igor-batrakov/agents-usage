import Foundation
import UsageCore

/// Demo mode for README screenshots:
///
///     open "Agents Usage.app" --args --demo [-language ru] [--demo-settings] [--demo-review] [--demo-panel]
///
/// Made-up data for every service and its own settings in a separate UserDefaults domain (wiped on
/// every launch). Real accounts, keys and notification state are not touched; there are no notifications,
/// no hotkey and no revo runs (a made-up review chain). `--demo-settings` opens settings on the Services tab
/// right away, `--demo-review` on the Review chain tab, `--demo-panel` turns on the panel.
enum Demo {
    static let isOn = CommandLine.arguments.contains("--demo")
    static let opensReview = CommandLine.arguments.contains("--demo-review")
    static let opensSettings = CommandLine.arguments.contains("--demo-settings") || opensReview
    private static let suite = "ru.batrakov.UsageWidget.demo"

    /// Demo accounts, in menu bar order.
    private static let kinds: [Provider] = [.claude, .codex, .agy, .copilot, .cursor, .openrouter, .gcloud]

    @MainActor
    static func settings() -> Settings {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let accounts = kinds.map { kind in
            var account = Account(kind: kind)
            if kind == .gcloud { account.billing = CloudBilling(dataset: "my-project.billing_export", limit: 80) }
            return account
        }
        defaults.set(try? JSONEncoder().encode(accounts), forKey: "accounts")
        defaults.set(false, forKey: "notify")
        defaults.set(HotKeyChoice.off.rawValue, forKey: "hotKey")
        defaults.set(CommandLine.arguments.contains("--demo-panel"), forKey: "panelEnabled")
        let settings = Settings(defaults: defaults)
        if opensSettings {
            settings.selectedTab = opensReview ? SettingsView.reviewTab : 1
            settings.selectedAccountID = accounts.last?.id
        }
        return settings
    }

    static func source(_ account: Account) -> any UsageSource { DemoSource(kind: account.kind) }

    /// A made-up review chain: the demo never runs revo. Two required reviewers; Codex is on a limit for two hours,
    /// so Gemini reviews instead of it.
    static func reviewChain() -> (chain: RevoChain, engines: [RevoEngine]) {
        let until = Int(Date().timeIntervalSince1970) + 2 * 3600
        let limited = #"{"limit_until": \#(until), "active": true}"#, free = #"{"limit_until": null, "active": false}"#
        let chain = """
            {"config_path": "~/.config/revolver/chain.json", "config_rev": "demo",
             "chain": [
               {"id": "sol", "engine": "codex", "model": "gpt-6.1-sol", "effort": "max", "on": true, "takes_over": "-",
                "role": "required"},
               {"id": "vertex", "engine": "vertex", "model": "gemini-3.8-flash", "effort": "high", "on": true,
                "project": "code-review-4821",
                "takes_over": "limit", "role": "fallback"},
               {"id": "opus", "engine": "claude", "model": "claude-opus-5-5", "effort": "high", "on": true,
                "takes_over": "-", "role": "required"},
               {"id": "fable", "engine": "claude", "model": "claude-fable-5-1", "effort": "high", "on": true,
                "takes_over": "any_fail", "role": "fallback"},
               {"id": "astra", "engine": "codex", "model": "gpt-6-astra", "effort": "high", "on": false,
                "takes_over": "any_fail", "role": "fallback"}],
             "settings": {"review_rounds": 2, "lang": null, "missing_review": "ask", "review_timeout_min": 30},
             "state": {"sol": \(limited), "astra": \(limited), "vertex": \(free), "opus": \(free), "fable": \(free)}}
            """
        let pattern = #""model_pattern": "^[A-Za-z0-9._-]+$""#
        let fetched = Int(Date().timeIntervalSince1970) - 3 * 3600
        let engines = """
            [{"name": "codex", "display": "Codex", "vendor": "Codex", "efforts": ["low", "medium", "high", "xhigh", "max"],
              "models": ["default", "gpt-6.1-sol", "gpt-6-astra", "gpt-6.1-terra"], "discovered": ["gpt-6.1-terra"],
              "model_efforts": {"gpt-6.1-terra": ["low", "medium", "high"]}, "models_fetched_at": \(fetched),
              "custom_model": true, \(pattern), "installed": true},
             {"name": "agy", "display": "Gemini", "vendor": "Gemini", "efforts": ["low", "medium", "high"],
              "models": ["default", "gemini-3.8-flash", "gemini-4-argon"], "custom_model": true, \(pattern), "installed": true},
             {"name": "vertex", "display": "Gemini Vertex", "vendor": "Gemini", "efforts": ["low", "medium", "high"],
              "models": ["default", "gemini-3.8-flash", "gemini-4-argon"], "custom_model": true, \(pattern), "installed": true,
              "block_fields": ["project"], "project_pattern": "^[a-z][a-z0-9-]{4,61}[a-z0-9]$",
              "projects": [{"id": "code-review-4821", "name": "Code review"}, {"id": "staging-7730", "name": "Staging"}]},
             {"name": "claude", "display": "Claude", "vendor": "Claude Code", "efforts": ["low", "medium", "high", "xhigh", "max"],
              "models": ["default", "claude-fable-5-2", "claude-opus-5-5", "claude-fable-5-1", "opus"],
              "custom_model": true, \(pattern), "installed": true}]
            """
        let decoder = JSONDecoder()
        return (try! decoder.decode(RevoChain.self, from: Data(chain.utf8)),
                try! decoder.decode([RevoEngine].self, from: Data(engines.utf8)))
    }
}

/// The report is built at poll time: reset times count from now, labels are in the selected language.
private struct DemoSource: UsageSource {
    let kind: Provider

    func fetch() async throws -> UsageReport {
        let now = Date()
        func at(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3600) }
        let h5: TimeInterval = 5 * 3600, week: TimeInterval = 7 * 86400, month: TimeInterval = 30 * 86400
        func w(_ id: String, _ title: String, _ group: String? = nil, _ used: Double, _ hours: Double,
               _ duration: TimeInterval, short: Bool = false) -> LimitWindow {
            LimitWindow(id: id, title: title, group: group, used: used, resetsAt: at(hours), isShort: short,
                        duration: duration)
        }
        switch kind {
        case .claude:
            return UsageReport(windows: [
                w("claude-session", L("5 hours"), nil, 0.38, 2.2, h5, short: true),
                w("claude-weekly_all", L("Week"), nil, 0.43, 83, week),
                // As the API has it now: the weekly model limit is Fable's (`weekly_scoped`), and Fable resets come
                // with it.
                w("claude-weekly_scoped-Fable", L("Week") + " · Fable", nil, 0.21, 83, week),
            ], plan: "Max 5x", freeResets: [FreeResets(kind: .full, count: 1, nextExpiry: at(212)),
                                            FreeResets(kind: .fable, count: 2, nextExpiry: at(2400))])
        case .codex:
            return UsageReport(windows: [
                w("codex-5h", L("5 hours"), nil, 0.74, 1.4, h5, short: true),
                w("codex-week", L("Week"), nil, 0.47, 98, week),
            ], plan: "Plus", freeResets: [FreeResets(count: 2, nextExpiry: at(74))])
        case .agy:
            let gemini = "Gemini", other = L("Claude and GPT")
            return UsageReport(windows: [
                w("agy-g5", L("5 hours"), gemini, 0.15, 3.6, h5, short: true),
                w("agy-gw", L("Week"), gemini, 0.11, 121, week),
                w("agy-c5", L("5 hours"), other, 0.56, 4.1, h5, short: true),
                w("agy-cw", L("Week"), other, 0.31, 121, week),
            ], plan: nil)
        case .copilot:
            return UsageReport(windows: [
                w("copilot-premium_interactions", L("Premium requests"), nil, 0.64, 13 * 24, month),
            ], plan: "Pro")
        case .cursor:
            return UsageReport(windows: [
                w("cursor-plan", L("Included in plan"), nil, 0.81, 9 * 24, month),
                w("cursor-api", L("API models"), nil, 0.93, 9 * 24, month),
            ], plan: "Pro")
        case .openrouter:
            return UsageReport(windows: [
                LimitWindow(id: "openrouter-key", title: L("Key · month"), used: 0.23, resetsAt: nil, isShort: false),
            ], plan: nil, balances: [Balance(id: "openrouter-credits", title: L("Balance"), amount: 44, currency: "USD")])
        case .gcloud:
            return UsageReport(windows: [
                w("gcloud-month", L("Month"), nil, 0.31, 16 * 24, month),
            ], plan: L("data as of %@", Format.date(Date().addingTimeInterval(-5 * 3600))),
               balances: [Balance(id: "gcloud-spent", title: L("Spent this month"), amount: 24.8, currency: "EUR")])
        case .kimi, .moonshot:
            return UsageReport(windows: [], plan: nil,
                               balances: [Balance(id: "demo", title: L("Balance"), amount: 12.5, currency: "USD")])
        }
    }
}
