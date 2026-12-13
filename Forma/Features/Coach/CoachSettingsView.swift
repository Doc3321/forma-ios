import Charts
import SwiftUI

/// Shared state for Settings › Coach: the schema, the saved values and the unsaved edits (saved as a partial PUT).
@MainActor @Observable
final class CoachSettingsModel {
    private(set) var schema: CoachSettingsSchema?
    private(set) var saved: CoachSettingsValues?
    var edits: [String: JSONValue] = [:]
    private(set) var fieldErrors: [String: String] = [:]
    private(set) var error: String?
    private(set) var saving = false

    var dirty: Bool { !edits.isEmpty }

    func load() async {
        do {
            async let s = CoachAPI.schema()
            async let v = CoachAPI.settings()
            schema = try await s
            saved = try await v
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func value(_ key: String) -> JSONValue? { edits[key] ?? saved?.values[key] }

    func binding(_ key: String) -> Binding<JSONValue?> {
        Binding(get: { self.value(key) }, set: { v in
            self.edits[key] = v ?? .null
            self.fieldErrors[key] = nil
            if key == "strength_split" { self.syncStrengthSessions(v) }
        })
    }

    /// An upper/lower split defines the strength sessions per week (upper + lower): keep `sport_mix.strength.sessions` in step
    /// so the two settings saved together agree.
    private func syncStrengthSessions(_ v: JSONValue?) {
        guard let o = v?.objectValue, o["split"]?.string == "upper_lower" else { return }
        let n = (o["upper"]?.intValue ?? 0) + (o["lower"]?.intValue ?? 0)
        var mix = (value("sport_mix") ?? defaultValue("sport_mix"))?.objectValue ?? [:]
        var strength = mix["strength"]?.objectValue ?? ["priority": .number(2)]
        guard strength["sessions"]?.intValue != n else { return }
        strength["sessions"] = .number(Double(n))
        mix["strength"] = .object(strength)
        edits["sport_mix"] = .object(mix)
        fieldErrors["sport_mix"] = nil
    }

    private func defaultValue(_ key: String) -> JSONValue? {
        schema?.groups.flatMap(\.settings).first { $0.key == key }?.defaultValue
    }

    @discardableResult
    func save() async -> Bool {
        guard dirty else { return true }
        saving = true
        defer { saving = false }
        do {
            saved = try await CoachAPI.saveSettings(edits)
            edits = [:]
            fieldErrors = [:]
            Toaster.shared.show(CoachL10n.pick("Coach settings saved", "הגדרות המאמן נשמרו"))
            Refresh.shared.bump()
            return true
        } catch let e as APIError {
            fieldErrors = e.fields.compactMapValues(\.first)
            Toaster.shared.show(e.message, error: true)
            return false
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            return false
        }
    }
}

/// Settings › Coach: the 8 setting groups rendered from the schema, what the coach remembers, and AI spend.
struct CoachSettingsView: View {
    @State private var model = CoachSettingsModel()
    @State private var status: CoachChatStatus?
    @State private var usage: CoachUsage?
    @State private var memories: [CoachMemory] = []
    @State private var onboarding = false
    @State private var nextGame: CoachGame?

    var body: some View {
        List {
            if let e = model.error { Section { ErrorBanner(text: e) }.listRowBackground(Color.clear) }
            if let s = model.saved {
                Section {
                    Button { onboarding = true } label: {
                        Label(s.onboarded ? CoachL10n.pick("Redo coach setup", "להגדיר מחדש את המאמן") : CoachL10n.pick("Set up your coach", "הגדרת המאמן"),
                              systemImage: s.onboarded ? "arrow.counterclockwise" : "sparkles")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(CoachStyle.accent)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("coach.settings.redo")
                } footer: {
                    Text(s.onboarded ? CoachL10n.pick("Starts from your current answers: change what's different and preview the new plan before anything is saved.",
                                                      "מתחילים מהתשובות הנוכחיות: משנים מה שהשתנה ורואים את התוכנית החדשה לפני שמשהו נשמר.")
                         : CoachL10n.pick("Walk through the questions and preview your first week.", "לעבור על השאלות ולראות את השבוע הראשון."))
                }
                Section {
                    NavigationLink { CoachGamesView() } label: {
                        LabeledContent {
                            Text(nextGame.map { $0.whenText } ?? CoachL10n.pick("None coming up", "אין משחקים קרובים")).lineLimit(1)
                        } label: {
                            Label(CoachL10n.pick("Games", "משחקים"), systemImage: "basketball.fill")
                        }
                    }
                    .accessibilityIdentifier("coach.settings.games")
                } footer: {
                    Text(CoachL10n.pick("Dated games: the coach keeps the 24 hours before easy and plans recovery the day after.",
                                        "משחקים לפי תאריך: המאמן שומר על 24 השעות שלפני קלות ומתכנן התאוששות ביום שאחרי."))
                }
            }
            if let groups = model.schema?.groups {
                Section(CoachL10n.pick("Settings", "הגדרות")) {
                    ForEach(groups) { g in
                        NavigationLink { CoachSettingsGroupView(model: model, group: g) } label: {
                            Label(g.localizedTitle, systemImage: Self.symbol(g.id))
                        }
                    }
                }
            } else if model.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            CoachAIKeySection { Task { status = try? await CoachAPI.status() } }
            Section {
                NavigationLink { CoachMemoryListView(memories: $memories) } label: {

                    LabeledContent { Text("\(memories.count)") } label: { Label(CoachL10n.pick("What the coach remembers", "מה המאמן זוכר"), systemImage: "brain.head.profile") }
                }
            }
            spendSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(CoachL10n.pick("Coach", "מאמן"))
        .toolbar {
            if model.dirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button(CoachL10n.pick("Save", "שמירה")) { Task { await model.save() } }.disabled(model.saving)
                }
            }
        }
        .task {
            await model.load()
            async let st = try? CoachAPI.status()
            async let us = try? CoachAPI.usage()
            async let mem = try? CoachAPI.memories()
            status = await st
            usage = await us
            memories = await mem ?? []
        }
        // Re-read on every appear so a change made on the games screen shows when navigating back.
        .onAppear { Task { nextGame = (try? await CoachAPI.games())?.next } }
        .refreshable { await model.load(); nextGame = (try? await CoachAPI.games())?.next; memories = (try? await CoachAPI.memories()) ?? memories; usage = (try? await CoachAPI.usage()) ?? usage }
        .fullScreenCover(isPresented: $onboarding) { CoachOnboardingView(redo: model.saved?.onboarded ?? false) { Task { await model.load() } } }
    }

    @ViewBuilder private var spendSection: some View {
        Section {
            if let status {
                LabeledContent(CoachL10n.pick("AI coach", "מאמן חכם")) {
                    Text(status.enabled ? CoachL10n.pick("On", "פעיל") : (status.bannerText ?? CoachL10n.pick("Off", "כבוי")))
                        .foregroundStyle(status.enabled ? Theme.ok : CoachStyle.load)
                        .multilineTextAlignment(.trailing)
                }
            }
            if let u = usage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Self.usd(u.spendUsd)).font(.title2.weight(.bold).monospacedDigit())
                        if let cap = u.hardCapUsd { Text(CoachL10n.pick("of \(Self.usd(cap))", "מתוך \(Self.usd(cap))")).foregroundStyle(.secondary) }
                        Spacer()
                        if let m = u.month { Text(m).font(.caption).foregroundStyle(.secondary) }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    if let cap = u.hardCapUsd, cap > 0 {
                        ProgressBar(value: u.spendUsd, total: cap, tint: u.softCapUsd.map { u.spendUsd >= $0 } == true ? CoachStyle.load : CoachStyle.accent)
                    }
                    if let soft = u.softCapUsd { Text(CoachL10n.pick("Above \(Self.usd(soft)) the coach switches to cheaper models.", "מעל \(Self.usd(soft)) המאמן עובר למודלים זולים יותר.")).font(.caption).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                if u.days.count > 1 {
                    Chart(u.days) { d in
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("USD", d.costUsd)).foregroundStyle(CoachStyle.accent)
                    }
                    .frame(minHeight: 90, idealHeight: 100)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel(Text(CoachL10n.pick("Daily AI spend", "הוצאת AI יומית")))
                }
                ForEach(u.byModel) { m in
                    LabeledContent(m.model) { Text("\(m.calls) · \(Self.usd(m.costUsd))").monospacedDigit() }
                        .font(.footnote)
                }
            } else if status == nil {
                Text(CoachL10n.pick("Spend shows here once the coach has been used.", "ההוצאה תופיע כאן אחרי שימוש במאמן.")).font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text(CoachL10n.pick("AI spend this month", "הוצאת AI החודש")) }
    }

    static func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD").precision(.fractionLength(2))) }

    static func symbol(_ group: String) -> String {
        switch group {
        case "goals": "target"
        case "availability": "calendar"
        case "intensity": "flame"
        case "personality": "person.wave.2"
        case "units": "ruler"
        case "watch": "applewatch"
        case "notifications": "bell"
        case "privacy": "lock.shield"
        default: "slider.horizontal.3"
        }
    }
}

/// One settings group as a form.
struct CoachSettingsGroupView: View {
    let model: CoachSettingsModel
    let group: CoachSettingGroup

    var body: some View {
        Form {
            ForEach(group.settings) { def in
                CoachSettingRow(def: def, value: model.binding(def.key), error: model.fieldErrors[def.key])
            }
        }
        .navigationTitle(group.localizedTitle)
        .toolbar {
            if model.dirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button(CoachL10n.pick("Save", "שמירה")) { Task { await model.save() } }.disabled(model.saving)
                }
            }
        }
    }
}

// MARK: - Memory

/// "What the coach remembers": edit or delete each memory.
struct CoachMemoryListView: View {
    @Binding var memories: [CoachMemory]
    @State private var editing: CoachMemory?
    @State private var text = ""

    var body: some View {
        List {
            if memories.isEmpty {
                EmptyState(symbol: "brain", title: CoachL10n.pick("Nothing remembered yet", "עדיין לא נשמר כלום"),
                           detail: CoachL10n.pick("When you tell the coach a preference, it shows up here and you can change or delete it.", "כשמספרים למאמן על העדפה, היא מופיעה כאן ואפשר לשנות או למחוק אותה."))
            }
            ForEach(memories) { m in
                Button {
                    text = m.value?.string ?? m.valueText
                    editing = m
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Text(m.valueText).font(.subheadline).foregroundStyle(.primary)
                        let meta = [m.source.map(Self.sourceTitle), m.evidence, m.lastUsedAt.map { CoachL10n.pick("used \($0.ago)", "בשימוש \($0.ago)") }].compactMap { $0 }
                        if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                }
                .accessibilityHint(Text(CoachL10n.pick("Edit this memory", "עריכת הזיכרון")))
                .swipeActions {
                    Button(role: .destructive) { delete(m) } label: { Label(CoachL10n.pick("Delete", "מחיקה"), systemImage: "trash") }
                }
            }
        }
        .navigationTitle(CoachL10n.pick("What the coach remembers", "מה המאמן זוכר"))
        .refreshable { memories = (try? await CoachAPI.memories()) ?? memories }
        .alert(CoachL10n.pick("Edit memory", "עריכת זיכרון"), isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField(CoachL10n.pick("Value", "ערך"), text: $text)
            Button(CoachL10n.pick("Save", "שמירה")) { if let m = editing { save(m) } }
            Button(CoachL10n.pick("Delete", "מחיקה"), role: .destructive) { if let m = editing { delete(m) } }
            Button(CoachL10n.pick("Cancel", "ביטול"), role: .cancel) {}
        } message: { Text(editing?.title ?? "") }
    }

    static func sourceTitle(_ s: String) -> String {
        switch s {
        case "chat": CoachL10n.pick("from chat", "מהצ'אט")
        case "settings": CoachL10n.pick("from settings", "מההגדרות")
        default: CoachL10n.pick("inferred", "הוסק")
        }
    }

    private func save(_ m: CoachMemory) {
        let raw = text.trimmed
        // Keep the value's type: numbers stay numbers, yes/no stay booleans.
        let value: JSONValue = switch m.value {
        case .number?: Double(raw.replacingOccurrences(of: ",", with: ".")).map { JSONValue.number($0) } ?? JSONValue.string(raw)
        case .bool?: .bool(["yes", "true", "on", "1", "כן"].contains(raw.lowercased()))
        default: .string(raw)
        }
        Task {
            await Toaster.shared.run(CoachL10n.pick("Memory updated", "הזיכרון עודכן")) {
                try await CoachAPI.updateMemory(m.id, value: value)
                memories = (try? await CoachAPI.memories()) ?? memories
            }
        }
    }

    private func delete(_ m: CoachMemory) {
        Task {
            await Toaster.shared.run(CoachL10n.pick("Forgotten", "נשכח")) {
                try await CoachAPI.deleteMemory(m.id)
                memories.removeAll { $0.id == m.id }
            }
        }
    }
}

// MARK: - Onboarding

// The setup flow lives in CoachOnboardingFlow.swift (onboarding v2).
