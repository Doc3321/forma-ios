import SwiftUI
import Charts

// Athletic tests (web: /hoops/athletic), goals (/hoops/goals) and the Film Room (/hoops/film).

// MARK: - Athletic tests

struct HoopsAthleticView: View {
    @State private var summary = Resource<HoopsAthleticSummary>("")
    @State private var metrics = Resource<[HoopsMetric]>("/api/hoops/metrics")
    @State private var prs = Resource<[HoopsPr]>("/api/prs/")
    @State private var open: HoopsMetric?
    @State private var creating = false

    var body: some View {
        List {
            if let s = summary.value, s.sessions > 0 {
                Section {
                    let extra = s.weeks.reduce(0) { $0 + $1.extraSets }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Athletic work · Last 8 weeks").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(s.sessions)").font(.largeTitle.weight(.bold).monospacedDigit())
                            Text("sessions").foregroundStyle(.secondary)
                        }
                        let caption: [String?] = [s.averageRpe.map { HoopsText.fmt(String(localized: "Avg RPE {n}"), ["n": Units.trim($0, 1)]) },
                                                  extra > 0 ? HoopsText.fmt(String(localized: "+{n} extra"), ["n": "\(extra)"]) : nil]
                        let text = caption.compactMap { $0 }.joined(separator: " · ")
                        if !text.isEmpty { Text(text).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Text("Sets per week").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    Chart(s.weeks, id: \.weekStart) { w in
                        BarMark(x: .value("Week", HoopsDay.date(w.weekStart) ?? Date(), unit: .weekOfYear), y: .value("Sets", w.sets + w.extraSets))
                            .foregroundStyle(Theme.hoops.gradient)
                    }
                    .frame(height: 140)
                }
            }

            Section {
                if let e = metrics.error { ErrorBanner(text: e) }
                if metrics.value == nil && metrics.error == nil { ProgressView().frame(maxWidth: .infinity) }
                let list = metrics.value ?? []
                ForEach(list.filter { $0.count > 0 } + list.filter { $0.count == 0 }) { m in
                    Button { open = m } label: { metricRow(m) }.buttonStyle(.plain)
                }
            } header: { Text("Tests") } footer: { Text("Manual tests with a fixed protocol. Same conditions every time.") }

            Section {
                let lifts = (prs.value ?? []).filter { $0.kind == "OneRepMaxEstimate" && HoopsConst.lowerLifts.contains($0.exerciseName) }
                    .sorted { $0.value > $1.value }.prefix(5)
                if lifts.isEmpty {
                    Text("Log lower-body lifts in Train to see them here.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(lifts), id: \.exerciseId) { p in
                        LabeledContent {
                            Text(Units.weight(p.value, decimals: 0)).font(.title3.weight(.bold).monospacedDigit())
                        } label: {
                            VStack(alignment: .leading) {
                                Text(p.exerciseName)
                                Text(HoopsDay.full(p.achievedAt)).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: { Text("Strength (from your gym log)") } footer: { Text("Estimated 1-rep max from your logged sets.") }

            if let s = summary.value, s.sessions == 0 {
                Section { Text("No athletic sessions in the last 8 weeks.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Athletic tests")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New custom test")
            }
        }
        .sheet(item: $open) { m in HoopsMetricSheet(metric: m) }
        .sheet(isPresented: $creating) { HoopsNewMetricSheet() }
        .live(every: 120) {
            summary.path = "/api/hoops/athletic/summary?to=\(DateOnly.today)"
            await summary.load()
            await metrics.load()
            await prs.load()
        }
    }

    private func metricRow(_ m: HoopsMetric) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "gauge.with.dots.needle.67percent").foregroundStyle(.indigo)
                .frame(width: 32, height: 32).background(Color.indigo.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.body.weight(.semibold))
                Text(m.count > 0
                     ? "\(HoopsText.fmt(String(localized: "Best {value}"), ["value": "\(m.show(m.best)) \(m.unit)"])) · \(HoopsText.fmt(String(localized: "{n} tests"), ["n": "\(m.count)"]))"
                     : String(localized: "Not tested"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if m.count > 0 {
                Text("\(m.show(m.latest)) \(m.unit)").font(.title3.weight(.bold).monospacedDigit())
            }
        }
        .contentShape(.rect)
    }
}

struct HoopsMetricSheet: View {
    let metric: HoopsMetric
    @Environment(\.dismiss) private var dismiss
    @State private var history: Resource<[HoopsMeasurement]>
    @State private var value = ""
    @State private var date = Date()
    @State private var busy = false

    init(metric: HoopsMetric) {
        self.metric = metric
        _history = State(initialValue: Resource<[HoopsMeasurement]>("/api/hoops/measurements?metricId=\(metric.id)"))
    }

    private var number: Double? {
        guard let v = Double(value.replacingOccurrences(of: ",", with: ".")), v > 0, v < 100_000 else { return nil }
        return v
    }

    var body: some View {
        NavigationStack {
            List {
                if let p = metric.protocolText, !p.isEmpty {
                    Section("Protocol") { Text(p).font(.subheadline) }
                }
                Section("Add result") {
                    HStack {
                        TextField("Result (\(metric.unit))", text: $value).keyboardType(.decimalPad)
                        Text(metric.unit).foregroundStyle(.secondary)
                    }
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    Button("Add") { add() }.disabled(busy || number == nil)
                }
                let list = history.value ?? []
                if list.count >= 2 {
                    Section {
                        Chart(list) { m in
                            LineMark(x: .value("Date", HoopsDay.date(m.measuredOn) ?? Date()), y: .value(metric.unit, m.value))
                                .foregroundStyle(Theme.hoops)
                            PointMark(x: .value("Date", HoopsDay.date(m.measuredOn) ?? Date()), y: .value(metric.unit, m.value))
                                .foregroundStyle(Theme.hoops)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 180)
                    }
                }
                if !list.isEmpty {
                    Section("History") {
                        ForEach(list.reversed()) { m in
                            LabeledContent(HoopsDay.full(m.measuredOn)) {
                                Text("\(metric.show(m.value)) \(metric.unit)").font(.body.weight(.semibold).monospacedDigit())
                            }
                            .swipeActions {
                                Button(role: .destructive) { remove(m) } label: { Label("Remove", systemImage: "trash") }
                            }
                        }
                    }
                }
                if metric.isCustom {
                    Section {
                        Button("Remove", role: .destructive) { archive() }
                    }
                }
            }
            .navigationTitle(metric.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .live(history, every: 300)
        }
    }

    private func add() {
        guard let v = number else { return }
        busy = true
        Task {
            await Toaster.shared.run(String(localized: "Result saved")) {
                try await API.shared.put("/api/hoops/measurements/\(clientId())",
                                         HoopsMeasurementInput(metricId: metric.id, value: v, measuredOn: DateOnly.string(date), notes: nil))
            }
            value = ""
            busy = false
            await history.load()
        }
    }

    private func remove(_ m: HoopsMeasurement) {
        Task {
            await Toaster.shared.run(nil) { try await API.shared.delete("/api/hoops/measurements/\(m.id)") }
            await history.load()
        }
    }

    private func archive() {
        Task {
            await Toaster.shared.run(String(localized: "Test removed")) { try await API.shared.delete("/api/hoops/metrics/\(metric.id)") }
            dismiss()
        }
    }
}

struct HoopsNewMetricSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unit = ""
    @State private var category = "Custom"
    @State private var lower = false
    @State private var decimals = 0
    @State private var protocolText = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Unit (cm, s, kg, reps)", text: $unit)
                Picker("Category", selection: $category) {
                    ForEach(HoopsConst.metricCategories, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Lower is better", isOn: $lower)
                Picker("Decimals", selection: $decimals) { ForEach(0...3, id: \.self) { Text("\($0)").tag($0) } }
                TextField("Protocol", text: $protocolText, axis: .vertical)
            }
            .navigationTitle("New custom test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(busy || name.trimmed.isEmpty || unit.trimmed.isEmpty)
                }
            }
        }
    }

    private func save() {
        busy = true
        let body = HoopsMetricInput(name: String(name.trimmed.prefix(80)), unit: String(unit.trimmed.prefix(16)), category: category, lowerIsBetter: lower,
                                    decimals: decimals, protocolText: protocolText.trimmed.isEmpty ? nil : String(protocolText.trimmed.prefix(1000)))
        Task {
            defer { busy = false }
            do {
                try await API.shared.post("/api/hoops/metrics", body)
                Toaster.shared.show(String(localized: "Test saved"))
                Refresh.shared.bump()
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}

// MARK: - Goals

struct HoopsGoalRow: View {
    let goal: HoopsGoal

    var body: some View {
        let p = goal.progress
        let isPct = goal.type == "ShootingPercentage"
        let unit = isPct ? "%" : ""
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.title).font(.body.weight(.semibold))
                    Text(HoopsText.goalType(goal.type)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if goal.isDone { StatusPill(text: String(localized: "Achieved"), color: Theme.ok) }
            }
            if goal.type != "Custom" {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(p.current.map { "\(Units.trim($0, 1))\(unit)" } ?? "–")
                        .font(.title.weight(.bold).monospacedDigit())
                        .foregroundStyle(isPct && !p.enoughData ? Color.secondary : Color.primary)
                    Text("/ \(Units.trim(p.target, 1))\(unit)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                // Athletic tests can be lower-is-better, so they show the numbers without a bar.
                if goal.type != "Metric" {
                    ProgressBar(value: min(p.current ?? 0, p.target), total: max(p.target, 0.0001), tint: goal.isDone ? Theme.ok : Theme.hoops)
                }
                if isPct {
                    Text(!p.enoughData
                         ? HoopsText.fmt(String(localized: "{n} of {min} shots so far"), ["n": "\(p.sampleAttempts ?? 0)", "min": "\(goal.minAttempts)"])
                         : HoopsText.fmt(String(localized: "{n} shots"), ["n": "\(p.sampleAttempts ?? 0)"]))
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct HoopsGoalsView: View {
    @State private var goals = Resource<[HoopsGoal]>("")
    @State private var editing: HoopsGoalTarget?

    var body: some View {
        let list = goals.value ?? []
        let done = list.filter(\.isDone)
        let active = list.filter { !$0.isDone }
        List {
            if let e = goals.error { Section { ErrorBanner(text: e) } }
            if goals.value == nil && goals.error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            } else if list.isEmpty {
                ContentUnavailableView {
                    Label("No goals yet.", systemImage: "trophy")
                } description: {
                    Text("Pick one thing to improve, like free-throw accuracy or weekly shot volume.")
                } actions: {
                    Button("Add goal") { editing = HoopsGoalTarget(goal: nil) }.buttonStyle(.glassProminent).tint(Theme.hoops)
                }
            }
            if !active.isEmpty {
                Section(done.isEmpty ? "" : String(localized: "In progress")) {
                    ForEach(active) { g in Button { editing = HoopsGoalTarget(goal: g) } label: { HoopsGoalRow(goal: g) }.buttonStyle(.plain) }
                }
            }
            if !done.isEmpty {
                Section("Achieved") {
                    ForEach(done) { g in Button { editing = HoopsGoalTarget(goal: g) } label: { HoopsGoalRow(goal: g) }.buttonStyle(.plain) }
                }
            }
        }
        .navigationTitle("Goals")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = HoopsGoalTarget(goal: nil) } label: { Image(systemName: "plus") }.accessibilityLabel("Add goal")
            }
        }
        .sheet(item: $editing) { t in HoopsGoalEditor(goal: t.goal) }
        .live(every: 120) {
            goals.path = "/api/hoops/goals?today=\(DateOnly.today)"
            await goals.load()
        }
    }
}

struct HoopsGoalTarget: Identifiable {
    let id = UUID()
    let goal: HoopsGoal?
}

struct HoopsGoalEditor: View {
    let goal: HoopsGoal?
    @Environment(\.dismiss) private var dismiss
    @State private var metrics = Resource<[HoopsMetric]>("/api/hoops/metrics")
    @State private var type = "ShootingPercentage"
    @State private var title = ""
    @State private var category: String? = "FreeThrow"
    @State private var zone: String?
    @State private var metricId: String?
    @State private var target: Double = 70
    @State private var windowDays = 30
    @State private var minAttempts = 50
    @State private var hasDue = false
    @State private var due = Date()
    @State private var achieved = false
    @State private var seeded = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(HoopsConst.goalTypes, id: \.self) { Text(HoopsText.goalType($0)).tag($0) }
                }
                .onChange(of: type) {
                    guard seeded else { return }
                    target = type == "ShootingPercentage" ? 70 : type == "WeeklyShots" ? 300 : type == "WeeklySessions" ? 3 : 1
                }
                TextField(HoopsText.goalType(type), text: $title)
                if type == "ShootingPercentage" {
                    Picker("Shot type", selection: $category) {
                        Text("Any").tag(String?.none)
                        ForEach(HoopsConst.categories, id: \.self) { Text(HoopsText.category($0)).tag(String?.some($0)) }
                    }
                    Picker("Spot", selection: $zone) {
                        Text("Any").tag(String?.none)
                        ForEach(HoopsConst.zones, id: \.self) { Text(HoopsText.zone($0)).tag(String?.some($0)) }
                    }
                }
                if type == "Metric" {
                    Picker("Test", selection: $metricId) {
                        Text("–").tag(String?.none)
                        ForEach(metrics.value ?? []) { m in Text("\(m.name) (\(m.unit))").tag(String?.some(m.id)) }
                    }
                }
                if type != "Custom" {
                    HStack {
                        Text(type == "ShootingPercentage" ? "Target (%)" : "Target")
                        Spacer()
                        TextField("Target", value: $target, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                }
                if type == "ShootingPercentage" {
                    Stepper(value: $windowDays, in: 7...180, step: 7) { LabeledContent("Over the last (days)", value: "\(windowDays)") }
                    Stepper(value: $minAttempts, in: 10...2000, step: 10) { LabeledContent("Minimum shots before it counts", value: "\(minAttempts)") }
                }
                Toggle("Target date", isOn: $hasDue)
                if hasDue { DatePicker("Target date", selection: $due, displayedComponents: .date) }
                if type == "Custom" { Toggle("Mark achieved", isOn: $achieved) }
                if let g = goal {
                    Section { Button("Remove goal", role: .destructive) { remove(g) } }
                }
            }
            .navigationTitle(goal == nil ? "Add goal" : "Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(busy || !valid) }
            }
            .onAppear(perform: seed)
            .task { await metrics.load() }
        }
    }

    private var valid: Bool {
        switch type {
        case "ShootingPercentage": return (1...100).contains(target)
        case "WeeklyShots": return (1...5000).contains(target)
        case "WeeklySessions": return (1...14).contains(target)
        case "Metric": return target > 0 && metricId != nil
        default: return true
        }
    }

    private func seed() {
        guard !seeded else { return }
        if let g = goal {
            type = g.type; title = g.title; category = g.category; zone = g.zone; metricId = g.metricId; target = g.target
            windowDays = g.windowDays; minAttempts = g.minAttempts; achieved = g.achievedAt != nil
            if let d = g.dueOn, let date = HoopsDay.date(d) { hasDue = true; due = date }
        }
        DispatchQueue.main.async { seeded = true }
    }

    private func save() {
        busy = true
        let pct = type == "ShootingPercentage"
        let body = HoopsGoalInput(
            title: title.trimmed.isEmpty ? HoopsText.goalType(type) : String(title.trimmed.prefix(120)), type: type,
            category: pct ? category : nil, zone: pct ? zone : nil, metricId: type == "Metric" ? metricId : nil,
            target: type == "Custom" ? 1 : target, windowDays: pct ? windowDays : nil, minAttempts: pct ? minAttempts : nil,
            dueOn: hasDue ? DateOnly.string(due) : nil, achieved: type == "Custom" ? achieved : nil)
        let today = DateOnly.today
        Task {
            defer { busy = false }
            do {
                if let g = goal {
                    try await API.shared.put("/api/hoops/goals/\(g.id)?today=\(today)", body)
                } else {
                    try await API.shared.post("/api/hoops/goals?today=\(today)", body)
                }
                Toaster.shared.show(String(localized: "Goal saved"))
                Refresh.shared.bump()
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func remove(_ g: HoopsGoal) {
        Task {
            await Toaster.shared.run(String(localized: "Goal removed")) { try await API.shared.delete("/api/hoops/goals/\(g.id)") }
            dismiss()
        }
    }
}

// MARK: - Film Room

struct HoopsFilmView: View {
    @State private var notes = Resource<[HoopsFilmNote]>("/api/hoops/notes")
    @State private var query = ""
    @State private var tag: String?
    @State private var editing: HoopsFilmTarget?

    private var tags: [String] {
        var seen: [String] = []
        for n in notes.value ?? [] { for t in n.tags where !seen.contains(t) { seen.append(t) } }
        return Array(seen.prefix(12))
    }

    static func kindColor(_ k: String) -> Color {
        switch k {
        case "Observation": return Theme.run
        case "Strength": return Theme.ok
        case "Weakness": return Theme.urgent
        case "CoachFeedback": return .indigo
        default: return Theme.hoops
        }
    }

    var body: some View {
        let list = notes.value ?? []
        let filtering = tag != nil || !query.trimmed.isEmpty
        List {
            if !tags.isEmpty || tag != nil {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if let tag { HoopsChip(title: "#\(tag) ✕", isOn: true) { self.tag = nil } }
                            ForEach(tags.filter { $0 != tag }, id: \.self) { t in HoopsChip(title: "#\(t)", isOn: false) { tag = t } }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
            if let e = notes.error { Section { ErrorBanner(text: e) } }
            if notes.value == nil && notes.error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            } else if list.isEmpty {
                if filtering {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView {
                        Label("No notes yet.", systemImage: "film")
                    } description: {
                        Text("Write down a situation from practice or a game.")
                    } actions: {
                        Button("New note") { editing = HoopsFilmTarget(note: nil) }.buttonStyle(.glassProminent).tint(Theme.hoops)
                    }
                }
            }
            ForEach(list) { n in
                Section {
                    Button { editing = HoopsFilmTarget(note: n) } label: { noteCard(n) }.buttonStyle(.plain)
                    if let v = n.videoUrl, let url = URL(string: v), url.scheme == "https" || url.scheme == "http" {
                        Link(destination: url) { Label("Watch", systemImage: "arrow.up.right.square") }
                    }
                }
            }
        }
        .navigationTitle("Film Room")
        .searchable(text: $query, prompt: "Search notes")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = HoopsFilmTarget(note: nil) } label: { Image(systemName: "plus") }.accessibilityLabel("New note")
            }
        }
        .sheet(item: $editing) { t in HoopsFilmNoteSheet(note: t.note) }
        .live(every: 120) { await reload() }
        .task(id: "\(query)|\(tag ?? "")") {
            // Debounce typing a little before asking the server.
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            await reload()
        }
    }

    private func reload() async {
        var parts: [String] = []
        if let tag { parts.append("tag=\(HoopsText.query(tag))") }
        let q = query.trimmed
        if !q.isEmpty { parts.append("q=\(HoopsText.query(q))") }
        notes.path = "/api/hoops/notes" + (parts.isEmpty ? "" : "?" + parts.joined(separator: "&"))
        await notes.load()
    }

    private func noteCard(_ n: HoopsFilmNote) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(Self.kindColor(n.kind)).frame(width: 8, height: 8)
                Text(HoopsText.filmKind(n.kind)).font(.footnote.weight(.semibold)).foregroundStyle(Self.kindColor(n.kind))
                Text("· \(n.side) · \(HoopsDay.dayMonth(n.date))").font(.footnote).foregroundStyle(.secondary)
            }
            Text(n.title).font(.headline)
            if let b = n.body, !b.isEmpty { Text(b).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
            if !n.tags.isEmpty { Text(n.tags.map { "#\($0)" }.joined(separator: " ")).font(.footnote.weight(.medium)).foregroundStyle(Theme.hoops) }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

struct HoopsFilmTarget: Identifiable {
    let id = UUID()
    let note: HoopsFilmNote?
}

struct HoopsFilmNoteSheet: View {
    let note: HoopsFilmNote?
    @Environment(\.dismiss) private var dismiss
    @State private var goals = Resource<[HoopsGoal]>("")
    @State private var title = ""
    @State private var date = Date()
    @State private var kind = "Observation"
    @State private var side = "General"
    @State private var body_ = ""
    @State private var tags = ""
    @State private var video = ""
    @State private var goalId: String?
    @State private var busy = false

    private var videoValid: Bool {
        let v = video.trimmed
        guard !v.isEmpty else { return true }
        guard let u = URL(string: v), let s = u.scheme, s == "https" || s == "http", u.host != nil else { return false }
        return v.count <= 500
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section {
                    HoopsFlow(spacing: 6) {
                        ForEach(HoopsConst.filmKinds, id: \.self) { k in HoopsChip(title: HoopsText.filmKind(k), isOn: kind == k) { kind = k } }
                    }
                    .padding(.vertical, 4)
                    Picker("Side", selection: $side) {
                        ForEach(HoopsConst.filmSides, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Notes") { TextField("Notes", text: $body_, axis: .vertical).lineLimit(4...12) }
                Section {
                    TextField("Tags", text: $tags)
                } footer: { Text("Comma separated, e.g. pick and roll, closeouts") }
                Section {
                    TextField("https://", text: $video).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Video link") } footer: {
                    Text(videoValid ? "YouTube, Drive, Hudl… Videos aren't uploaded here." : "Video link must be an http(s) URL.")
                }
                if let list = goals.value, !list.isEmpty {
                    Picker("Linked goal", selection: $goalId) {
                        Text("None").tag(String?.none)
                        ForEach(list) { g in Text(g.title).tag(String?.some(g.id)) }
                    }
                }
                if let n = note {
                    Section { Button("Delete note", role: .destructive) { remove(n) } }
                }
            }
            .navigationTitle(note == nil ? "New note" : "Edit note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(busy || title.trimmed.isEmpty || !videoValid) }
            }
            .onAppear(perform: seed)
            .task {
                goals.path = "/api/hoops/goals?today=\(DateOnly.today)"
                await goals.load()
            }
        }
    }

    private func seed() {
        guard let n = note else { return }
        title = n.title; date = HoopsDay.date(n.date) ?? Date(); kind = n.kind; side = n.side; body_ = n.body ?? ""
        tags = n.tags.joined(separator: ", "); video = n.videoUrl ?? ""; goalId = n.goalId
    }

    private func save() {
        busy = true
        let tagList = Array(tags.split(whereSeparator: { $0 == "," || $0 == "،" }).map { String(String($0).trimmed.prefix(40)) }.filter { !$0.isEmpty }.prefix(12))
        let input = HoopsFilmNoteInput(
            date: DateOnly.string(date), title: String(title.trimmed.prefix(120)), body: body_.trimmed.isEmpty ? nil : String(body_.trimmed.prefix(4000)),
            kind: kind, side: side, tags: tagList, videoUrl: video.trimmed.isEmpty ? nil : video.trimmed, goalId: goalId, sessionId: note?.sessionId)
        let id = note?.id ?? clientId()
        Task {
            defer { busy = false }
            do {
                try await API.shared.put("/api/hoops/notes/\(id)", input)
                Toaster.shared.show(String(localized: "Note saved"))
                Refresh.shared.bump()
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func remove(_ n: HoopsFilmNote) {
        Task {
            await Toaster.shared.run(String(localized: "Note deleted")) { try await API.shared.delete("/api/hoops/notes/\(n.id)") }
            dismiss()
        }
    }
}
