import SwiftUI

// MARK: - Number fields

/// An optional number typed as text (keeps "7." while typing; empty = nil).
struct CoachNumberField: View {
    let title: String
    @Binding var value: Double?
    var unit: String? = nil
    var decimals = true
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField(unit ?? "", text: $text)
                .keyboardType(decimals ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
                .onChange(of: text) { _, t in
                    let n = Double(t.replacingOccurrences(of: ",", with: ".").trimmed)
                    if t.trimmed.isEmpty { value = nil } else if let n { value = n }
                }
            if let unit { Text(unit).foregroundStyle(.secondary) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { text = value.map { $0.clean } ?? "" }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
    }
}

/// An optional whole number.
struct CoachIntField: View {
    let title: String
    @Binding var value: Int?
    var unit: String? = nil

    var body: some View {
        CoachNumberField(title: title, value: Binding(get: { value.map(Double.init) }, set: { value = $0.map { Int(min(max($0, 0), 1_000_000).rounded()) } }), unit: unit, decimals: false)
    }
}

/// Seconds typed as m:ss (or plain seconds).
struct CoachClockField: View {
    let title: String
    @Binding var seconds: Int?
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("m:ss", text: $text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
                .onChange(of: text) { _, t in
                    if t.trimmed.isEmpty { seconds = nil } else if let s = WorkoutDocFormat.parseClock(t) { seconds = s }
                }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { text = seconds.map { WorkoutDocFormat.clock($0) } ?? "" }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
    }
}

/// A two-value range ([fast, slow] pace or [lo, hi]) edited as two fields.
struct CoachRangeField: View {
    let title: String
    @Binding var range: [Double]?
    var clock = false
    var unit: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            if clock {
                CoachClockField(title: String(localized: "From"), seconds: part(0))
                CoachClockField(title: String(localized: "To"), seconds: part(1))
            } else {
                CoachIntField(title: String(localized: "From"), value: part(0), unit: unit)
                CoachIntField(title: String(localized: "To"), value: part(1), unit: unit)
            }
        }
    }

    private func part(_ i: Int) -> Binding<Int?> {
        Binding(get: {
            guard let r = range, r.count == 2 else { return nil }
            return Int(r[i].rounded())
        }, set: { v in
            var r = (range?.count == 2 ? range : nil) ?? [0, 0]
            r[i] = Double(v ?? 0)
            range = r.allSatisfy { $0 == 0 } ? nil : r
        })
    }
}

// MARK: - Dose

struct WorkoutDoseEditor: View {
    @Binding var dose: WorkoutDose

    var body: some View {
        Picker("Dose", selection: Binding(get: { dose.kind }, set: { dose = dose.converted(to: $0) })) {
            ForEach(WorkoutDose.Kind.allCases) { Text($0.title).tag($0) }
        }
        switch dose.kind {
        case .time: CoachClockField(title: String(localized: "Time"), seconds: $dose.timeS)
        case .distance: CoachNumberField(title: String(localized: "Distance"), value: $dose.distanceM, unit: "m", decimals: false)
        case .reps: CoachIntField(title: String(localized: "Reps"), value: $dose.reps)
        case .shots: CoachIntField(title: String(localized: "Shots"), value: $dose.shots)
        case .setsReps:
            CoachIntField(title: String(localized: "Sets"), value: $dose.sets)
            CoachIntField(title: String(localized: "Reps"), value: $dose.reps)
        case .setsTime:
            CoachIntField(title: String(localized: "Sets"), value: $dose.sets)
            CoachClockField(title: String(localized: "Time per set"), seconds: $dose.timeS)
        case .contacts: CoachIntField(title: String(localized: "Foot contacts"), value: $dose.contacts)
        case .open: Text("Finish the step with a lap press.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Target

struct WorkoutTargetEditor: View {
    @Binding var target: WorkoutTarget
    let sport: String

    private static let zones = ["Z1", "Z2", "Z3", "Z4", "Z5"]

    var body: some View {
        CoachNumberField(title: "RPE", value: $target.rpe)
        if sport == "basketball" || sport == "hybrid" {
            CoachNumberField(title: String(localized: "Makes"), value: $target.makes, decimals: false)
            CoachNumberField(title: String(localized: "Make %"), value: $target.makePct, unit: "%", decimals: false)
            CoachClockField(title: String(localized: "Beat the clock"), seconds: Binding(get: { target.timeSMax.map { Int($0) } }, set: { target.timeSMax = $0.map(Double.init) }))
        }
        if sport == "strength" || sport == "hybrid" || sport == "mobility" {
            CoachNumberField(title: String(localized: "Load"), value: $target.loadKg, unit: "kg")
            CoachNumberField(title: "% 1RM", value: $target.pct1rm, unit: "%", decimals: false)
            CoachNumberField(title: "RIR", value: $target.rir, decimals: false)
        }
        if sport == "run" || sport == "hybrid" {
            CoachRangeField(title: String(localized: "Pace per km"), range: $target.paceSPerKm, clock: true)
        }
        if sport == "ride" {
            CoachRangeField(title: String(localized: "Power"), range: $target.powerW, unit: "W")
            CoachRangeField(title: "% FTP", range: $target.ftpPct, unit: "%")
        }
        if ["run", "ride", "hybrid", "basketball"].contains(sport) {
            Picker(String(localized: "Heart-rate zone"), selection: Binding(get: { target.hrZone ?? "" }, set: { target.hrZone = $0.isEmpty ? nil : $0 })) {
                Text("None").tag("")
                ForEach(Self.zones, id: \.self) { Text($0).tag($0) }
            }
            CoachRangeField(title: String(localized: "Heart rate"), range: $target.hrBpm, unit: "bpm")
        }
        if sport == "run" || sport == "ride" {
            CoachNumberField(title: String(localized: "Cadence"), value: $target.cadence, decimals: false)
        }
    }
}

// MARK: - Step editor

struct WorkoutStepEditor: View {
    let sport: String
    var onSave: (WorkoutDocStep) -> Void
    @State private var step: WorkoutDocStep
    private let original: WorkoutDocStep
    @Environment(\.dismiss) private var dismiss

    private static let kinds = ["", "work", "rep", "recovery", "warmup", "cooldown", "rest"]

    init(step: WorkoutDocStep, sport: String, onSave: @escaping (WorkoutDocStep) -> Void) {
        self.sport = sport
        self.onSave = onSave
        _step = State(initialValue: step)
        original = step
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(WorkoutDocFormat.refName(step.ref) ?? String(localized: "Step name"), text: Binding(get: { step.name ?? "" }, set: { step.name = $0.isEmpty ? nil : $0 }))
                    if let ref = step.ref {
                        LabeledContent("From library") { Text(WorkoutDocFormat.refName(ref) ?? ref).foregroundStyle(.secondary) }
                    }
                    Picker("Type", selection: Binding(get: { step.kind ?? "" }, set: { step.kind = $0.isEmpty ? nil : $0 })) {
                        ForEach(Self.kinds, id: \.self) { k in Text(Self.kindTitle(k)).tag(k) }
                    }
                }
                Section("Dose") { WorkoutDoseEditor(dose: $step.dose) }
                Section("Target") {
                    WorkoutTargetEditor(target: Binding(get: { step.target ?? WorkoutTarget() }, set: { step.target = $0.isEmpty ? nil : $0 }), sport: sport)
                }
                Section {
                    Stepper(value: Binding(get: { step.repeats ?? 1 }, set: { step.repeats = $0 > 1 ? $0 : nil }), in: 1...30) {
                        Text("Repeat \(step.repeats ?? 1)×")
                    }
                    if (step.repeats ?? 1) > 1 {
                        Toggle("Recovery between reps", isOn: Binding(get: { step.recovery != nil }, set: { on in
                            step.recovery = on ? WorkoutDocRecovery(dose: WorkoutDose(timeS: 60), target: nil) : nil
                        }))
                        if step.recovery != nil {
                            WorkoutDoseEditor(dose: Binding(get: { step.recovery?.dose ?? WorkoutDose(timeS: 60) }, set: { step.recovery?.dose = $0 }))
                        }
                    }
                } header: { Text("Repeat") } footer: { Text("For reps like 6×400 m with a jog between. To repeat a group of steps, use the block's Repeat.") }
                Section("Note") {
                    TextField(String(localized: "Cue or note"), text: Binding(get: { step.note ?? "" }, set: { step.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .navigationTitle(step.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { onSave(step); dismiss() } }
            }
        }
        // A swipe down doesn't drop what was typed; Cancel does.
        .interactiveDismissDisabled(step != original)
    }

    static func kindTitle(_ k: String) -> String {
        switch k {
        case "work": String(localized: "Work")
        case "rep": String(localized: "Rep")
        case "recovery": String(localized: "Recovery")
        case "warmup": String(localized: "Warm-up")
        case "cooldown": String(localized: "Cool-down")
        case "rest": String(localized: "Rest")
        default: String(localized: "Auto")
        }
    }
}

// MARK: - Repeat group

/// Repeat a whole block ×N with rest between rounds.
struct WorkoutRepeatSheet: View {
    let block: WorkoutDocBlock
    var onSave: (Int?, Int?) -> Void
    @State private var rounds = 1
    @State private var rest = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $rounds, in: 1...20) { Text("Rounds: \(rounds)") }
                    Stepper(value: $rest, in: 0...600, step: 15) { Text("Rest between rounds: \(WorkoutDocFormat.clock(rest))") }
                        .disabled(rounds <= 1)
                } footer: {
                    Text("Every step in \(WorkoutDocBlock.kindTitle(block.kind)) runs \(rounds) times.")
                }
            }
            .navigationTitle("Repeat group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onSave(rounds > 1 ? rounds : nil, rounds > 1 && rest > 0 ? rest : nil); dismiss() }
                }
            }
            .onAppear { rounds = block.repeats ?? 1; rest = block.restBetweenS ?? 0 }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Library picker

/// Drill / exercise library (GET /api/coach/library) filtered by equipment, space and level.
struct WorkoutLibraryPicker: View {
    let sport: String
    var onPick: (WorkoutDocStep) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: String = "all"
    @State private var query = ""
    @State private var equipment: Set<String> = []
    @State private var space = ""
    @State private var level = 0
    @State private var items: [CoachLibraryItem] = []
    @State private var loading = false
    @State private var error: String?
    /// How many of each were added: the library stays open to add several.
    @State private var added: [String: Int] = [:]

    static let equipmentTags = ["ball", "two_balls", "cones", "chair", "wall", "partner", "rebounder", "hoop", "tennis_ball", "pad",
                                "barbell", "dumbbell", "kettlebell", "band", "box", "sled", "med_ball", "bench", "pullup_bar", "none"]
    static let spaces = ["any", "half_court", "full_court", "driveway", "gym_floor"]

    private var queryKey: String { "\(kind)|\(query)|\(equipment.sorted())|\(space)|\(level)" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Kind", selection: $kind) {
                        Text("All").tag("all")
                        Text("Drills").tag("drill")
                        Text("Exercises").tag("exercise")
                    }
                    .pickerStyle(.segmented)
                    Menu {
                        ForEach(Self.equipmentTags, id: \.self) { tag in
                            Button {
                                if equipment.contains(tag) { equipment.remove(tag) } else { equipment.insert(tag) }
                            } label: {
                                if equipment.contains(tag) { Label(Self.tagTitle(tag), systemImage: "checkmark") } else { Text(Self.tagTitle(tag)) }
                            }
                        }
                    } label: {
                        LabeledContent("Equipment") {
                            Text(equipment.isEmpty ? String(localized: "Any") : equipment.sorted().map(Self.tagTitle).joined(separator: ", ")).lineLimit(1)
                        }
                    }
                    Picker("Space", selection: $space) {
                        Text("Any").tag("")
                        ForEach(Self.spaces, id: \.self) { Text(Self.tagTitle($0)).tag($0) }
                    }
                    Picker("Level", selection: $level) {
                        Text("Any").tag(0)
                        Text("Beginner").tag(1)
                        Text("Intermediate").tag(2)
                        Text("Advanced").tag(3)
                    }
                }
                Section {
                    if let error { ErrorBanner(text: error) }
                    ForEach(items) { item in
                        Button {
                            onPick(item.step())
                            added[item.id, default: 0] += 1
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: { row(item) }
                            .accessibilityHint(Text("Adds this to the block"))
                    }
                    if items.isEmpty && !loading && error == nil {
                        Text("Nothing matches. Loosen a filter.").foregroundStyle(.secondary)
                    }
                } header: { if loading { ProgressView() } }
            }
            .searchable(text: $query, prompt: Text("Search drills and exercises"))
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        let total = added.values.reduce(0, +)
                        Text(total == 0 ? "Done" : "Done (\(total))")
                    }
                }
            }
            .task(id: queryKey) {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                await load()
            }
            .onAppear {
                if sport == "basketball" { kind = "drill" } else if sport == "strength" || sport == "mobility" { kind = "exercise" }
            }
        }
    }

    private func row(_ item: CoachLibraryItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(item.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Spacer()
                if let d = item.defaultDose { Text(d.label).font(.footnote.monospacedDigit()).foregroundStyle(.secondary) }
                if let n = added[item.id] {
                    Label("\(n)", systemImage: "checkmark.circle.fill").font(.footnote.weight(.bold)).foregroundStyle(Theme.ok).accessibilityLabel(Text("Added \(n)"))
                }
            }
            let meta: [String] = [item.category.map(Self.tagTitle), item.level.map { String(localized: "Level \($0)") }, item.impact.map { String(localized: "\(Self.tagTitle($0)) impact") },
                        (item.equipment ?? []).isEmpty ? nil : item.equipment!.map(Self.tagTitle).joined(separator: ", ")].compactMap { $0 }
            if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            if let cue = item.cue { Text(cue).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
        .accessibilityElement(children: .combine)
    }

    static func tagTitle(_ t: String) -> String {
        let s = t.replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            items = try await CoachAPI.library(kind: kind == "all" ? nil : kind, query: query, equipment: equipment,
                                               space: space.isEmpty ? nil : space, level: level == 0 ? nil : level)
            error = nil
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }
}
