import Charts
import SwiftUI

// MARK: - Picker

/// Search the library and pick one or several exercises (web: components/train/exercise-picker.tsx).
struct TrainExercisePicker: View {
    let title: LocalizedStringKey
    let multiple: Bool
    /// Exercises already in the routine or workout: marked, still pickable.
    var used: Set<String> = []
    let onPick: ([TrainExercise]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var library = TrainLibrary.shared
    @State private var query = ""
    @State private var muscle: String?
    @State private var recent: [TrainExercise] = []
    @State private var selected: [TrainExercise] = []
    @State private var createOpen = false

    var body: some View {
        let found = TrainExerciseSearch.search(library.exercises, query)
        let filtered = found.filter { muscle == nil || $0.muscleGroup == muscle }
        let recentRows = query.trimmed.isEmpty && muscle == nil ? recent : []
        // Listed once: the recent ones aren't repeated below.
        let rest = recentRows.isEmpty ? filtered : filtered.filter { ex in !recentRows.contains { $0.id == ex.id } }
        NavigationStack {
            List {
                muscleChips.trainChipRow()
                if library.exercises.isEmpty, let error = library.error {
                    Section {
                        ErrorBanner(text: error)
                        Button("Try again") { Task { await library.load() } }
                    }
                }
                if !recentRows.isEmpty {
                    Section("Recent") { ForEach(recentRows) { row($0) } }
                }
                Section {
                    if library.exercises.isEmpty && library.error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if filtered.isEmpty {
                        if !found.isEmpty {
                            Button { muscle = nil } label: {
                                Label { Text(verbatim: "\(CoachL10n.pick("Search all muscle groups", "חיפוש בכל קבוצות השריר")) (\(found.count))") } icon: { Image(systemName: "magnifyingglass") }
                            }
                        }
                        createButton
                    } else {
                        ForEach(rest) { row($0) }
                        if !query.trimmed.isEmpty { createButton }
                    }
                } header: {
                    if query.trimmed.isEmpty && muscle == nil { Text("All exercises") } else { Text("Results") }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .autocorrectionDisabled()
            .safeAreaInset(edge: .bottom) { if multiple && !selected.isEmpty { addBar } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { createOpen = true } label: { Image(systemName: "plus") }.accessibilityLabel("New exercise")
                }
            }
            .task { await library.load() }
            .task {
                recent = Array(((try? await API.shared.get("/api/exercises/recent?limit=10", as: [TrainExercise].self)) ?? []).prefix(6))
            }
            .sheet(isPresented: $createOpen) {
                TrainExerciseForm(initialName: query.trimmed, initialMuscle: muscle ?? "Chest") { created in
                    if multiple {
                        if !selected.contains(where: { $0.id == created.id }) { selected.append(created) }
                        query = ""
                        muscle = nil
                    } else {
                        onPick([created])
                        dismiss()
                    }
                }
            }
        }
        // A stray swipe down doesn't throw away what was ticked; Cancel does.
        .interactiveDismissDisabled(!selected.isEmpty)
    }

    private var createButton: some View {
        Button { createOpen = true } label: {
            Label(query.trimmed.isEmpty ? "New exercise" : "Create “\(query.trimmed)”", systemImage: "plus.circle.fill")
        }
        .tint(Theme.strength)
    }

    /// The one next step, in reach of the thumb and above the keyboard.
    private var addBar: some View {
        Button {
            onPick(selected)
            dismiss()
        } label: {
            Text(selected.count == 1 ? "Add 1 exercise" : "Add \(selected.count) exercises")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(Theme.strength)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .accessibilityIdentifier("train.picker.add")
    }

    private var muscleChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                TrainChip(text: String(localized: "All"), selected: muscle == nil) { muscle = nil }
                ForEach(TrainText.muscleGroups, id: \.self) { m in
                    TrainChip(text: TrainText.muscle(m), selected: muscle == m) { muscle = muscle == m ? nil : m }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private func row(_ ex: TrainExercise) -> some View {
        let isSelected = selected.contains { $0.id == ex.id }
        Button {
            TrainHaptics.tick()
            if multiple {
                if isSelected { selected.removeAll { $0.id == ex.id } } else { selected.append(ex) }
            } else {
                onPick([ex])
                dismiss()
            }
        } label: {
            HStack(spacing: 12) {
                TrainExerciseAvatar(name: ex.name)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ex.name).foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        Text("\(TrainText.muscle(ex.muscleGroup)) · \(ex.equipment)").foregroundStyle(.secondary)
                        if used.contains(ex.id) {
                            Text(verbatim: "· " + CoachL10n.pick("Already in the list", "כבר ברשימה")).fontWeight(.semibold).foregroundStyle(Theme.strength)
                        }
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
                Spacer()
                if multiple {
                    if let n = selected.firstIndex(where: { $0.id == ex.id }) {
                        Text("\(n + 1)").font(.caption.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26).background(Theme.strength, in: .circle)
                    } else {
                        Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 2).frame(width: 26, height: 26).accessibilityHidden(true)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// Filter chips as the list's first row. As a bar under the search field they were drawn beneath it and couldn't be seen.
    func trainChipRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

/// A selectable capsule.
struct TrainChip: View {
    let text: String
    let selected: Bool
    var tint: Color = Theme.strength
    let action: () -> Void

    var body: some View {
        Button {
            TrainHaptics.tick()
            action()
        } label: {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? tint : Color(.tertiarySystemFill), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - New exercise

private struct TrainSaveExerciseBody: Encodable {
    let name: String
    let muscleGroup: String
    let equipment: String
    let isUnilateral: Bool
    let notes: String?
    let tracking: String
}

struct TrainExerciseForm: View {
    var initialName = ""
    var initialMuscle = "Chest"
    let onCreated: (TrainExercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var muscle = "Chest"
    @State private var equipment = "Barbell"
    @State private var tracking = "WeightReps"
    @State private var unilateral = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let error { Section { ErrorBanner(text: error) } }
                Section { TextField("Name", text: $name) }
                Section {
                    Picker("Muscle group", selection: $muscle) {
                        ForEach(TrainText.muscleGroups, id: \.self) { Text(TrainText.muscle($0)).tag($0) }
                    }
                    Picker("Equipment", selection: $equipment) {
                        ForEach(TrainText.equipmentTypes, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Tracks", selection: $tracking) {
                        ForEach(TrainText.trackingTypes, id: \.self) { Text(TrainText.tracking($0)).tag($0) }
                    }
                    Toggle("One side at a time", isOn: $unilateral)
                }
            }
            .navigationTitle("New exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(name.trimmed.isEmpty || busy)
                }
            }
            .onChange(of: equipment) { _, new in if new == "Bodyweight" && tracking == "WeightReps" { tracking = "Bodyweight" } }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            name = initialName
            muscle = TrainText.muscleGroups.contains(initialMuscle) ? initialMuscle : "Chest"
        }
    }

    private func save() async {
        guard !busy else { return }
        // Asked for one that's already theirs: that's the exercise they want.
        if let existing = TrainLibrary.shared.own(named: name) {
            onCreated(existing)
            dismiss()
            return
        }
        busy = true
        defer { busy = false }
        do {
            let body = TrainSaveExerciseBody(name: String(name.trimmed.prefix(120)), muscleGroup: muscle, equipment: equipment,
                                             isUnilateral: unilateral, notes: nil, tracking: tracking)
            let created = try await API.shared.post("/api/exercises/", body, as: TrainExercise.self)
            TrainHaptics.success()
            TrainLibrary.shared.insert(created)
            onCreated(created)
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Library

/// The exercise library, grouped by muscle like a contacts list (web: /train/exercises).
struct TrainExercisesView: View {
    @State private var all = Resource<[TrainExercise]>("/api/exercises/?query=")
    @State private var query = ""
    @State private var muscle: String?
    @State private var customOnly = false
    @State private var createOpen = false
    @State private var created: TrainExercise?

    var body: some View {
        let list = TrainExerciseSearch.search(all.value ?? [], query).filter { ex in
            (muscle == nil || ex.muscleGroup == muscle) && (!customOnly || ex.isCustom == true)
        }
        List {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    TrainChip(text: String(localized: "All"), selected: muscle == nil && !customOnly) { muscle = nil; customOnly = false }
                    TrainChip(text: String(localized: "Custom"), selected: customOnly) { customOnly.toggle() }
                    ForEach(TrainText.muscleGroups, id: \.self) { m in
                        TrainChip(text: TrainText.muscle(m), selected: muscle == m) { muscle = muscle == m ? nil : m }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            }
            .trainChipRow()
            if let e = all.error, all.value == nil { ErrorBanner(text: e).listRowBackground(Color.clear) }
            if all.value == nil && all.error == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else if list.isEmpty {
                ContentUnavailableView {
                    Label("No exercises match.", systemImage: "magnifyingglass")
                } actions: {
                    Button("New exercise") { createOpen = true }.buttonStyle(.glassProminent).tint(Theme.strength)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(TrainText.muscleGroups, id: \.self) { m in
                let items = list.filter { $0.muscleGroup == m }
                if !items.isEmpty {
                    Section(TrainText.muscle(m)) {
                        ForEach(items) { ex in
                            NavigationLink { TrainExerciseDetailView(id: ex.id) } label: {
                                HStack(spacing: 12) {
                                    TrainExerciseAvatar(name: ex.name)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(ex.name)
                                        Text(ex.trackingKind == "WeightReps" ? ex.equipment : "\(ex.equipment) · \(TrainText.tracking(ex.trackingKind))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if ex.isCustom == true { StatusPill(text: String(localized: "Custom"), color: Theme.strength) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Search exercises")
        .navigationTitle("Exercise library")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { createOpen = true } label: { Image(systemName: "plus") }.accessibilityLabel("New exercise")
            }
        }
        .live(all, every: 300)
        .sheet(isPresented: $createOpen) {
            TrainExerciseForm(initialName: query.trimmed, initialMuscle: muscle ?? "Chest") { created = $0 }
        }
        .navigationDestination(item: $created) { TrainExerciseDetailView(id: $0.id) }
    }
}

// MARK: - Detail

/// One exercise: trend, records, rep maxes and every session (web: /train/exercises/[id]).
struct TrainExerciseDetailView: View {
    let id: String
    var slot: String? = nil
    var workoutName: String? = nil

    private enum Tab: String { case summary, history }
    private enum Metric: String, CaseIterable { case est1Rm, weight, volume, reps, duration }

    @State private var exercise: Resource<TrainExercise>
    @State private var prs = Resource<[TrainPr]>("/api/prs/")
    @State private var progress: Resource<[TrainProgressPoint]>
    @State private var history: Resource<[TrainExerciseSession]>
    @State private var recommendation: Resource<TrainRecommendation>
    @State private var repRecords: Resource<[TrainRepRecord]>
    @State private var tab: Tab
    @State private var months = 6
    @State private var metricChoice: Metric = .est1Rm
    @State private var slotScope: Bool
    @State private var calculator = false

    init(id: String, slot: String? = nil, workoutName: String? = nil) {
        self.id = id
        self.slot = slot
        self.workoutName = workoutName
        _exercise = State(initialValue: Resource("/api/exercises/\(id)"))
        _progress = State(initialValue: Resource("/api/exercises/\(id)/progress?months=6"))
        _history = State(initialValue: Resource("/api/exercises/\(id)/history" + (slot.map { "?slot=\($0)" } ?? "")))
        _recommendation = State(initialValue: Resource("/api/exercises/\(id)/recommendation" + (slot.map { "?slot=\($0)" } ?? "")))
        _repRecords = State(initialValue: Resource("/api/exercises/\(id)/rep-records"))
        _tab = State(initialValue: slot == nil ? .summary : .history)
        _slotScope = State(initialValue: slot != nil)
    }

    var body: some View {
        List {
            if let ex = exercise.value {
                header(ex)
                Section {
                    Picker("View", selection: $tab) {
                        Text("Summary").tag(Tab.summary)
                        Text("History").tag(Tab.history)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if tab == .summary { summary(ex) } else { historyList(ex) }
            } else if let e = exercise.error {
                ErrorBanner(text: e).listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(exercise.value?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .live(every: 120) {
            await exercise.load()
            await progress.load()
            await prs.load()
            await history.load()
            await repRecords.load()
            await recommendation.load()
        }
        .onChange(of: months) { _, m in
            progress.path = "/api/exercises/\(id)/progress?months=\(m)"
            Task { await progress.load() }
        }
        .onChange(of: slotScope) { _, scoped in
            history.path = "/api/exercises/\(id)/history" + (scoped ? (slot.map { "?slot=\($0)" } ?? "") : "")
            Task { await history.load() }
        }
        .sheet(isPresented: $calculator) {
            TrainOneRepMaxSheet(initialWeight: Units.fromKg(record("OneRepMaxEstimate") ?? 0), initialReps: 1)
        }
    }

    private func record(_ kind: String) -> Double? {
        prs.value?.first { $0.exerciseId == id && $0.kind == kind }?.value
    }

    private func header(_ ex: TrainExercise) -> some View {
        Section {
            HStack(spacing: 14) {
                TrainExerciseAvatar(name: ex.name, size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ex.name).font(.title2.weight(.bold))
                    Text([TrainText.muscle(ex.muscleGroup), ex.equipment, ex.trackingKind == "WeightReps" ? nil : TrainText.tracking(ex.trackingKind)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Color.clear)
        }
    }

    private func metrics(_ ex: TrainExercise) -> [Metric] {
        switch ex.trackingKind {
        case "Duration": return [.duration]
        case "WeightReps": return [.est1Rm, .weight, .volume, .reps]
        default: return [.reps, .weight, .volume]
        }
    }

    private func metricName(_ m: Metric) -> String {
        switch m {
        case .est1Rm: String(localized: "1RM")
        case .weight: String(localized: "Weight")
        case .volume: String(localized: "Volume")
        case .reps: String(localized: "Reps")
        case .duration: String(localized: "Time")
        }
    }

    private func value(_ p: TrainProgressPoint, _ m: Metric) -> Double {
        switch m {
        case .est1Rm: Units.fromKg(p.est1Rm)
        case .weight: Units.fromKg(p.topWeightKg)
        case .volume: Units.fromKg(p.volumeKg)
        case .reps: Double(p.maxReps)
        case .duration: Double(p.maxDurationSeconds)
        }
    }

    private func formatted(_ v: Double, _ m: Metric) -> String {
        switch m {
        case .duration: Durations.clock(v)
        case .volume: TrainFormat.compact(v)
        case .reps: Units.trim(v, 0)
        default: Units.trim(v, 1)
        }
    }

    @ViewBuilder
    private func summary(_ ex: TrainExercise) -> some View {
        let available = metrics(ex)
        let metric = available.contains(metricChoice) ? metricChoice : (available.first ?? .reps)
        let points = progress.value ?? []
        let loaded = ex.trackingKind == "WeightReps"

        if loaded, let rec = recommendation.value, rec.available, let r = rec.recommendation {
            Section {
                HStack(spacing: 12) {
                    TrainIconChip(symbol: "sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next session").font(.caption).foregroundStyle(.secondary)
                        (Text("\(TrainFormat.weightUnit(r.suggestedWeightKg)) × \(r.suggestedReps)").bold()
                         + Text(" · \(TrainText.suggestionAction(r.action))").foregroundColor(.secondary))
                    }
                }
            }
        }

        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(metricName(metric)).font(.caption).foregroundStyle(.secondary)
                        if let last = points.last {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(formatted(value(last, metric), metric)).font(.largeTitle.weight(.bold).monospacedDigit())
                                if metric != .reps && metric != .duration { Text(Units.weightUnit).font(.headline).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    Spacer()
                    Picker("Range", selection: $months) {
                        Text("3M").tag(3)
                        Text("6M").tag(6)
                        Text("1Y").tag(12)
                        Text("All").tag(36)
                    }
                    .pickerStyle(.menu)
                }
                if points.count < 2 {
                    Text("Log this exercise a couple of times to see a trend.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Chart(points) { p in
                        let date = DateOnly.parse(p.date) ?? Date()
                        AreaMark(x: .value("Date", date), y: .value(metricName(metric), value(p, metric)))
                            .foregroundStyle(LinearGradient(colors: [Theme.strength.opacity(0.25), Theme.strength.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Date", date), y: .value(metricName(metric), value(p, metric)))
                            .foregroundStyle(Theme.strength)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", date), y: .value(metricName(metric), value(p, metric)))
                            .foregroundStyle(Theme.strength)
                            .symbolSize(24)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 190)
                }
                if available.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(available, id: \.self) { m in
                                TrainChip(text: metricName(m), selected: metric == m) { metricChoice = m }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }

        let rows = recordRows(ex)
        if !rows.isEmpty {
            Section("Personal records") {
                ForEach(rows, id: \.label) { r in
                    HStack {
                        Image(systemName: "trophy.fill").foregroundStyle(Theme.waiting)
                        Text(r.label)
                        Spacer()
                        Text(r.value).font(.headline.monospacedDigit())
                    }
                }
            }
        }

        if loaded, let reps = repRecords.value, !reps.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(reps.sorted { $0.reps < $1.reps }) { r in
                            VStack(spacing: 2) {
                                Text("\(r.reps) ×").font(.caption.weight(.semibold)).foregroundStyle(Theme.strength)
                                Text(TrainFormat.weightNumber(r.weightKg)).font(.headline.monospacedDigit())
                                Text(TrainDates.parse(r.achievedAt)?.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(minWidth: 70)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            } header: { Text("Rep records") } footer: { Text("Heaviest set for each rep count (\(Units.weightUnit)).") }
        }

        if loaded, let best = record("OneRepMaxEstimate"), best > 0 {
            Section {
                DisclosureGroup("Estimated rep maxes") {
                    let step: Double = Units.imperial ? 5 : 2.5
                    ForEach([1, 3, 5, 8, 10, 12], id: \.self) { r in
                        HStack {
                            Text("\(r) RM").monospacedDigit()
                            Spacer()
                            Text("\(Units.trim(TrainMath.roundTo(Units.fromKg(TrainMath.weightForReps(best, r)), step), 2)) \(Units.weightUnit)")
                                .monospacedDigit()
                        }
                    }
                }
                Button { calculator = true } label: { Label("1RM calculator", systemImage: "gauge.with.dots.needle.67percent") }
                    .tint(Theme.strength)
            }
        }
    }

    private struct RecordRow { let label: String; let value: String }

    private func recordRows(_ ex: TrainExercise) -> [RecordRow] {
        var out: [RecordRow] = []
        if ex.trackingKind == "Duration" {
            if let v = record("MaxDuration") { out.append(RecordRow(label: String(localized: "Longest hold"), value: Durations.clock(v))) }
            return out
        }
        if ex.trackingKind == "WeightReps", let v = record("OneRepMaxEstimate"), v > 0 {
            out.append(RecordRow(label: String(localized: "Est. 1RM"), value: TrainFormat.weightUnit(v)))
        }
        if let v = record("MaxWeight"), v > 0 { out.append(RecordRow(label: String(localized: "Best weight"), value: TrainFormat.weightUnit(v))) }
        if let v = record("MaxReps"), v > 0 { out.append(RecordRow(label: String(localized: "Most reps"), value: Units.trim(v, 0))) }
        if let v = record("MaxSessionVolume"), v > 0 {
            out.append(RecordRow(label: String(localized: "Best volume"), value: "\(TrainFormat.compactWeight(v)) \(Units.weightUnit)"))
        }
        return out
    }

    @ViewBuilder
    private func historyList(_ ex: TrainExercise) -> some View {
        if slot != nil {
            Section {
                Picker("Scope", selection: $slotScope) {
                    Text(workoutName ?? String(localized: "This workout")).tag(true)
                    Text("All workouts").tag(false)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        let sessions = history.value ?? []
        if history.value != nil && sessions.isEmpty {
            EmptyState(symbol: "dumbbell", title: String(localized: "No history yet"),
                       detail: slotScope && slot != nil ? String(localized: "Nothing logged in this workout yet.") : String(localized: "Finished workouts will show up here."))
                .listRowBackground(Color.clear)
        }
        ForEach(sessions) { s in
            Section {
                NavigationLink { TrainWorkoutDetailView(id: s.workoutId) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.workoutName).font(.headline)
                                Text(TrainDates.parse(s.date)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) ?? "")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if ex.trackingKind == "WeightReps", s.est1Rm > 0 {
                                VStack(alignment: .trailing, spacing: 0) {
                                    Text("1RM").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                    Text(TrainFormat.weightUnit(s.est1Rm)).font(.subheadline.weight(.bold).monospacedDigit())
                                }
                            }
                        }
                        TrainSetChips(sets: s.sets, tracking: ex.trackingKind)
                    }
                }
            }
        }
    }
}

/// Wrapping set chips ("80 × 8", "W 40 × 10").
struct TrainSetChips: View {
    let sets: [TrainWorkoutSet]
    let tracking: String

    var body: some View {
        TrainFlowLayout(spacing: 6) {
            ForEach(sets) { s in
                Text((s.type == "Working" ? "" : TrainText.setTypeShort(s.type) + " ") + TrainFormat.set(s, tracking: tracking))
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(s.type == "Warmup" ? Theme.waiting.opacity(0.14) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
            }
        }
    }
}

/// Simple wrapping layout for chips.
struct TrainFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
