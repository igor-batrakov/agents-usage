import AppKit
import SwiftUI
import UsageCore

/// Detailed settings window. Created on first open, afterwards only hidden.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let settings: Settings
    private let store: UsageStore
    private let notifier: Notifier
    private let updater: Updater
    private let reviewChain: ReviewChain

    init(settings: Settings, store: UsageStore, notifier: Notifier, updater: Updater, reviewChain: ReviewChain) {
        self.settings = settings
        self.store = store
        self.notifier = notifier
        self.updater = updater
        self.reviewChain = reviewChain
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 580),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, store: store,
                                                                                         notifier: notifier, updater: updater,
                                                                                         reviewChain: reviewChain))
            w.center()
            window = w
        }
        relocalize()
        if settings.selectedAccountID == nil { settings.selectedAccountID = settings.accounts.first?.id }
        // revo may have been installed or removed since the last opening. The tab reloads on appearing,
        // but a window that was only hidden shows it again without that.
        reviewChain.locate()
        Task { await reviewChain.discover() }
        if settings.selectedTab == SettingsView.reviewTab {
            if reviewChain.isAvailable {
                Task {
                    await reviewChain.reload()
                    await reviewChain.updateModels(refresh: false)
                }
            } else {
                settings.selectedTab = 0
            }
        }
        // The app has no Dock icon: without activation the window opens behind the others.
        NSApp.activate()
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    /// The window title is AppKit and does not update itself on a language change.
    func relocalize() {
        window?.title = L("Agents Usage Settings")
    }
}

struct SettingsView: View {
    @Bindable var settings: Settings
    let store: UsageStore
    let notifier: Notifier
    let updater: Updater
    let reviewChain: ReviewChain

    static let reviewTab = 4

    var body: some View {
        TabView(selection: $settings.selectedTab) {
            GeneralTab(settings: settings, notifier: notifier, reviewChain: reviewChain)
                .tabItem { Label(L("General"), systemImage: "gearshape") }
                .tag(0)
            ServicesTab(settings: settings, store: store)
                .tabItem { Label(L("Services"), systemImage: "square.stack.3d.up") }
                .tag(1)
            PanelTab(settings: settings)
                .tabItem { Label(L("Panel"), systemImage: "macwindow") }
                .tag(2)
            if reviewChain.isAvailable {
                ReviewChainTab(chain: reviewChain, settings: settings)
                    .tabItem { Label(L("Review chain"), systemImage: "checklist") }
                    .tag(Self.reviewTab)
            }
            AboutTab(settings: settings, updater: updater)
                .tabItem { Label(L("About"), systemImage: "info.circle") }
                .tag(3)
        }
        .frame(width: 660, height: 580)
        // New language: rebuild the tree, L() strings are evaluated when the view is built.
        .id(settings.language ?? "")
    }
}

// MARK: General

private struct GeneralTab: View {
    @Bindable var settings: Settings
    let notifier: Notifier
    let reviewChain: ReviewChain

    var body: some View {
        Form {
            Section(L("Data refresh")) {
                Toggle(L("Auto-refresh"), isOn: $settings.autoRefresh)
                Picker(L("Interval"), selection: $settings.interval) {
                    ForEach(Settings.intervals, id: \.self) { Text(L("%d min", Int($0 / 60))).tag($0) }
                }
                .disabled(!settings.autoRefresh)
                Text(L("With auto-refresh off, data updates only with ↻ in the popover (⌘R)."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Energy saver"), isOn: $settings.economy)
                    .disabled(!settings.autoRefresh)
                Text(L("Skip polling while the screen is locked or the display sleeps; poll 3× less often on battery."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Notifications")) {
                Toggle(L("Warn about limits"), isOn: $settings.notify)
                Picker(L("Threshold"), selection: $settings.notifyThreshold) {
                    ForEach(Settings.thresholds, id: \.self) { Text(Format.percent($0)).tag($0) }
                }
                .disabled(!settings.notify)
                Toggle(L("Notify when a limit resets"), isOn: $settings.notifyReset)
                    .disabled(!settings.notify)
                Text(notifier.denied
                     ? L("Notifications are turned off in System Settings → Notifications → Agents Usage.")
                     : L("At most once per window. Resets are reported only for windows that reached the threshold."))
                    .font(.caption)
                    .foregroundStyle(notifier.denied ? Color(nsColor: Theme.amber) : .secondary)
            }
            Section(L("Appearance")) {
                Picker(L("Menu bar"), selection: $settings.iconStyle) {
                    Text(L("Bars")).tag(Settings.IconStyle.bars)
                    Text(L("Percentages")).tag(Settings.IconStyle.percents)
                    Text(L("Worst only")).tag(Settings.IconStyle.worst)
                }
                .pickerStyle(.segmented)
                Toggle(L("Pace marker on bars"), isOn: $settings.showPace)
                // The translation key is a single literal: the strings check (LocalizationTests) finds it.
                Text(L("The tick shows how much of the window has passed. Fill past it means the limit is being used faster than it would last until the reset."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("System")) {
                // Language names are in the languages themselves: someone who cannot read the current one must find theirs.
                Picker(L("Language"), selection: $settings.language) {
                    Text(L("System default")).tag(String?.none)
                    ForEach(Localization.shared.available(), id: \.self) { code in
                        Text(Localization.name(code)).tag(Optional(code))
                    }
                }
                Toggle(L("Launch at login"), isOn: $settings.launchAtLogin)
                Picker(L("Open popover"), selection: $settings.hotKey) {
                    ForEach(HotKeyChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                // The Review chain tab, which also holds the path, is hidden until revo is found.
                if !reviewChain.isAvailable {
                    RevoPathRow(chain: reviewChain, settings: settings)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Where revo is, while the app has not found it: a path to paste (or a file to drop) and the file panel.
private struct RevoPathRow: View {
    let chain: ReviewChain
    let settings: Settings

    var body: some View {
        LabeledContent(L("Review chain")) {
            HStack(spacing: 6) {
                if chain.searching { ProgressView().controlSize(.small) }
                TextField("", text: Binding(get: { chain.pathInput }, set: { chain.pathInput = $0 }),
                          prompt: Text(verbatim: "~/bin/revo"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit { take { await chain.use(chain.pathInput) } }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let url = urls.first else { return false }
                        chain.pathInput = url.path
                        take { await chain.use(url.path) }
                        return true
                    }
                Button(L("Choose…")) { take { await chain.choosePath() } }
            }
            .disabled(chain.searching)
        }
        Text(chain.searching ? L("Looking for revo…") : chain.pathError
             ?? L("Revolver's revo was not found in ~/.local/bin, /opt/homebrew/bin, /usr/local/bin or your shell's PATH. Paste its path and press Return, drop the file onto the field, or choose it."))
            .font(.caption)
            .foregroundStyle(chain.pathError != nil && !chain.searching ? Color(nsColor: Theme.amber) : .secondary)
            .textSelection(.enabled)
    }

    /// Once revo is taken, its tab appears: go there.
    private func take(_ action: @escaping @MainActor () async -> Bool) {
        Task {
            if await action(), chain.isAvailable { settings.selectedTab = SettingsView.reviewTab }
        }
    }
}

// MARK: Services

private struct ServicesTab: View {
    @Bindable var settings: Settings
    let store: UsageStore

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $settings.selectedAccountID) {
                    ForEach(settings.accounts) { account in
                        AccountRow(account: account, settings: settings).tag(account.id)
                    }
                    .onMove { settings.move(from: $0, to: $1) }
                }
                Divider()
                HStack(spacing: 4) {
                    Menu {
                        ForEach(Provider.allCases, id: \.self) { kind in
                            Button(kind.title + (kind.usesAPIKey ? " — " + L("API key")
                                                 : Catalog.isInstalled(kind) ? "" : " — " + L("not found"))) { settings.add(kind) }
                                .disabled(!Catalog.canAdd(kind, to: settings.accounts))
                        }
                    } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L("Add a service"))
                    Button {
                        if let id = settings.selectedAccountID { settings.remove(id) }
                    } label: { Image(systemName: "minus") }
                    .buttonStyle(.borderless)
                    .disabled(settings.selectedAccountID == nil)
                    .help(L("Remove the selected one"))
                    Spacer()
                    Text(L("drag to reorder")).font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(6)
            }
            .frame(width: 220)
            Divider()
            if let id = settings.selectedAccountID, let account = settings.account(id) {
                AccountDetail(account: account, settings: settings, store: store)
            } else {
                Text(L("Select a service on the left")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct AccountRow: View {
    let account: Account
    let settings: Settings

    var body: some View {
        HStack(spacing: 6) {
            Toggle("", isOn: Binding(get: { account.enabled },
                                     set: { v in settings.update(account.id) { $0.enabled = v } }))
                .labelsHidden()
                .toggleStyle(.checkbox)
            Circle().fill(Theme.accent(account.kind)).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 0) {
                Text(account.name).lineLimit(1)
                if account.name != account.kind.title {
                    Text(account.kind.title).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .opacity(account.enabled ? 1 : 0.5)
        }
    }
}

private struct AccountDetail: View {
    let account: Account
    let settings: Settings
    let store: UsageStore

    /// Binding to an account field in settings (no @State, see Settings.selectedAccountID).
    private func field<T>(_ keyPath: WritableKeyPath<Account, T>) -> Binding<T> {
        let id = account.id, fallback = account[keyPath: keyPath]
        return Binding(get: { settings.account(id)?[keyPath: keyPath] ?? fallback },
                       set: { v in settings.update(id) { $0[keyPath: keyPath] = v } })
    }

    private func optionalText(_ keyPath: WritableKeyPath<Account, String?>) -> Binding<String> {
        let b = field(keyPath)
        return Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    var body: some View {
        let snapshot = store.snapshot(account.id)
        Form {
            Section(account.kind.title) {
                TextField(L("Name"), text: field(\.name))
                Toggle(L("Show"), isOn: field(\.enabled))
                Toggle(L("On panel"), isOn: field(\.onPanel))
                if let variable = account.kind.configDirVariable {
                    TextField(variable, text: optionalText(\.configDir), prompt: Text(L("default")))
                    Text(L("Configuration directory of a second account, e.g. ~/.claude-work. Empty means the main one."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if account.kind.usesAPIKey { keySection }
            if account.kind == .gcloud { billingSection }
            Section(L("Windows")) {
                if account.balanceOnly(snapshot) {
                    Text(L("No limit windows, only a balance.")).foregroundStyle(.secondary)
                } else if let windows = snapshot.report?.windows, !windows.isEmpty {
                    ForEach(windows) { w in
                        Toggle(w.fullTitle, isOn: Binding(
                            get: { !(settings.account(account.id)?.hiddenWindows.contains(w.id) ?? false) },
                            set: { visible in settings.update(account.id) {
                                if visible { $0.hiddenWindows.remove(w.id) } else { $0.hiddenWindows.insert(w.id) }
                            } }))
                    }
                    Picker(L("In menu bar"), selection: field(\.barWindowID)) {
                        Text(L("Auto (short window)")).tag(String?.none)
                        ForEach(account.visibleWindows(snapshot)) { w in
                            Text(w.fullTitle).tag(Optional(w.id))
                        }
                    }
                } else {
                    Text(account.enabled ? L("No data yet. Click Check.") : L("The service is off."))
                        .foregroundStyle(.secondary)
                }
            }
            Section(L("Usage page")) {
                HStack {
                    TextField(L("URL"), text: optionalText(\.usageURL),
                              prompt: Text(account.kind.defaultUsageURL?.absoluteString ?? L("this service has no web page")))
                    Button(L("Open")) { if let url = account.resolvedUsageURL { NSWorkspace.shared.open(url) } }
                        .disabled(account.resolvedUsageURL == nil)
                }
            }
            Section {
                HStack {
                    Button(L("Check")) { Task { await store.refresh(only: [account.id]) } }
                        .disabled(!account.enabled || (store.inFlight[account.id] != nil))
                    if (store.inFlight[account.id] != nil) {
                        ProgressView().controlSize(.small)
                    } else if let error = snapshot.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(nsColor: Theme.amber)).lineLimit(2)
                    } else if let at = snapshot.fetchedAt, let report = snapshot.report {
                        // A balance-only service has no windows to count: its amount says it works.
                        let time = Format.date(at, date: .omitted)
                        let balance = report.balances.first
                        let text = report.windows.isEmpty && balance != nil
                            ? L("working: %@, %@", Format.money(balance!.amount, balance!.currency), time)
                            : L("working: %d windows, %@", report.windows.count, time)
                        Label(text,
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color(nsColor: Theme.nsAccent(.codex)))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Changes the key in the Keychain. On success the account's `keyRevision` grows: the store drops the poll
    /// with the old key and its snapshot and polls again (as on a directory change). This is done for the
    /// account whose key was changed, even if another one was selected during the write; the result goes only to it.
    /// The same key again (or deleting a missing one) keeps the revision: otherwise the store and notifications
    /// would treat the account as new, and the threshold warning would come again.
    /// The draft is cleared only if the field still holds the submitted key: an edit made during
    /// the write is kept (`submitted` nil means deletion, the draft is left alone).
    private func keyChange(_ id: UUID, submitted: String?, done: String, same: String,
                           _ change: @escaping () async throws -> Bool) {
        settings.withKey(id) {
            do {
                let changed = try await change()
                if changed { settings.update(id) { $0.keyRevision = ($0.keyRevision ?? 0) + 1 } }
                guard settings.selectedAccountID == id else { return }
                if let submitted, settings.keyDraft == submitted { settings.keyDraft = "" }
                settings.keySaved = submitted != nil
                settings.keyMessage = changed ? done : same
            } catch {
                guard settings.selectedAccountID == id else { return }
                settings.keyMessage = error.localizedDescription
                // The write may have gone through before the failure: ask again instead of showing the old state.
                settings.keySaved = nil
                checkKey(id)
            }
        }
    }

    /// A field of the account's billing settings; the first edit creates them.
    private func billing<T>(_ keyPath: WritableKeyPath<CloudBilling, T>) -> Binding<T> {
        let id = account.id, fallback = (account.billing ?? CloudBilling())[keyPath: keyPath]
        return Binding(get: { settings.account(id)?.billing?[keyPath: keyPath] ?? fallback },
                       set: { v in settings.update(id) { a in
                           var b = a.billing ?? CloudBilling()
                           b[keyPath: keyPath] = v
                           a.billing = b
                       } })
    }

    /// Where the billing export is, which project, period and limit, gross or net of credits.
    private var billingSection: some View {
        let project = billing(\.project), service = billing(\.service), limit = billing(\.limit)
        return Section(L("Billing export")) {
            TextField(L("Dataset"), text: billing(\.dataset), prompt: Text(verbatim: "my-project.billing_export"))
            TextField(L("Project"), text: Binding(get: { project.wrappedValue ?? "" }, set: {
                let v = $0.trimmingCharacters(in: .whitespaces)
                project.wrappedValue = v.isEmpty ? nil : v
            }), prompt: Text(L("all projects")))
            // The name as the export has it in `service.description`; "Vertex AI" is the usual one here.
            Picker(L("Service"), selection: Binding(get: { service.wrappedValue }, set: { service.wrappedValue = $0 })) {
                Text(L("all services")).tag(String?.none)
                Text(verbatim: "Vertex AI").tag(Optional("Vertex AI"))
                if let other = service.wrappedValue, other != "Vertex AI" { Text(verbatim: other).tag(Optional(other)) }
            }
            Picker(L("Period"), selection: billing(\.period)) {
                Text(L("Month")).tag(CloudBilling.Period.month)
                Text(L("Week")).tag(CloudBilling.Period.week)
            }
            // A number field commits on Return or leaving it: no poll per keystroke, and "80." stays while typing.
            TextField(L("Limit (0: none, amount only)"), value: Binding(get: { limit.wrappedValue ?? 0 }, set: {
                limit.wrappedValue = $0 > 0 ? $0 : nil
            }), format: .number)
            Toggle(L("Subtract credits: count only what the card is charged"), isOn: billing(\.net))
            HStack(spacing: 4) {
                Text(L("Standard usage cost export to BigQuery, as project.dataset. The data lags by a few hours; the limit is in the billing currency."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(L("Set up export")) {
                    if let url = URL(string: "https://console.cloud.google.com/billing/export") { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.link).font(.caption)
            }
        }
    }

    /// Trims like `KeyStore.save`, for which an empty key means deletion: a pasted line break must not get there.
    private var keyDraftIsEmpty: Bool { settings.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Saves the entered key: the Save button and Enter in the field. The demo never touches the real Keychain.
    private func saveKey(_ id: UUID) {
        let draft = settings.keyDraft
        guard !Demo.isOn, !keyDraftIsEmpty else { return }
        keyChange(id, submitted: draft, done: L("key saved to Keychain"), same: L("this key is already saved")) {
            try await KeyStore.save(draft, for: id)
        }
    }

    /// Asks the Keychain whether the account has a key; queued after a running save or delete.
    private func checkKey(_ id: UUID) {
        guard !Demo.isOn else { return settings.keySaved = true }
        settings.withKey(id) {
            let saved = try? await KeyStore.exists(id)
            if settings.selectedAccountID == id { settings.keySaved = saved }
        }
    }

    /// The key is entered and goes straight to the Keychain; the field does not show it afterwards, only the result
    /// and whether a key is saved.
    private var keySection: some View {
        let id = account.id
        return Section(L("API key")) {
            HStack {
                SecureField(L("Key"), text: Binding(get: { settings.keyDraft }, set: { settings.keyDraft = $0 }),
                            prompt: Text(settings.keySaved == false ? L("Paste a key") : L("Paste a key to replace the saved one")))
                    .onSubmit { saveKey(id) }
                Button(L("Save")) { saveKey(id) }
                    .disabled(Demo.isOn || keyDraftIsEmpty)
                Button(L("Delete")) {
                    keyChange(id, submitted: nil, done: L("key deleted"), same: L("no key was saved")) { try await KeyStore.delete(id) }
                }
                // The demo never touches the real Keychain.
                .disabled(Demo.isOn)
            }
            .task(id: id) { checkKey(id) }
            if let saved = settings.keySaved {
                Label(saved ? L("A key is saved") : L("No key is saved"),
                      systemImage: saved ? "checkmark.circle.fill" : "key.slash")
                    .foregroundStyle(saved ? Color(nsColor: Theme.nsAccent(.codex)) : Color.secondary)
            }
            HStack(spacing: 4) {
                Text(settings.keyMessage ?? L("Stored in the macOS Keychain, never in settings or logs."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let url = account.kind.apiKeysURL {
                    Button(L("Get a key")) { NSWorkspace.shared.open(url) }
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
    }
}

// MARK: Panel

private struct PanelTab: View {
    @Bindable var settings: Settings

    var body: some View {
        Form {
            Section(L("Desktop panel")) {
                Picker(L("Mode"), selection: $settings.panelMode) {
                    Text(L("Off")).tag(Settings.PanelMode.off)
                    Text(L("Above windows")).tag(Settings.PanelMode.floating)
                    Text(L("On desktop")).tag(Settings.PanelMode.desktop)
                }
                .pickerStyle(.segmented)
                Text(L("On desktop keeps the panel above the wallpaper, under your windows."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Position")) {
                Picker(L("Anchor"), selection: $settings.panelAnchor) {
                    Text(L("Free (drag to move)")).tag(Settings.PanelAnchor.free)
                    Text(L("Top left corner")).tag(Settings.PanelAnchor.topLeft)
                    Text(L("Top right corner")).tag(Settings.PanelAnchor.topRight)
                    Text(L("Bottom left corner")).tag(Settings.PanelAnchor.bottomLeft)
                    Text(L("Bottom right corner")).tag(Settings.PanelAnchor.bottomRight)
                }
                LabeledContent(L("Margin from edge")) {
                    HStack {
                        Slider(value: $settings.panelMargin, in: 0...60, step: 2)
                        Text(L("%d pt", Int(settings.panelMargin))).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(settings.panelAnchor == .free)
                Text(L("Dragging the panel switches the anchor to Free."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Appearance")) {
                LabeledContent(L("Opacity")) {
                    HStack {
                        Slider(value: $settings.panelOpacity, in: 0.3...1)
                        Text(Format.percent(settings.panelOpacity)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle(L("Click-through"), isOn: $settings.panelClickThrough)
                Text(L("The panel ignores the mouse, so clicks reach the windows and desktop below. You can't drag it, close it, or open its links then. Use these settings and the popover instead."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Services on panel")) {
                ForEach(settings.accounts) { account in
                    Toggle(account.name, isOn: Binding(
                        get: { account.onPanel }, set: { v in settings.update(account.id) { $0.onPanel = v } }))
                        .disabled(!account.enabled)
                }
            }
        }
        .formStyle(.grouped)
    }
}
