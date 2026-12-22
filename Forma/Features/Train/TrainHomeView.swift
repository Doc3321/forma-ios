import Charts
import SwiftUI

private struct TrainDuplicateBody: Encodable { let name: String }
private struct TrainOrderBody: Encodable { let ids: [String] }

/// Gym: routines, the training log and progress (web: /train).
struct TrainHomeView: View {
    private enum Tab: String, CaseIterable { case routines, history, progress }

    @AppStorage("train.homeTab") private var tabRaw = Tab.routines.rawValue
    @State private var session = TrainActiveSession.shared
    @State private var templates = Resource<[TrainTemplate]>("/api/templates/")
    @State private var programs = Resource<[TrainProgram]>("/api/programs/")
    @State private var overview = Resource<TrainOverview>("/api/strength/analytics/overview?tz=\(TimeZone.current.secondsFromGMT() / 60)")
    @State private var weekly = Resource<[TrainWeeklyVolume]>("/api/strength/analytics/weekly-volume?weeks=12")
    @State private var prs = Resource<[TrainPr]>("/api/prs/")
    @State private var reschedule = Resource<TrainProposal>(TrainRescheduleAPI.proposalPath)
    /// Stars toggled here, shown at once while the list reloads.
    @State private var favoriteOverrides: [String: Bool] = [:]

    @State private var route: Route?
    @State private var goActive = false
    @State private var goRun = false
    @State private var starting = false
    @State private var deleting: TrainTemplate?
    @State private var exporting: TrainExportTarget?
    @State private var tool: String?
    @State private var muscleWeek = true

    private var tab: Tab { Tab(rawValue: tabRaw) ?? .routines }

    var body: some View {
        List {
            if let w = session.workout {
                Section {
                    NavigationLink { TrainActiveWorkoutView() } label: { TrainActiveBanner(workout: w) }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            if let p = reschedule.value, !p.moves.isEmpty {
                Section { TrainRescheduleBanner(proposal: p) }
            }
            Section {
                Picker("Section", selection: $tabRaw) {
                    Text("Routines").tag(Tab.routines.rawValue)
                    Text("History").tag(Tab.history.rawValue)
                    Text("Progress").tag(Tab.progress.rawValue)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            switch tab {
            case .routines: routines
            case .history: TrainLogSections()
            case .progress: progress
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Gym")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { TrainExercisesView() } label: { Image(systemName: "books.vertical") }
                    .accessibilityLabel("Exercise library")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    // Buttons, not NavigationLinks: a menu closes as it is tapped and can drop the push.
                    Button { route = .newRoutine } label: { Label("New routine", systemImage: "plus") }
                    Button { route = .builder } label: { Label("Workout builder", systemImage: "square.stack.3d.up") }
                    Button { route = .importing } label: { Label("Import training", systemImage: "doc.on.clipboard") }
                    Button { route = .schedules } label: { Label("Schedules", systemImage: "calendar") }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add")
            }
        }
        .live(every: 60) {
            await session.refreshActive()
            await templates.load()
            // Stars the server now agrees with no longer need the local copy.
            let loaded = templates.value ?? []
            favoriteOverrides = favoriteOverrides.filter { id, on in loaded.first { $0.id == id }?.isFavorite != on }
            reschedule.path = TrainRescheduleAPI.proposalPath
            await reschedule.load()
            await programs.load()
            if tab == .progress {
                await overview.load()
                await weekly.load()
                await prs.load()
            }
        }
        .onChange(of: tabRaw) { _, _ in
            if tab == .progress { Task { await overview.load(); await weekly.load(); await prs.load() } }
        }
        .trainActiveDestination($goActive)
        .navigationDestination(item: $route) { route in
            switch route {
            case .newRoutine: TrainTemplateEditorView(template: nil)
            case .edit(let template): TrainTemplateEditorView(template: template)
            case .builder: CustomWorkoutsView()
            case .importing: TrainImportView()
            case .schedules: TrainSchedulesView()
            }
        }
        .navigationDestination(isPresented: $goRun) { RunHomeView() }
        .trainRoutineDelete($deleting)
        .trainRescheduleHost()
        .sheet(item: $exporting) { TrainExportSheet(target: $0) }
        .sheet(isPresented: Binding(get: { tool == "1rm" }, set: { if !$0 { tool = nil } })) { TrainOneRepMaxSheet() }
        .sheet(isPresented: Binding(get: { tool == "plates" }, set: { if !$0 { tool = nil } })) { TrainPlateCalculatorSheet() }
    }

    // MARK: Routines

    private enum Route: Hashable {
        case newRoutine, builder, importing, schedules
        case edit(TrainTemplate)
    }

    private func start(_ template: TrainTemplate?) {
        guard !starting else { return }
        if let template, template.isRun { goRun = true; return }
        starting = true
        Task {
            goActive = await TrainStarter.start(TrainStartBody(templateId: template?.id))
            starting = false
        }
    }

    @ViewBuilder
    private var routines: some View {
        if session.workout == nil {
            Section {
                Button { start(nil) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Theme.strength.gradient, in: .circle)
                        Text("Start empty workout").font(.headline).foregroundStyle(.primary)
                        Spacer()
                        if starting { ProgressView() } else { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                    }
                }
                .disabled(starting)
                .accessibilityIdentifier("train.startEmpty")
                newRoutineRow
            }
        } else {
            Section { newRoutineRow }
        }

        TrainWeekPlanSection()

        if let list = programs.value, !list.isEmpty {
            Section("Programs") {
                ForEach(list) { p in
                    NavigationLink { TrainProgramView(slug: p.slug) } label: {
                        HStack(spacing: 12) {
                            TrainIconChip(symbol: "person.2.fill", size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.headline)
                                Text("\(p.routines.count) routines" + (p.description.map { " · \($0)" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }

        if let e = templates.error, templates.value == nil {
            Section { ErrorBanner(text: e) }
        }
        let list = templates.value ?? []
        if templates.value != nil && list.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("No routines yet", systemImage: "dumbbell")
                } description: {
                    Text("Build a routine for the sessions you repeat, or start an empty workout.")
                } actions: {
                    NavigationLink { TrainTemplateEditorView(template: nil) } label: { Text("New routine") }
                        .buttonStyle(.glassProminent).tint(Theme.strength)
                    NavigationLink { TrainImportView() } label: { Text("Import training") }
                        .buttonStyle(.glass)
                }
            }
        }
        let favorites = list.filter { isFavorite($0) }
        if !favorites.isEmpty {
            Section {
                ForEach(favorites) { t in routineRow(t, siblings: favorites, all: list) }
            } header: {
                Label("Favorites", systemImage: "star.fill")
            }
        }
        ForEach(folders(list.filter { !isFavorite($0) }), id: \.name) { folder in
            Section {
                ForEach(folder.items) { t in routineRow(t, siblings: folder.items, all: list) }
            } header: {
                if let name = folder.name { Label(name, systemImage: "folder") } else { Text("My routines") }
            }
        }
    }

    /// On the screen itself, not only behind the + menu.
    private var newRoutineRow: some View {
        Button { route = .newRoutine } label: {
            HStack(spacing: 14) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.strength)
                    .frame(width: 46, height: 46)
                    .background(Theme.strength.opacity(0.14), in: .circle)
                Text("New routine").font(.headline).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
        }
        .accessibilityIdentifier("train.newRoutine")
    }

    private func isFavorite(_ t: TrainTemplate) -> Bool { favoriteOverrides[t.id] ?? t.favorite }

    private func toggleFavorite(_ t: TrainTemplate) {
        TrainFavorites.toggle(t, current: isFavorite(t)) { favoriteOverrides[t.id] = $0 }
    }

    private struct Folder { let name: String?; let items: [TrainTemplate] }

    /// Unfiled routines first, then folders in the order they first appear.
    private func folders(_ list: [TrainTemplate]) -> [Folder] {
        var order: [String?] = []
        var groups: [String: [TrainTemplate]] = [:]
        for t in list {
            let key = t.folder ?? ""
            if groups[key] == nil { order.append(t.folder) }
            groups[key, default: []].append(t)
        }
        let sorted = order.filter { $0 == nil } + order.filter { $0 != nil }
        return sorted.map { Folder(name: $0, items: groups[$0 ?? ""] ?? []) }
    }

    @ViewBuilder
    private func routineRow(_ t: TrainTemplate, siblings: [TrainTemplate], all: [TrainTemplate]) -> some View {
        let index = siblings.firstIndex { $0.id == t.id } ?? 0
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink { TrainTemplateEditorView(template: t) } label: {
                HStack(alignment: .top, spacing: 10) {
                    if let type = t.type, type != "Strength" {
                        TrainIconChip(symbol: TrainText.sportSymbol(type), tint: TrainText.sportColor(type), size: 30)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            if isFavorite(t) {
                                Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                                    .accessibilityLabel("Favorite")
                            }
                            Text(t.name).font(.headline).lineLimit(2)
                        }
                        Text(t.isRun ? String(localized: "Running routine") : (t.exercises.map(\.exerciseName).joined(separator: " · ").trainNilIfEmpty ?? "—"))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            HStack {
                Text(t.isRun ? String(localized: "Running") : "\(TrainText.exerciseCount(t.exercises.count)) · \(TrainText.setCount(t.totalSets))")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if session.workout == nil {
                    Button { start(t) } label: { Label("Start", systemImage: "play.fill").font(.subheadline.weight(.semibold)) }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .disabled(starting)
                }
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            if session.workout == nil { Button { start(t) } label: { Label("Start", systemImage: "play.fill") } }
            Button { route = .edit(t) } label: { Label("Edit routine", systemImage: "pencil") }
            Button { toggleFavorite(t) } label: {
                if isFavorite(t) {
                    Label("Remove from favorites", systemImage: "star.slash")
                } else {
                    Label("Add to favorites", systemImage: "star")
                }
            }
            Button { exporting = TrainExportTarget(title: t.name, path: "/api/training/export?templates=\(t.id)") } label: {
                Label("Copy as training code", systemImage: "doc.on.doc")
            }
            if let folder = t.folder, siblings.count > 1 {
                Button {
                    exporting = TrainExportTarget(title: folder, path: "/api/training/export?templates=\(siblings.map(\.id).joined(separator: ","))")
                } label: { Label("Copy “\(folder)” as code", systemImage: "folder") }
            }
            Button {
                Task {
                    await Toaster.shared.run(String(localized: "Duplicated")) {
                        try await API.shared.post("/api/templates/\(t.id)/duplicate", TrainDuplicateBody(name: String("\(t.name) (copy)".prefix(120))))
                    }
                }
            } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            if index > 0 { Button { move(t, by: -1, siblings: siblings, all: all) } label: { Label("Move up", systemImage: "arrow.up") } }
            if index < siblings.count - 1 { Button { move(t, by: 1, siblings: siblings, all: all) } label: { Label("Move down", systemImage: "arrow.down") } }
            Divider()
            Button(role: .destructive) { deleting = t } label: { Label("Delete routine", systemImage: "trash") }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { deleting = t } label: { Label("Delete", systemImage: "trash") }
        }
        .swipeActions(edge: .leading) {
            Button { toggleFavorite(t) } label: {
                if isFavorite(t) {
                    Label("Unfavorite", systemImage: "star.slash")
                } else {
                    Label("Favorite", systemImage: "star.fill")
                }
            }
            .tint(.yellow)
        }
    }

    private func move(_ t: TrainTemplate, by delta: Int, siblings: [TrainTemplate], all: [TrainTemplate]) {
        guard let i = siblings.firstIndex(where: { $0.id == t.id }), i + delta >= 0, i + delta < siblings.count else { return }
        var ids = all.map(\.id)
        guard let a = ids.firstIndex(of: t.id), let b = ids.firstIndex(of: siblings[i + delta].id) else { return }
        ids.swapAt(a, b)
        Task { await Toaster.shared.run(nil) { try await API.shared.put("/api/templates/order", TrainOrderBody(ids: ids)) } }
    }

    // MARK: Progress

    @ViewBuilder
    private var progress: some View {
        if let o = overview.value {
            if o.totalWorkouts == 0 {
                Section { EmptyState(symbol: "trophy", title: String(localized: "No stats yet"), detail: String(localized: "Finish a workout to see your stats here.")) }
            }
            Section {
                HStack(spacing: 14) {
                    TrainIconChip(symbol: "flame.fill", size: 54)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Week streak").font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(o.currentWeekStreak)").font(.largeTitle.weight(.bold).monospacedDigit())
                            Text("weeks").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("Longest \(o.longestWeekStreak)").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                HStack {
                    StatTile(value: "\(o.workoutsThisWeek)", label: String(localized: "Workouts this week"))
                    StatTile(value: "\(o.setsThisWeek)", label: String(localized: "Sets"))
                    StatTile(value: "\(TrainFormat.compactWeight(o.volumeThisWeekKg)) \(Units.weightUnit)", label: String(localized: "Volume"))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }

            Section {
                TrainHeatmap(days: Set(o.trainingDays))
            } header: {
                HStack { Text("Training days"); Spacer(); Text("All time: \(o.totalWorkouts)").textCase(nil) }
            }

            Section("Workouts per week") {
                Chart(o.workoutsPerWeek) { w in
                    BarMark(x: .value("Week", DateOnly.parse(w.weekStart) ?? Date(), unit: .weekOfYear), y: .value("Workouts", w.workouts))
                        .foregroundStyle(Theme.strength.gradient)
                        .cornerRadius(4)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 150)
            }

            Section {
                let rows = muscleRows(o)
                Picker("Range", selection: $muscleWeek) {
                    Text("This week").tag(true)
                    Text("4-week avg").tag(false)
                }
                .pickerStyle(.segmented)
                if rows.isEmpty {
                    Text("—").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                } else {
                    Chart(rows, id: \.muscle) { r in
                        BarMark(x: .value("Sets", r.sets), y: .value("Muscle", TrainText.muscle(r.muscle)))
                            .foregroundStyle(Theme.strength.gradient)
                            .annotation(position: .trailing) { Text(Units.trim(r.sets, 1)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(rows.count) * 28 + 10)
                }
            } header: { Text("Sets per muscle group") }

            Section {
                let points = o.workoutsPerWeek.map { w in
                    (date: DateOnly.parse(w.weekStart) ?? Date(), value: Units.fromKg(weekly.value?.first { $0.weekStart == w.weekStart }?.totalVolumeKg ?? 0))
                }
                Chart(points, id: \.date) { p in
                    BarMark(x: .value("Week", p.date, unit: .weekOfYear), y: .value("Volume", p.value))
                        .foregroundStyle(Theme.run.gradient)
                        .cornerRadius(4)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 170)
            } header: { Text("Weekly volume (\(Units.weightUnit))") }

            let records = headlineRecords()
            if !records.isEmpty {
                Section("Records") {
                    ForEach(records) { pr in
                        NavigationLink { TrainExerciseDetailView(id: pr.exerciseId) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "trophy.fill").foregroundStyle(Theme.waiting)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pr.exerciseName)
                                    Text(TrainText.prKind(pr.kind)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(TrainFormat.prValue(kind: pr.kind, value: pr.value)).font(.headline.monospacedDigit())
                            }
                        }
                    }
                }
            }
        } else if let e = overview.error {
            Section { ErrorBanner(text: e) }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }

        Section("Tools") {
            NavigationLink { TrainTimerView() } label: { Label("Gym clock", systemImage: "alarm") }
            Button { tool = "1rm" } label: { Label("1RM calculator", systemImage: "gauge.with.dots.needle.67percent") }
            Button { tool = "plates" } label: { Label("Plate calculator", systemImage: "circle.grid.2x1") }
            NavigationLink { TrainExercisesView() } label: { Label("Exercise library", systemImage: "books.vertical") }
            NavigationLink { TrainImportView() } label: { Label("Import training", systemImage: "doc.on.clipboard") }
            NavigationLink { TrainSchedulesView() } label: { Label("Schedules", systemImage: "calendar") }
        }
        .tint(.primary)
    }

    private struct MuscleRow { let muscle: String; let sets: Double }

    /// Sets per muscle: this week, or the average of the last four weeks.
    private func muscleRows(_ o: TrainOverview) -> [MuscleRow] {
        let lastFour = o.workoutsPerWeek.suffix(4).map(\.weekStart)
        guard let thisWeek = lastFour.last else { return [] }
        let source = (weekly.value ?? []).filter { muscleWeek ? $0.weekStart == thisWeek : lastFour.contains($0.weekStart) }
        var totals: [String: Double] = [:]
        for week in source {
            for (m, sets) in week.setsByMuscleGroup ?? [:] { totals[m, default: 0] += Double(sets) }
        }
        return totals.map { MuscleRow(muscle: $0.key, sets: muscleWeek ? $0.value : $0.value / 4) }
            .filter { $0.sets > 0 }
            .sorted { $0.sets > $1.sets }
    }

    /// One headline record per exercise: est. 1RM, else longest hold, else most reps.
    private func headlineRecords() -> [TrainPr] {
        let rank = ["OneRepMaxEstimate", "MaxDuration", "MaxReps"]
        var best: [String: TrainPr] = [:]
        for pr in prs.value ?? [] {
            guard let r = rank.firstIndex(of: pr.kind) else { continue }
            if let existing = best[pr.exerciseId], let er = rank.firstIndex(of: existing.kind), er <= r { continue }
            best[pr.exerciseId] = pr
        }
        return best.values.sorted { $0.achievedAt > $1.achievedAt }.prefix(8).map { $0 }
    }
}

/// Training days over the last 16 weeks, GitHub-style.
struct TrainHeatmap: View {
    let days: Set<String>
    private let weeks = 16

    var body: some View {
        let today = DateOnly.today
        let start = TrainDates.addDays(TrainDates.weekStart(today), -7 * (weeks - 1))
        HStack(spacing: 4) {
            ForEach(0..<weeks, id: \.self) { w in
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { d in
                        let day = TrainDates.addDays(start, w * 7 + d)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(day > today ? Color.clear : (days.contains(day) ? Theme.strength : Color(.tertiarySystemFill)))
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement()
        .accessibilityLabel("\(days.count) training days")
    }
}

extension String {
    /// nil for an empty string (Train helper).
    fileprivate var trainNilIfEmpty: String? { isEmpty ? nil : self }
}
