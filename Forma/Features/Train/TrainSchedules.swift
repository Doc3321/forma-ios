import SwiftUI

private struct TrainSaveScheduleEntry: Encodable {
    let templateId: String?
    let weekday: String
    let weeks: [Int]?
    let position: Int
    let isOptional: Bool
    let isRest: Bool
    let label: String?
    let hoopsTemplateId: String?
    let hoopsKind: String?
    let plannedMinutes: Int?
    let id: String?
    let isFlexible: Bool
    let preferredWeekday: String?
}

private struct TrainSaveScheduleBody: Encodable {
    let name: String
    let description: String?
    let startDate: String
    let weeks: Int?
    let isActive: Bool
    let weekNotes: [TrainWeekNote]
    let entries: [TrainSaveScheduleEntry]
}

/// Weekdays in the user's calendar order (Sunday or Monday first).
private func trainWeekOrder() -> [String] {
    let first = max(1, min(7, Calendar.current.firstWeekday)) - 1
    return Array(TrainDates.weekdays[first...] + TrainDates.weekdays[..<first])
}

// MARK: - List

/// All schedules, active first (web: /train/schedule).
struct TrainSchedulesView: View {
    @State private var schedules = Resource<[TrainSchedule]>("/api/training/schedules")
    @State private var created: TrainEntryRef?
    @State private var creating = false

    var body: some View {
        List {
            Section {
                Text("A schedule puts your routines, practices and rest days on the week, so the calendar can show what's planned.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            if let e = schedules.error, schedules.value == nil { Section { ErrorBanner(text: e) } }
            let list = (schedules.value ?? []).sorted { ($0.isActive ? 0 : 1) < ($1.isActive ? 0 : 1) }
            if schedules.value != nil && list.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No schedules yet", systemImage: "calendar")
                    } description: {
                        Text("Import a training plan or start an empty week.")
                    } actions: {
                        NavigationLink { TrainImportView() } label: { Text("Import training") }
                            .buttonStyle(.glassProminent).tint(Theme.strength)
                        Button("New schedule") { Task { await create() } }.buttonStyle(.glass)
                    }
                }
            }
            if !list.isEmpty {
                Section("Your schedules") {
                    ForEach(list) { s in
                        NavigationLink { TrainScheduleEditorLoader(id: s.id) } label: { row(s) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Schedules")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { Task { await create() } } label: { Label("New schedule", systemImage: "plus") }
                    NavigationLink { TrainImportView() } label: { Label("Import training", systemImage: "doc.on.clipboard") }
                } label: { Image(systemName: "plus") }
                .disabled(creating)
                .accessibilityLabel("Add schedule")
            }
        }
        .live(schedules, every: 120)
        .navigationDestination(item: $created) { TrainScheduleEditorLoader(id: $0.id) }
    }

    private func row(_ s: TrainSchedule) -> some View {
        let days = trainWeekOrder().filter { d in s.entries.contains { !$0.isRest && $0.weekday == d } }
        return HStack(alignment: .top, spacing: 12) {
            TrainIconChip(symbol: "calendar", size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.name).font(.headline)
                Text([s.isActive ? nil : String(localized: "Paused"),
                      s.weeks.map { String(localized: "\($0) weeks") } ?? String(localized: "Repeats weekly"),
                      String(localized: "From \(TrainDates.format(s.startDate, .dateTime.day().month(.abbreviated)))")]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                Text(days.map { String($0.prefix(3)) }.joined(separator: " · ")).font(.caption.weight(.medium))
            }
        }
        .opacity(s.isActive ? 1 : 0.6)
    }

    private func create() async {
        creating = true
        defer { creating = false }
        do {
            let body = TrainSaveScheduleBody(name: String(localized: "My week"), description: nil, startDate: DateOnly.today, weeks: nil,
                                             isActive: true, weekNotes: [], entries: [])
            let s = try await API.shared.post("/api/training/schedules", body, as: TrainSchedule.self)
            TrainHaptics.success()
            Refresh.shared.bump()
            created = TrainEntryRef(id: s.id)
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Editor

struct TrainScheduleEditorLoader: View {
    let id: String
    @State private var schedule: Resource<TrainSchedule>

    init(id: String) {
        self.id = id
        _schedule = State(initialValue: Resource("/api/training/schedules/\(id)"))
    }

    var body: some View {
        Group {
            if let s = schedule.value {
                TrainScheduleEditorView(schedule: s).id(s.id + (s.entries.map(\.id).joined()))
            } else if let e = schedule.error {
                ContentUnavailableView {
                    Label("Couldn't load the schedule", systemImage: "exclamationmark.triangle")
                } description: { Text(e) } actions: {
                    Button("Try again") { Task { await schedule.load() } }
                }
            } else {
                ProgressView()
            }
        }
        .task { if schedule.value == nil { await schedule.load() } }
    }
}

/// Edits a schedule as a whole and saves it in one go: move, reorder, add, rest days, dates, pause.
struct TrainScheduleEditorView: View {
    let schedule: TrainSchedule

    private struct Draft: Equatable {
        var name: String
        var description: String
        var startDate: Date
        var weeks: Int
        var isActive: Bool
        var entries: [TrainScheduleEntry]
    }

    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft
    @State private var initial: Draft
    @State private var templates = Resource<[TrainTemplate]>("/api/templates/")
    @State private var hoopsTemplates = Resource<[TrainHoopsTemplate]>("/api/hoops/templates")
    @State private var editing: TrainEntryRef?
    @State private var adding: TrainEntryRef?
    @State private var exporting: TrainExportTarget?
    @State private var deleteConfirm = false
    @State private var saving = false

    init(schedule: TrainSchedule) {
        self.schedule = schedule
        let d = Draft(name: schedule.name, description: schedule.description ?? "",
                      startDate: DateOnly.parse(schedule.startDate) ?? Date(), weeks: schedule.weeks ?? 0,
                      isActive: schedule.isActive, entries: schedule.entries)
        _draft = State(initialValue: d)
        _initial = State(initialValue: d)
    }

    private var existingIds: Set<String> { Set(schedule.entries.map(\.id)) }
    private var dirty: Bool { draft != initial }

    var body: some View {
        List {
            Section {
                TextField("Program name", text: $draft.name).font(.title2.weight(.bold))
                TextField("Description (optional)", text: $draft.description, axis: .vertical)
                HStack(spacing: 8) {
                    StatusPill(text: draft.isActive ? String(localized: "Active") : String(localized: "Paused"),
                               color: draft.isActive ? Theme.ok : .secondary)
                    Text(endText).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            ForEach(trainWeekOrder(), id: \.self) { day in
                Section {
                    let list = dayEntries(day)
                    if list.isEmpty {
                        Text("Nothing planned").foregroundStyle(.secondary)
                    }
                    ForEach(list) { e in entryRow(e) }
                    Button { adding = TrainEntryRef(id: day) } label: { Label("Add to \(day)", systemImage: "plus") }
                        .tint(Theme.strength)
                } header: {
                    Text(day)
                }
            }

            Section("Any day of the week") {
                if let flex = draft.entries.first(where: { $0.isFlexible == true }) {
                    entryRow(flex)
                } else {
                    Button {
                        let individual = (hoopsTemplates.value ?? []).first { $0.kind == "Skills" && $0.name.localizedCaseInsensitiveContains("individual") }
                        draft.entries.append(TrainScheduleEntry(id: clientId(), templateId: nil, templateName: String(localized: "Competitive basketball"),
                                                                templateType: "Basketball", weekday: "Sunday", weeks: nil, position: 0,
                                                                isOptional: false, isRest: false, label: "Competitive basketball",
                                                                hoopsTemplateId: individual?.id, hoopsKind: "Game", plannedMinutes: 90,
                                                                isFlexible: true, slotKey: nil, preferredWeekday: nil))
                    } label: {
                        Label("Competitive basketball · once a week", systemImage: "plus")
                    }
                    .tint(Theme.hoops)
                }
            }

            Section("Schedule settings") {
                DatePicker("Start date", selection: $draft.startDate, displayedComponents: .date)
                TrainStepperRow(title: String(localized: "Program length"), value: $draft.weeks, range: 0...52) { v in
                    v == 0 ? String(localized: "Repeats until paused") : String(localized: "\(v) weeks")
                }
                Toggle(isOn: $draft.isActive) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Active")
                        Text("Paused schedules stay saved but leave the calendar.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button(role: .destructive) { deleteConfirm = true } label: {
                    Label("Delete schedule", systemImage: "trash").frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(draft.name.isEmpty ? schedule.name : draft.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { exporting = TrainExportTarget(title: schedule.name, path: "/api/training/schedules/\(schedule.id)/export") } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("Copy as training code")
            }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            if dirty {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button("Cancel") { draft = initial }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                        Button { Task { await save() } } label: {
                            Text("Save changes").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .controlSize(.large)
                        .disabled(saving)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: dirty)
        .live(every: 300) {
            await templates.load()
            await hoopsTemplates.load()
        }
        .sheet(item: $editing) { ref in
            if let current = draft.entries.first(where: { $0.id == ref.id }) {
                TrainScheduleEntrySheet(entry: entryBinding(ref.id, fallback: current), weeks: draft.weeks, order: trainWeekOrder(),
                                        onMove: { delta in move(ref.id, by: delta) },
                                        onRemove: { draft.entries.removeAll { $0.id == ref.id }; renumber() })
            }
        }
        .sheet(item: $adding) { ref in
            TrainScheduleAddSheet(day: ref.id, templates: templates.value ?? [], hoops: (hoopsTemplates.value ?? []).filter { $0.isAssessment != true }) { entry in
                draft.entries.append(entry)
                renumber()
            }
        }
        .sheet(item: $exporting) { TrainExportSheet(target: $0) }
        .confirmationDialog("Delete this schedule?", isPresented: $deleteConfirm, titleVisibility: .visible) {
            Button("Delete schedule", role: .destructive) {
                Task {
                    do {
                        try await API.shared.delete("/api/training/schedules/\(schedule.id)")
                        TrainHaptics.success()
                        Refresh.shared.bump()
                        dismiss()
                    } catch {
                        Toaster.shared.show(error.localizedDescription, error: true)
                    }
                }
            }
        } message: {
            Text("Its planned sessions leave the calendar. Logged workouts stay in your history.")
        }
    }

    private var endText: String {
        guard draft.weeks > 0, let end = Calendar.current.date(byAdding: .day, value: draft.weeks * 7 - 1, to: draft.startDate) else {
            return String(localized: "Repeats until paused")
        }
        return String(localized: "Runs until \(end.formatted(.dateTime.day().month(.abbreviated)))")
    }

    private func dayEntries(_ day: String) -> [TrainScheduleEntry] {
        draft.entries.filter { $0.isFlexible != true && $0.weekday == day }.sorted { $0.position < $1.position }
    }

    private func entryRow(_ e: TrainScheduleEntry) -> some View {
        Button { editing = TrainEntryRef(id: e.id) } label: {
            HStack(spacing: 12) {
                TrainIconChip(symbol: TrainText.sportSymbol(e.isRest ? "Rest" : (e.templateType ?? "Strength")),
                              tint: TrainText.sportColor(e.isRest ? "Rest" : (e.templateType ?? "Strength")), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.isRest ? (e.label ?? String(localized: "Rest day")) : (e.templateName ?? e.label ?? "—"))
                        .foregroundStyle(.primary)
                    let meta = [e.weeks.flatMap { w in w.isEmpty ? nil : String(localized: "Weeks \(w.map { String($0) }.joined(separator: ", "))") },
                                e.isOptional ? String(localized: "Optional") : nil,
                                e.plannedMinutes.map { String(localized: "\($0) min") }].compactMap { $0 }
                    if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
            }
        }
        .swipeActions {
            Button(role: .destructive) { draft.entries.removeAll { $0.id == e.id }; renumber() } label: { Label("Remove", systemImage: "trash") }
        }
    }

    /// A binding to one entry by id, safe while the entry is being removed.
    private func entryBinding(_ id: String, fallback: TrainScheduleEntry) -> Binding<TrainScheduleEntry> {
        Binding(
            get: { draft.entries.first { $0.id == id } ?? fallback },
            set: { new in
                guard let i = draft.entries.firstIndex(where: { $0.id == id }) else { return }
                var value = new
                if value.weekday != draft.entries[i].weekday { value.position = 999 }
                draft.entries[i] = value
                renumber()
            })
    }

    /// Positions are renumbered per day so the order is always 0..n.
    private func renumber() {
        for day in TrainDates.weekdays {
            let indices = draft.entries.indices
                .filter { draft.entries[$0].weekday == day && draft.entries[$0].isFlexible != true }
                .sorted { draft.entries[$0].position < draft.entries[$1].position }
            for (pos, i) in indices.enumerated() where draft.entries[i].position != pos { draft.entries[i].position = pos }
        }
    }

    private func move(_ id: String, by delta: Int) {
        guard let e = draft.entries.first(where: { $0.id == id }) else { return }
        var list = dayEntries(e.weekday)
        guard let i = list.firstIndex(where: { $0.id == id }), i + delta >= 0, i + delta < list.count else { return }
        list.swapAt(i, i + delta)
        for (pos, item) in list.enumerated() {
            if let k = draft.entries.firstIndex(where: { $0.id == item.id }) { draft.entries[k].position = pos }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let ids = existingIds
        let body = TrainSaveScheduleBody(
            name: draft.name.trimmed.isEmpty ? schedule.name : String(draft.name.trimmed.prefix(120)),
            description: draft.description.trimmed.isEmpty ? nil : draft.description.trimmed,
            startDate: DateOnly.string(draft.startDate),
            weeks: draft.weeks > 0 ? draft.weeks : nil,
            isActive: draft.isActive,
            weekNotes: schedule.weekNotes ?? [],
            entries: draft.entries.map { e in
                TrainSaveScheduleEntry(templateId: e.templateId, weekday: e.weekday, weeks: e.weeks, position: e.position,
                                       isOptional: e.isOptional, isRest: e.isRest, label: e.label, hoopsTemplateId: e.hoopsTemplateId,
                                       hoopsKind: e.hoopsKind, plannedMinutes: e.plannedMinutes, id: ids.contains(e.id) ? e.id : nil,
                                       isFlexible: e.isFlexible ?? false, preferredWeekday: e.preferredWeekday)
            })
        do {
            let saved = try await API.shared.put("/api/training/schedules/\(schedule.id)", body, as: TrainSchedule.self)
            let d = Draft(name: saved.name, description: saved.description ?? "", startDate: DateOnly.parse(saved.startDate) ?? draft.startDate,
                          weeks: saved.weeks ?? 0, isActive: saved.isActive, entries: saved.entries)
            draft = d
            initial = d
            TrainHaptics.success()
            Toaster.shared.show(String(localized: "Schedule saved"))
            Refresh.shared.bump()
        } catch {
            TrainHaptics.error()
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

/// Day, weeks, minutes, optional, order and removal for one scheduled session.
private struct TrainScheduleEntrySheet: View {
    @Binding var entry: TrainScheduleEntry
    let weeks: Int
    let order: [String]
    let onMove: (Int) -> Void
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if entry.isFlexible != true {
                    Picker("Day", selection: $entry.weekday) {
                        ForEach(order, id: \.self) { Text($0).tag($0) }
                    }
                }
                if weeks > 1 {
                    Section("Weeks") {
                        Toggle("Every week", isOn: Binding(get: { (entry.weeks ?? []).isEmpty }, set: { if $0 { entry.weeks = nil } else { entry.weeks = [1] } }))
                        if !(entry.weeks ?? []).isEmpty {
                            TrainFlowLayout(spacing: 6) {
                                ForEach(1...weeks, id: \.self) { n in
                                    let on = entry.weeks?.contains(n) ?? false
                                    TrainChip(text: "\(n)", selected: on) {
                                        var list = entry.weeks ?? []
                                        if on { list.removeAll { $0 == n } } else { list.append(n); list.sort() }
                                        entry.weeks = list.isEmpty ? nil : list
                                    }
                                }
                            }
                        }
                    }
                }
                if !entry.isRest {
                    TrainStepperRow(title: String(localized: "Planned minutes"),
                                    value: Binding(get: { entry.plannedMinutes ?? 0 }, set: { entry.plannedMinutes = $0 == 0 ? nil : $0 }),
                                    range: 0...240, step: 5) { $0 == 0 ? String(localized: "Auto") : String(localized: "\($0) min") }
                    Toggle("Optional", isOn: $entry.isOptional)
                }
                if entry.isFlexible != true {
                    Section {
                        Button { onMove(-1) } label: { Label("Earlier", systemImage: "arrow.up") }
                        Button { onMove(1) } label: { Label("Later", systemImage: "arrow.down") }
                    }
                }
                if let t = entry.templateId {
                    Section {
                        NavigationLink { TrainTemplateLoaderView(id: t) } label: { Label("Open routine", systemImage: "dumbbell") }
                    }
                }
                Section {
                    Button("Remove from schedule", role: .destructive) {
                        onRemove()
                        dismiss()
                    }
                }
            }
            .navigationTitle(entry.isRest ? (entry.label ?? String(localized: "Rest day")) : (entry.templateName ?? entry.label ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// What can be put on a day: a routine, a Hoops workout, a practice, or rest.
private struct TrainScheduleAddSheet: View {
    let day: String
    let templates: [TrainTemplate]
    let hoops: [TrainHoopsTemplate]
    let onAdd: (TrainScheduleEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { add(rest: true) } label: { Label("Rest day", systemImage: "moon.zzz") }
                    Button { add(practice: true) } label: { Label("Team practice", systemImage: "person.3") }
                }
                if !templates.isEmpty {
                    Section("Routines") {
                        ForEach(templates) { t in
                            Button { add(template: t) } label: {
                                Label(t.name, systemImage: TrainText.sportSymbol(t.type ?? "Strength"))
                            }
                        }
                    }
                }
                if !hoops.isEmpty {
                    Section("Hoops workouts") {
                        ForEach(hoops) { h in
                            Button { add(hoops: h) } label: { Label(h.name, systemImage: "basketball") }
                        }
                    }
                }
            }
            .tint(.primary)
            .navigationTitle("Add to \(day)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func add(rest: Bool = false, practice: Bool = false, template: TrainTemplate? = nil, hoops h: TrainHoopsTemplate? = nil) {
        var e = TrainScheduleEntry(id: clientId(), templateId: nil, templateName: nil, templateType: nil, weekday: day, weeks: nil,
                                   position: 999, isOptional: false, isRest: false, label: nil, hoopsTemplateId: nil, hoopsKind: nil,
                                   plannedMinutes: nil, isFlexible: false, slotKey: nil, preferredWeekday: nil)
        if rest {
            e.isRest = true
            e.label = String(localized: "Rest day")
        } else if practice {
            e.templateName = String(localized: "Team practice")
            e.templateType = "Basketball"
            e.hoopsKind = "TeamPractice"
            e.label = String(localized: "Team practice")
            e.plannedMinutes = 120
        } else if let template {
            e.templateId = template.id
            e.templateName = template.name
            e.templateType = template.type ?? "Strength"
        } else if let h {
            e.hoopsTemplateId = h.id
            e.templateName = h.name
            e.templateType = "Basketball"
            e.hoopsKind = h.kind
        }
        TrainHaptics.tick()
        onAdd(e)
        dismiss()
    }
}
