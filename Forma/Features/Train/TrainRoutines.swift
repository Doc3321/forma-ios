import SwiftUI

// MARK: - Save payload

private struct TrainSaveTemplateExercise: Encodable {
    let exerciseId: String
    let position: Int
    let supersetGroup: String?
    let targetSets: Int
    let targetRepsMin: Int
    let targetRepsMax: Int
    let targetRpe: Double?
    let restSeconds: Int
    let warmupSets: Int
    let notes: String?
    let targetRir: Double?
    let targetWeightKg: Double?
    let tempo: String?
    let targetDurationSeconds: Int?
    let details: JSONValue?
    let slotKey: String?
}

private struct TrainSaveTemplateBody: Encodable {
    let name: String
    let notes: String?
    let folder: String?
    let exercises: [TrainSaveTemplateExercise]
    let circuits: [TrainCircuit]
}

private struct TrainCreatedTemplate: Decodable { let id: String }
private struct TrainUpperSlotBody: Encodable { let templateId: String }

/// One exercise row while editing a routine.
struct TrainEditorItem: Codable, Hashable, Identifiable {
    var id: String
    var exerciseId: String
    var exerciseName: String
    var muscleGroup: String
    var supersetGroup: String?
    var targetSets: Int
    var targetRepsMin: Int
    var targetRepsMax: Int
    var targetRpe: Double?
    var restSeconds: Int
    var warmupSets: Int
    var notes: String
    var tracking: String
    var targetRir: Double?
    var targetWeightKg: Double?
    var tempo: String?
    var targetDurationSeconds: Int?
    var details: JSONValue?
    var slotKey: String?

    init(_ e: TrainTemplateExercise) {
        id = e.id
        exerciseId = e.exerciseId
        exerciseName = e.exerciseName
        muscleGroup = e.muscleGroup
        supersetGroup = e.supersetGroup
        targetSets = e.targetSets
        targetRepsMin = e.targetRepsMin
        targetRepsMax = e.targetRepsMax
        targetRpe = e.targetRpe
        restSeconds = e.restSeconds
        warmupSets = e.warmupSets ?? 0
        notes = e.notes ?? ""
        tracking = e.tracking ?? "WeightReps"
        targetRir = e.targetRir
        targetWeightKg = e.targetWeightKg
        tempo = e.tempo
        targetDurationSeconds = e.targetDurationSeconds
        details = e.details
        slotKey = e.slotKey
    }

    init(_ ex: TrainExercise) {
        let timed = ex.trackingKind == "Duration"
        id = clientId()
        exerciseId = ex.id
        exerciseName = ex.name
        muscleGroup = ex.muscleGroup
        supersetGroup = nil
        targetSets = 3
        targetRepsMin = timed ? 1 : 8
        targetRepsMax = timed ? 1 : 12
        targetRpe = nil
        restSeconds = 120
        warmupSets = 0
        notes = ""
        tracking = ex.trackingKind
        targetRir = nil
        targetWeightKg = nil
        tempo = nil
        targetDurationSeconds = timed ? 30 : nil
        details = nil
        slotKey = nil
    }
}

private struct TrainEditorDraft: Codable, Equatable {
    var name: String
    var folder: String
    var items: [TrainEditorItem]
    var circuits: [String: TrainCircuit]
}

// MARK: - Loader

/// Loads one routine by id, then opens it in the editor.
struct TrainTemplateLoaderView: View {
    let id: String
    @State private var template: Resource<TrainTemplate>

    init(id: String) {
        self.id = id
        _template = State(initialValue: Resource("/api/templates/\(id)"))
    }

    var body: some View {
        Group {
            if let t = template.value {
                TrainTemplateEditorView(template: t)
            } else if let e = template.error {
                ContentUnavailableView {
                    Label("Couldn't load the routine", systemImage: "exclamationmark.triangle")
                } description: { Text(e) } actions: {
                    Button("Try again") { Task { await template.load() } }
                }
            } else {
                ProgressView()
            }
        }
        .task { if template.value == nil { await template.load() } }
    }
}

// MARK: - Editor

/// Builds or edits a routine: exercises with targets, supersets and circuit timing (web: components/train/template-editor.tsx).
struct TrainTemplateEditorView: View {
    let template: TrainTemplate?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TrainEditorDraft
    @State private var initial: TrainEditorDraft
    @State private var openId: String?
    @State private var pickerOpen = false
    @State private var deleting: TrainTemplate?
    @State private var favorite: Bool?
    @State private var saving = false
    @State private var error: String?
    @State private var restored = false
    @State private var templates = Resource<[TrainTemplate]>("/api/templates/")
    @State private var goActive = false

    private static let groups = ["A", "B", "C", "D"]

    /// "Create this routine" from an upper slot of the coach plan: saving links slot 1 or 2 to the new routine.
    private let upperSlot: Int?

    init(template: TrainTemplate?, upperSlot: Int? = nil, suggestedName: String? = nil) {
        self.template = template
        self.upperSlot = template == nil ? upperSlot : nil
        let d = TrainEditorDraft(
            name: template?.name ?? suggestedName ?? "",
            folder: template?.folder ?? "",
            items: (template?.exercises ?? []).sorted { $0.position < $1.position }.map(TrainEditorItem.init),
            circuits: Dictionary((template?.circuits ?? []).map { ($0.group, $0) }, uniquingKeysWith: { a, _ in a }))
        _draft = State(initialValue: d)
        _initial = State(initialValue: d)
    }

    private var draftKey: String { "train.routineDraft.\(template?.id ?? "new")" }
    private var activeGroups: [String] { Self.groups.filter { g in draft.items.filter { $0.supersetGroup == g }.count >= 2 } }
    private var folders: [String] { Array(Set((templates.value ?? []).compactMap(\.folder))).sorted() }

    var body: some View {
        if let template, template.isRun {
            TrainRunRoutineView(template: template)
        } else {
            editor
        }
    }

    private var editor: some View {
        List {
            if restored {
                Section {
                    HStack {
                        Label("Unsaved changes restored.", systemImage: "arrow.uturn.backward.circle")
                        Spacer()
                        Button("Discard") {
                            draft = initial
                            restored = false
                            UserDefaults.standard.removeObject(forKey: draftKey)
                        }
                        .buttonStyle(.borderless)
                    }
                    .font(.subheadline)
                }
            }
            if let error { Section { ErrorBanner(text: error) } }

            Section {
                TextField("Routine name", text: $draft.name).font(.title3.weight(.semibold))
                HStack {
                    TextField("Folder (e.g. Push Pull Legs)", text: $draft.folder)
                    if !folders.isEmpty {
                        Menu {
                            ForEach(folders, id: \.self) { f in Button(f) { draft.folder = f } }
                            Button("No folder") { draft.folder = "" }
                        } label: { Image(systemName: "folder") }
                        .accessibilityLabel("Choose folder")
                    }
                }
            }

            if draft.items.isEmpty {
                Section {
                    EmptyState(symbol: "dumbbell", title: String(localized: "No exercises yet"), detail: String(localized: "Add the exercises this routine repeats."))
                }
            }

            Section {
                ForEach(Array(draft.items.enumerated()), id: \.element.id) { index, item in
                    itemRow(index: index, item: item)
                }
                .onMove { from, to in draft.items.move(fromOffsets: from, toOffset: to) }
                .onDelete { draft.items.remove(atOffsets: $0) }
                Button { pickerOpen = true } label: { Label("Add exercises", systemImage: "plus.circle.fill") }
                    .tint(Theme.strength)
            } header: {
                if !draft.items.isEmpty {
                    Text("\(TrainText.exerciseCount(draft.items.count)) · \(TrainText.setCount(draft.items.reduce(0) { $0 + $1.targetSets }))")
                }
            }

            ForEach(activeGroups, id: \.self) { g in
                Section {
                    Toggle("Run as a timed circuit", isOn: Binding(
                        get: { draft.circuits[g] != nil },
                        set: { on in draft.circuits[g] = on ? (draft.circuits[g] ?? TrainCircuit.standard(g)) : nil }))
                    if draft.circuits[g] != nil {
                        TrainStepperRow(title: String(localized: "Work"), value: circuitBinding(g, \.workSeconds), range: 5...600, step: 5) { Durations.clock(Double($0)) }
                        TrainStepperRow(title: String(localized: "Transition"), value: circuitBinding(g, \.transitionSeconds), range: 0...300, step: 5) { Durations.clock(Double($0)) }
                        TrainStepperRow(title: String(localized: "Rest between rounds"), value: circuitBinding(g, \.roundRestSeconds), range: 0...900, step: 15) { Durations.clock(Double($0)) }
                    }
                } header: { Label("Superset \(g)", systemImage: "link") }
            }

            if let template {
                Section {
                    Button { start(template) } label: { Label("Start this routine", systemImage: "play.fill") }
                        .disabled(dirty)
                    Button(role: .destructive) { deleting = template } label: { Label("Delete routine", systemImage: "trash") }
                } footer: {
                    if dirty { Text("Save your changes before starting.") }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(template == nil ? String(localized: "New routine") : String(localized: "Edit routine"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let template {
                ToolbarItem(placement: .primaryAction) {
                    let on = favorite ?? template.favorite
                    Button {
                        TrainFavorites.toggle(template, current: on) { favorite = $0 }
                    } label: {
                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Color.yellow : Color.primary)
                    }
                    .accessibilityLabel(on ? Text("Remove from favorites") : Text("Add to favorites"))
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(draft.name.trimmed.isEmpty || draft.items.isEmpty || saving)
            }
        }
        .sheet(isPresented: $pickerOpen) {
            TrainExercisePicker(title: "Add exercises", multiple: true) { picked in
                draft.items.append(contentsOf: picked.map(TrainEditorItem.init))
                openId = nil
            }
        }
        .trainRoutineDelete($deleting) {
            UserDefaults.standard.removeObject(forKey: draftKey)
            dismiss()
        }
        .trainActiveDestination($goActive)
        .live(templates, every: 300)
        .onAppear(perform: restoreDraft)
        .onChange(of: draft) { _, new in persistDraft(new) }
    }

    private var dirty: Bool { draft != initial }

    private func circuitBinding(_ g: String, _ key: WritableKeyPath<TrainCircuit, Int>) -> Binding<Int> {
        Binding(
            get: { (draft.circuits[g] ?? TrainCircuit.standard(g))[keyPath: key] },
            set: { v in
                var c = draft.circuits[g] ?? TrainCircuit.standard(g)
                c[keyPath: key] = v
                draft.circuits[g] = c
            })
    }

    private func itemBinding(_ id: String, fallback: TrainEditorItem) -> Binding<TrainEditorItem> {
        Binding(
            get: { draft.items.first { $0.id == id } ?? fallback },
            set: { new in if let i = draft.items.firstIndex(where: { $0.id == id }) { draft.items[i] = new } })
    }

    @ViewBuilder
    private func itemRow(index: Int, item: TrainEditorItem) -> some View {
        let binding = itemBinding(item.id, fallback: item)
        DisclosureGroup(isExpanded: Binding(get: { openId == item.id }, set: { openId = $0 ? item.id : nil })) {
            TrainEditorItemFields(item: binding, groups: Self.groups)
            HStack {
                Button { move(index, by: -1) } label: { Label("Up", systemImage: "arrow.up") }.disabled(index == 0)
                Spacer()
                Button { move(index, by: 1) } label: { Label("Down", systemImage: "arrow.down") }.disabled(index == draft.items.count - 1)
                Spacer()
                Button(role: .destructive) {
                    draft.items.removeAll { $0.id == item.id }
                } label: { Label("Remove", systemImage: "trash") }
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .font(.title3)
        } label: {
            HStack(spacing: 10) {
                TrainExerciseAvatar(name: item.exerciseName, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if let g = item.supersetGroup {
                            Text(g).font(.caption2.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).background(Theme.strength, in: .capsule)
                        }
                        Text(item.exerciseName).font(.headline).foregroundStyle(.primary)
                    }
                    Text(summary(item)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func summary(_ i: TrainEditorItem) -> String {
        var parts: [String] = []
        if i.warmupSets > 0 { parts.append("\(i.warmupSets)W") }
        if i.tracking == "Duration" {
            parts.append("\(i.targetSets) × \(Durations.clock(Double(i.targetDurationSeconds ?? 0)))")
        } else {
            parts.append("\(i.targetSets) × \(i.targetRepsMin == i.targetRepsMax ? "\(i.targetRepsMin)" : "\(i.targetRepsMin)–\(i.targetRepsMax)")")
        }
        if let w = i.targetWeightKg, w > 0 { parts.append("@ \(TrainFormat.weightUnit(w))") }
        parts.append(i.restSeconds == 0 ? String(localized: "no rest") : Durations.clock(Double(i.restSeconds)))
        return parts.joined(separator: " · ")
    }

    private func move(_ index: Int, by delta: Int) {
        let j = index + delta
        guard j >= 0, j < draft.items.count else { return }
        draft.items.swapAt(index, j)
    }

    private func start(_ t: TrainTemplate) {
        Task { goActive = await TrainStarter.start(TrainStartBody(templateId: t.id)) }
    }

    private func restoreDraft() {
        guard !restored, draft == initial,
              let data = UserDefaults.standard.data(forKey: draftKey),
              let saved = try? JSONDecoder().decode(TrainEditorDraft.self, from: data), saved != initial else { return }
        draft = saved
        restored = true
    }

    private func persistDraft(_ d: TrainEditorDraft) {
        if d == initial { UserDefaults.standard.removeObject(forKey: draftKey); return }
        if let data = try? JSONEncoder().encode(d) { UserDefaults.standard.set(data, forKey: draftKey) }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let groups = activeGroups
        let body = TrainSaveTemplateBody(
            name: String(draft.name.trimmed.prefix(120)),
            notes: template?.notes,
            folder: draft.folder.trimmed.isEmpty ? nil : String(draft.folder.trimmed.prefix(60)),
            exercises: draft.items.enumerated().map { index, i in
                // A superset of one isn't a superset.
                let group = i.supersetGroup.flatMap { groups.contains($0) ? $0 : nil }
                return TrainSaveTemplateExercise(
                    exerciseId: i.exerciseId, position: index, supersetGroup: group, targetSets: i.targetSets,
                    targetRepsMin: i.targetRepsMin, targetRepsMax: max(i.targetRepsMin, i.targetRepsMax), targetRpe: i.targetRpe,
                    restSeconds: i.restSeconds, warmupSets: i.warmupSets, notes: i.notes.trimmed.isEmpty ? nil : String(i.notes.trimmed.prefix(500)),
                    targetRir: i.targetRir, targetWeightKg: i.targetWeightKg, tempo: i.tempo,
                    targetDurationSeconds: i.tracking == "Duration" ? i.targetDurationSeconds : nil, details: i.details, slotKey: i.slotKey)
            },
            circuits: groups.compactMap { draft.circuits[$0] })
        do {
            if let template {
                try await API.shared.put("/api/templates/\(template.id)", body)
            } else if let slot = upperSlot {
                let created = try await API.shared.post("/api/templates/", body, as: TrainCreatedTemplate.self)
                try await API.shared.put("/api/coach/me/strength/slots/\(slot)", TrainUpperSlotBody(templateId: created.id))
            } else {
                try await API.shared.post("/api/templates/", body)
            }
            UserDefaults.standard.removeObject(forKey: draftKey)
            initial = draft
            restored = false
            TrainHaptics.success()
            Toaster.shared.show(String(localized: "Routine saved"))
            Refresh.shared.bump()
            dismiss()
        } catch let e as APIError {
            error = e.fields.values.flatMap { $0 }.first ?? e.message
            TrainHaptics.error()
        } catch {
            self.error = error.localizedDescription
            TrainHaptics.error()
        }
    }
}

/// Targets for one routine exercise.
private struct TrainEditorItemFields: View {
    @Binding var item: TrainEditorItem
    let groups: [String]

    var body: some View {
        TrainStepperRow(title: String(localized: "Sets"), value: $item.targetSets, range: 1...20)
        if item.tracking == "Duration" {
            TrainStepperRow(title: String(localized: "Time per set"),
                            value: Binding(get: { item.targetDurationSeconds ?? 30 }, set: { item.targetDurationSeconds = $0 }),
                            range: 5...3600, step: 5) { Durations.clock(Double($0)) }
        } else {
            TrainStepperRow(title: String(localized: "Reps from"), value: Binding(get: { item.targetRepsMin }, set: { v in
                item.targetRepsMin = v
                if item.targetRepsMax < v { item.targetRepsMax = v }
            }), range: 1...100)
            TrainStepperRow(title: String(localized: "Reps to"), value: Binding(get: { item.targetRepsMax }, set: { v in
                item.targetRepsMax = max(v, item.targetRepsMin)
            }), range: 1...100)
        }
        TrainStepperRow(title: String(localized: "Warm-up sets"), value: $item.warmupSets, range: 0...10)
        TrainStepperRow(title: String(localized: "Rest"), value: $item.restSeconds, range: 0...900, step: 15) {
            $0 == 0 ? String(localized: "Off") : Durations.clock(Double($0))
        }
        if item.tracking != "Duration" {
            HStack {
                Text("Target weight")
                Spacer()
                TextField("Optional", text: Binding(
                    get: { item.targetWeightKg.map { TrainNumberField.raw((Units.fromKg($0) * 100).rounded() / 100) } ?? "" },
                    set: { raw in
                        let v = TrainFormat.parse(raw) ?? 0
                        item.targetWeightKg = v > 0 ? min(1000, (Units.toKg(v) * 1000).rounded() / 1000) : nil
                    }))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                Text(Units.weightUnit).foregroundStyle(.secondary)
            }
            Picker("Target RPE", selection: Binding(get: { item.targetRpe ?? 0 }, set: { item.targetRpe = $0 == 0 ? nil : $0 })) {
                Text("None").tag(0.0)
                ForEach([6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5, 10.0], id: \.self) { Text(Units.trim($0, 1)).tag($0) }
            }
        }
        Picker("Superset", selection: $item.supersetGroup) {
            Text("None").tag(String?.none)
            ForEach(groups, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        TextField("Notes (cues, seat height…)", text: $item.notes, axis: .vertical).lineLimit(1...4)
    }
}

/// Running routines are steps for the run recorder: shown read-only here, recorded from Run.
private struct TrainRunRoutineView: View {
    let template: TrainTemplate

    var body: some View {
        List {
            Section {
                Label("Running routine", systemImage: "figure.run").foregroundStyle(Theme.run)
                if let notes = template.notes, !notes.isEmpty { Text(notes) }
            }
            Section("Steps") {
                ForEach(Array((template.steps ?? []).enumerated()), id: \.offset) { i, step in
                    Text(describe(step)).font(.subheadline)
                }
            }
            Section {
                NavigationLink { RunHomeView() } label: { Label("Record it in Run", systemImage: "record.circle") }
            } footer: {
                Text("Running routines are edited and recorded in Run.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(template.name)
    }

    private func describe(_ step: JSONValue) -> String {
        let kind = step["kind"]?.string?.capitalized ?? String(localized: "Step")
        var parts = [kind]
        if let reps = step["repeats"]?.number, let inner = step["steps"]?.array {
            return "\(Int(reps)) × (" + inner.map(describe).joined(separator: ", ") + ")"
        }
        if let km = step["distanceKm"]?.number { parts.append(Units.distance(km * 1000)) }
        if let s = step["durationSeconds"]?.number { parts.append(Durations.clock(s)) }
        if let z = step["zone"]?.string { parts.append(z) }
        if let i = step["intensity"]?.string { parts.append(i) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Programs

private struct TrainCopyProgramBody: Encodable { let folder: String? }

/// A shared program: start a day as is, or copy every day into your routines (web: /train/programs/[slug]).
struct TrainProgramView: View {
    let slug: String
    @State private var programs = Resource<[TrainProgram]>("/api/programs/")
    @State private var templates = Resource<[TrainTemplate]>("/api/templates/")
    @State private var copying = false
    @State private var open: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let program = programs.value?.first(where: { $0.slug == slug }) {
                content(program)
            } else if programs.value != nil {
                EmptyState(symbol: "doc.on.doc", title: String(localized: "This program isn't available."), detail: "")
            } else if let e = programs.error {
                ErrorBanner(text: e)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(programs.value?.first { $0.slug == slug }?.name ?? "")
        .live(every: 600) {
            await programs.load()
            await templates.load()
        }
    }

    @ViewBuilder
    private func content(_ p: TrainProgram) -> some View {
        let already = (templates.value ?? []).contains { $0.folder == p.name }
        Section {
            if let d = p.description { Text(d).foregroundStyle(.secondary) }
            HStack {
                StatTile(value: "\(p.routines.count)", label: String(localized: "Days"))
                StatTile(value: "\(p.routines.reduce(0) { $0 + $1.exercises.count })", label: String(localized: "Exercises"))
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        }
        Section {
            Button { Task { await copy(p) } } label: {
                Label(already ? "Add another copy" : "Add all to my routines", systemImage: "plus.square.on.square")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.strength)
            .disabled(copying)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            if already {
                Text("Already in your routines, in the “\(p.name)” folder. Adding again makes a second copy.")
            } else {
                Text("Copies every day into your routines so you can tweak weights, sets and notes. Or just start a day.")
            }
        }
        Section("Days") {
            ForEach(p.routines) { r in
                DisclosureGroup(isExpanded: Binding(get: { open.contains(r.id) }, set: { if $0 { open.insert(r.id) } else { open.remove(r.id) } })) {
                    ForEach(Array(r.exercises.enumerated()), id: \.offset) { i, e in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(i + 1)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary).frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.exerciseName)
                                Text([e.warmupSets > 0 ? "\(e.warmupSets) warm-up" : nil, TrainText.setCount(e.targetSets), "\(e.targetRepsMin)–\(e.targetRepsMax)"]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                if let n = e.notes { Text(n).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    NavigationLink { TrainStartView(request: TrainStartBody(programRoutineId: r.id)) } label: {
                        Label("Start \(r.name)", systemImage: "play.fill").foregroundStyle(Theme.strength)
                    }
                } label: {
                    HStack(spacing: 12) {
                        TrainIconChip(symbol: "dumbbell.fill", size: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.headline)
                            Text("\(TrainText.exerciseCount(r.exercises.count)) · \(TrainText.setCount(r.exercises.reduce(0) { $0 + $1.targetSets }))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func copy(_ p: TrainProgram) async {
        copying = true
        defer { copying = false }
        do {
            let result = try await API.shared.post("/api/programs/\(p.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p.slug)/copy",
                                                   TrainCopyProgramBody(folder: nil), as: TrainCopyProgramResult.self)
            TrainHaptics.success()
            Toaster.shared.show(String(localized: "\(result.count ?? p.routines.count) routines added"))
            Refresh.shared.bump()
            dismiss()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}
