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
        })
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
            Toaster.shared.show(String(localized: "Coach settings saved"))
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

    var body: some View {
        List {
            if let e = model.error { Section { ErrorBanner(text: e) }.listRowBackground(Color.clear) }
            if let s = model.saved, !s.onboarded {
                Section {
                    Button { onboarding = true } label: { Label("Set up your coach (8 questions)", systemImage: "sparkles") }
                }
            }
            if let groups = model.schema?.groups {
                Section("Settings") {
                    ForEach(groups) { g in
                        NavigationLink { CoachSettingsGroupView(model: model, group: g) } label: {
                            Label(g.localizedTitle, systemImage: Self.symbol(g.id))
                        }
                    }
                }
            } else if model.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            Section {
                NavigationLink { CoachMemoryListView(memories: $memories) } label: {
                    LabeledContent { Text("\(memories.count)") } label: { Label("What the coach remembers", systemImage: "brain.head.profile") }
                }
            }
            spendSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Coach")
        .toolbar {
            if model.dirty {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await model.save() } }.disabled(model.saving)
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
        .refreshable { await model.load(); memories = (try? await CoachAPI.memories()) ?? memories; usage = (try? await CoachAPI.usage()) ?? usage }
        .sheet(isPresented: $onboarding) { CoachOnboardingView { Task { await model.load() } } }
    }

    @ViewBuilder private var spendSection: some View {
        Section {
            if let status {
                LabeledContent(String(localized: "AI coach")) {
                    Text(status.enabled ? String(localized: "On") : (status.bannerText ?? String(localized: "Off")))
                        .foregroundStyle(status.enabled ? Theme.ok : CoachStyle.load)
                        .multilineTextAlignment(.trailing)
                }
            }
            if let u = usage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Self.usd(u.spendUsd)).font(.title2.weight(.bold).monospacedDigit())
                        if let cap = u.hardCapUsd { Text("of \(Self.usd(cap))").foregroundStyle(.secondary) }
                        Spacer()
                        if let m = u.month { Text(m).font(.caption).foregroundStyle(.secondary) }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    if let cap = u.hardCapUsd, cap > 0 {
                        ProgressBar(value: u.spendUsd, total: cap, tint: u.softCapUsd.map { u.spendUsd >= $0 } == true ? CoachStyle.load : CoachStyle.accent)
                    }
                    if let soft = u.softCapUsd { Text("Above \(Self.usd(soft)) the coach switches to cheaper models.").font(.caption).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                if u.days.count > 1 {
                    Chart(u.days) { d in
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("USD", d.costUsd)).foregroundStyle(CoachStyle.accent)
                    }
                    .frame(minHeight: 90, idealHeight: 100)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel(Text("Daily AI spend"))
                }
                ForEach(u.byModel) { m in
                    LabeledContent(m.model) { Text("\(m.calls) · \(Self.usd(m.costUsd))").monospacedDigit() }
                        .font(.footnote)
                }
            } else if status == nil {
                Text("Spend shows here once the coach has been used.").font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("AI spend this month") }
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
                    Button("Save") { Task { await model.save() } }.disabled(model.saving)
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
                EmptyState(symbol: "brain", title: String(localized: "Nothing remembered yet"),
                           detail: String(localized: "When you tell the coach a preference, it shows up here and you can change or delete it."))
            }
            ForEach(memories) { m in
                Button {
                    text = m.value?.string ?? m.valueText
                    editing = m
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Text(m.valueText).font(.subheadline).foregroundStyle(.primary)
                        let meta = [m.source.map(Self.sourceTitle), m.evidence, m.lastUsedAt.map { String(localized: "used \($0.ago)") }].compactMap { $0 }
                        if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                }
                .accessibilityHint(Text("Edit this memory"))
                .swipeActions {
                    Button(role: .destructive) { delete(m) } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("What the coach remembers")
        .refreshable { memories = (try? await CoachAPI.memories()) ?? memories }
        .alert("Edit memory", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Value", text: $text)
            Button("Save") { if let m = editing { save(m) } }
            Button("Delete", role: .destructive) { if let m = editing { delete(m) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text(editing?.title ?? "") }
    }

    static func sourceTitle(_ s: String) -> String {
        switch s {
        case "chat": String(localized: "from chat")
        case "settings": String(localized: "from settings")
        default: String(localized: "inferred")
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
            await Toaster.shared.run(String(localized: "Memory updated")) {
                try await CoachAPI.updateMemory(m.id, value: value)
                memories = (try? await CoachAPI.memories()) ?? memories
            }
        }
    }

    private func delete(_ m: CoachMemory) {
        Task {
            await Toaster.shared.run(String(localized: "Forgotten")) {
                try await CoachAPI.deleteMemory(m.id)
                memories.removeAll { $0.id == m.id }
            }
        }
    }
}

// MARK: - Onboarding

/// The 8-question setup (★ keys), shown once from Coach when `onboarded` is false.
struct CoachOnboardingView: View {
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("coach.onboardingSkipped") private var skipped = false
    @State private var questions: [CoachSettingDef] = []
    @State private var values: [String: JSONValue] = [:]
    @State private var page = 0
    @State private var busy = false
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView()
                } else if questions.isEmpty {
                    EmptyState(symbol: "exclamationmark.triangle", title: String(localized: "Couldn't load the questions"), detail: error ?? "")
                } else {
                    Form {
                        Section {
                            CoachSettingRow(def: questions[page], value: Binding(get: { values[questions[page].key] }, set: { values[questions[page].key] = $0 }))
                        } header: {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressView(value: Double(page + 1), total: Double(questions.count))
                                    .accessibilityLabel(Text("Question \(page + 1) of \(questions.count)"))
                                Text(questions[page].title).font(.title3.weight(.bold)).foregroundStyle(.primary).textCase(nil)
                            }
                            .padding(.bottom, 6)
                        }
                        if let error { Text(error).foregroundStyle(Theme.urgent) }
                    }
                }
            }
            .navigationTitle("Set up your coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { skipped = true; dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Back") { withAnimation { page -= 1 } }.disabled(page == 0 || busy)
                    Spacer()
                    if page < questions.count - 1 {
                        Button("Next") { withAnimation { page += 1 } }.buttonStyle(.glassProminent).tint(CoachStyle.accent)
                    } else {
                        Button { finish() } label: { if busy { ProgressView() } else { Text("Finish") } }
                            .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                            .disabled(busy || questions.isEmpty)
                    }
                }
            }
            .task { await load() }
        }
        .interactiveDismissDisabled(busy)
    }

    private func load() async {
        defer { loading = false }
        do {
            async let s = CoachAPI.schema()
            async let v = CoachAPI.settings()
            let schema = try await s
            let current = try await v
            let all = schema.groups.flatMap(\.settings)
            var qs = CoachOnboarding.keys.compactMap { k in all.first { $0.key == k } }
            if qs.isEmpty { qs = all.filter(\.onboarding) }
            questions = qs
            for q in qs { values[q.key] = current.values[q.key] ?? q.defaultValue }
        } catch { self.error = error.localizedDescription }
    }

    private func finish() {
        busy = true
        error = nil
        Task {
            do {
                var body: [String: JSONValue] = [:]
                for q in questions { body[q.key] = values[q.key] ?? q.defaultValue ?? .null }
                _ = try await CoachAPI.onboard(body)
                skipped = false
                Refresh.shared.bump()
                onDone()
                dismiss()
            } catch let e as APIError {
                error = e.fields.values.first?.first ?? e.message
                if let bad = e.fields.keys.first, let i = questions.firstIndex(where: { $0.key == bad }) { page = i }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
