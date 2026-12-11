import Charts
import SwiftUI

// MARK: - Fitness & Freshness

/// Fitness (42-day load), fatigue (7-day) and form (fitness - fatigue), with a status (GET /api/runs/form).
struct RunFormSection: View {
    @State private var days = 90
    @State private var form: RunForm?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Fitness & freshness")
            Card {
                if let f = form {
                    HStack(alignment: .top) {
                        RunMetric(label: "Fitness", value: "\(Int(f.fitness.rounded()))", color: Theme.run)
                        RunMetric(label: "Fatigue", value: "\(Int(f.fatigue.rounded()))", color: RunColors.pink)
                        RunMetric(label: "Form", value: "\(f.form >= 0 ? "+" : "")\(Int(f.form.rounded()))", color: RunCopy2.formColor(f.status))
                    }
                    HStack(spacing: 8) {
                        StatusPill(text: RunCopy2.formStatus(f.status), color: RunCopy2.formColor(f.status))
                        Text(RunCopy2.formHint(f.status)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Chart {
                        ForEach(f.days) { d in
                            if let date = DateOnly.parse(d.date) {
                                LineMark(x: .value("Day", date), y: .value("Value", d.fitness), series: .value("Line", "Fitness"))
                                    .foregroundStyle(Theme.run).interpolationMethod(.monotone)
                                LineMark(x: .value("Day", date), y: .value("Value", d.fatigue), series: .value("Line", "Fatigue"))
                                    .foregroundStyle(RunColors.pink.opacity(0.7)).interpolationMethod(.monotone)
                                BarMark(x: .value("Day", date), y: .value("Form", d.form))
                                    .foregroundStyle(d.form >= 0 ? RunColors.green.opacity(0.45) : Color(light: 0xff9f0a, dark: 0xff9f0a).opacity(0.45))
                            }
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(height: 180)
                    Picker("Window", selection: $days) {
                        Text("6 weeks").tag(42)
                        Text("3 months").tag(90)
                        Text("1 year").tag(365)
                    }
                    .pickerStyle(.segmented)
                    Text(RunCopy2.loadSource(f.loadSource)).font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .task(id: days) { form = try? await API.shared.get("/api/runs/form?days=\(days)&tz=\(RunTz.minutes)", as: RunForm.self) }
    }
}

// MARK: - Race prediction trend

struct RunPredictionTrendSection: View {
    @State private var distanceKm = 10.0
    @State private var trend: RunPredictionTrend?

    private let options: [(String, Double)] = [("5K", 5), ("10K", 10), ("Half", 21.0975), ("Marathon", 42.195)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Prediction trend")
            Card {
                Picker("Distance", selection: $distanceKm) {
                    ForEach(options, id: \.1) { o in Text(o.0).tag(o.1) }
                }
                .pickerStyle(.segmented)
                if let t = trend {
                    let pts = t.points.compactMap { p -> (Date, Double)? in
                        guard let s = p.seconds, let d = DateOnly.parse(p.weekEnd) else { return nil }
                        return (d, s)
                    }
                    if pts.count < 2 {
                        Text("Run a few more efforts of 3 km or more to see your prediction trend.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        if let last = pts.last { Text(Durations.clock(last.1)).font(.title.weight(.bold).monospacedDigit()) }
                        Chart {
                            ForEach(pts, id: \.0) { p in
                                LineMark(x: .value("Week", p.0), y: .value("Time", p.1 / 60)).interpolationMethod(.monotone).foregroundStyle(Theme.run)
                                PointMark(x: .value("Week", p.0), y: .value("Time", p.1 / 60)).foregroundStyle(Theme.run).symbolSize(20)
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let m = v.as(Double.self) { Text(RunFmt.mmss(m * 60)) } } } }
                        .frame(height: 160)
                    }
                    Text(t.note).font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            }
        }
        .task(id: distanceKm) { trend = try? await API.shared.get("/api/runs/prediction-trend?distanceKm=\(distanceKm)&weeks=26", as: RunPredictionTrend.self) }
    }
}

// MARK: - PR history

struct RunPrHistoryView: View {
    let label: String
    @State private var points: [RunPrHistoryPoint]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let pts = points {
                    if pts.isEmpty {
                        EmptyState(symbol: "trophy", title: "No history yet", detail: "Your \(label) bests will show here.")
                    } else {
                        Card {
                            Chart {
                                ForEach(pts) { p in
                                    LineMark(x: .value("Date", p.achievedAt), y: .value("Time", p.seconds / 60)).interpolationMethod(.stepEnd)
                                    PointMark(x: .value("Date", p.achievedAt), y: .value("Time", p.seconds / 60))
                                }
                            }
                            .foregroundStyle(Color(light: 0xff9f0a, dark: 0xffb340))
                            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let m = v.as(Double.self) { Text(Durations.clock(m * 60)) } } } }
                            .frame(height: 200)
                        }
                        VStack(spacing: 8) {
                            ForEach(pts.reversed()) { p in
                                NavigationLink { RunDetailView(runId: p.runId) } label: {
                                    HStack {
                                        Text(p.achievedAt.formatted(.dateTime.day().month(.abbreviated).year()))
                                        Spacer()
                                        Text(p.pace).foregroundStyle(.secondary)
                                        Text(Durations.clock(p.seconds)).fontWeight(.semibold)
                                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                    }
                                    .font(.subheadline.monospacedDigit())
                                    .padding(14)
                                    .background(.background.secondary, in: .rect(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(label)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let q = label.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? label
            points = (try? await API.shared.get("/api/runs/prs/history?label=\(q)", as: [RunPrHistoryPoint].self)) ?? []
        }
    }
}

// MARK: - Training log (calendar, weekly and yearly totals, goals)

struct RunTrainingLogView: View {
    @State private var monthStart: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var log: RunTrainingLog?
    @State private var error: String?
    @State private var editingGoals = false
    @State private var refresh = Refresh.shared

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                goalsSection
                calendarSection
                yearSection
                if let error { ErrorBanner(text: error) }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Training log")
        .task(id: "\(monthStart.timeIntervalSince1970)-\(refresh.tick)") { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $editingGoals) { RunGoalsEditor(goals: log?.goals ?? []) }
    }

    /// Mondays-first grid covering the month.
    private var gridStart: Date {
        let weekday = cal.component(.weekday, from: monthStart)
        let back = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: -back, to: monthStart) ?? monthStart
    }

    private func load() async {
        let from = DateOnly.string(gridStart)
        let to = DateOnly.string(cal.date(byAdding: .day, value: 41, to: gridStart) ?? gridStart)
        do {
            log = try await API.shared.get("/api/runs/log?from=\(from)&to=\(to)&tz=\(RunTz.minutes)", as: RunTrainingLog.self)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Goals")
                Button(log?.goals.isEmpty ?? true ? "Add" : "Edit") { editingGoals = true }.font(.subheadline.weight(.semibold))
            }
            if let goals = log?.goals, !goals.isEmpty {
                Card {
                    ForEach(goals) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(RunCopy2.goalPeriod(g.period)) · \(RunCopy2.goalMetric(g.metric))").font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(RunCopy2.goalValue(g.metric, g.current)) / \(RunCopy2.goalValue(g.metric, g.target))")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            ProgressBar(value: min(g.fraction, 1), total: 1, tint: g.fraction >= 1 ? RunColors.green : Theme.run)
                        }
                    }
                }
            } else {
                Card { Text("Set a weekly, monthly or yearly goal for distance, time, runs or climbing.").font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    private var calendarSection: some View {
        let byDay = Dictionary((log?.days ?? []).map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let byWeek = Dictionary((log?.weeks ?? []).map { ($0.weekStart, $0) }, uniquingKeysWith: { a, _ in a })
        let maxKm = max((log?.days ?? []).map(\.distanceKm).max() ?? 1, 1)
        let month = cal.component(.month, from: monthStart)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.glass).accessibilityLabel("Previous month")
                Spacer()
                Text(monthStart.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.glass).accessibilityLabel("Next month")
            }
            Card {
                Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                    GridRow {
                        ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                            Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Text(RunFmt.distUnit).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    ForEach(0..<6, id: \.self) { w in
                        let weekStart = cal.date(byAdding: .day, value: w * 7, to: gridStart) ?? gridStart
                        GridRow {
                            ForEach(0..<7, id: \.self) { d in
                                let day = cal.date(byAdding: .day, value: d, to: weekStart) ?? weekStart
                                let key = DateOnly.string(day)
                                RunLogBubble(day: cal.component(.day, from: day), entry: byDay[key], maxKm: maxKm,
                                             inMonth: cal.component(.month, from: day) == month, isToday: key == DateOnly.today)
                            }
                            Text(byWeek[DateOnly.string(weekStart)].map { RunFmt.dist($0.totals.distanceKm, 1) } ?? "–")
                                .font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                                .frame(minWidth: 30)
                        }
                    }
                }
            }
        }
    }

    private var yearSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let l = log {
                SectionHeader(title: "\(String(l.year)) so far")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(value: "\(RunFmt.dist(l.yearTotals.distanceKm, 0)) \(RunFmt.distUnit)", label: delta(l.yearTotals.distanceKm, l.previousYearToDate?.distanceKm, "Distance"))
                    StatTile(value: RunFmt.shortDuration(l.yearTotals.durationSeconds), label: "Time")
                    StatTile(value: "\(l.yearTotals.runs)", label: delta(Double(l.yearTotals.runs), l.previousYearToDate.map { Double($0.runs) }, "Runs"))
                    StatTile(value: "\(Int(l.yearTotals.elevationM.rounded())) m", label: "Climbing")
                }
            }
        }
    }

    private func delta(_ now: Double, _ before: Double?, _ label: String) -> String {
        guard let b = before, b > 0 else { return label }
        let pct = Int(((now - b) / b * 100).rounded())
        return "\(label) · \(pct >= 0 ? "+" : "")\(pct)% vs last year"
    }

    private func shift(_ months: Int) {
        if let d = cal.date(byAdding: .month, value: months, to: monthStart) { monthStart = d }
    }
}

/// A day in the log: bubble sized by distance, coloured by the day's main run type.
struct RunLogBubble: View {
    let day: Int
    let entry: RunLogDay?
    let maxKm: Double
    let inMonth: Bool
    let isToday: Bool

    var body: some View {
        ZStack {
            if let e = entry, e.distanceKm > 0 {
                let size = 12 + 24 * min(sqrt(e.distanceKm / maxKm), 1)
                Circle().fill(RunColors.type(e.mainType).opacity(0.85)).frame(width: size, height: size)
            }
            Text("\(day)").font(.caption2.monospacedDigit().weight(isToday ? .bold : .regular))
                .foregroundStyle(entry != nil ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.5)))
        }
        .frame(width: 38, height: 38)
        .overlay { if isToday { Circle().stroke(Theme.run, lineWidth: 1.5).frame(width: 36, height: 36) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.map { "Day \(day), \(String(format: "%.1f", $0.distanceKm)) km" } ?? "Day \(day), no run")
    }
}

/// Add, change and remove distance / time / runs / climbing goals per week, month or year.
struct RunGoalsEditor: View {
    let goals: [RunGoalProgress]
    @Environment(\.dismiss) private var dismiss
    @State private var period = "week"
    @State private var metric = "distance"
    @State private var target = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if !goals.isEmpty {
                    Section("Current goals") {
                        ForEach(goals) { g in
                            HStack {
                                Text("\(RunCopy2.goalPeriod(g.period)) · \(RunCopy2.goalMetric(g.metric))")
                                Spacer()
                                Text(RunCopy2.goalValue(g.metric, g.target)).foregroundStyle(.secondary)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await Toaster.shared.run("Goal removed") { try await API.shared.delete("/api/runs/goals/\(g.id)") }; dismiss() }
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                }
                Section("Set a goal") {
                    Picker("Period", selection: $period) {
                        Text("Week").tag("week"); Text("Month").tag("month"); Text("Year").tag("year")
                    }
                    Picker("Measure", selection: $metric) {
                        Text("Distance").tag("distance"); Text("Time").tag("time"); Text("Runs").tag("runs"); Text("Elevation").tag("elevation")
                    }
                    TextField(placeholder, text: $target).keyboardType(.decimalPad)
                }
                if let error { Section { ErrorBanner(text: error) } }
            }
            .navigationTitle("Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(RunFmt.number(target) == nil) }
            }
        }
    }

    @MainActor private var placeholder: String {
        switch metric {
        case "distance": "Target (\(RunFmt.distUnit))"
        case "time": "Target (hours)"
        case "elevation": "Target (m)"
        default: "Target (runs)"
        }
    }

    private func save() async {
        guard var v = RunFmt.number(target), v > 0 else { return }
        if metric == "distance" { v = RunFmt.fromUnit(v) }
        if metric == "time" { v *= 60 } // hours in, minutes stored
        do {
            try await API.shared.put("/api/runs/goals", RunGoalPayload(period: period, metric: metric, target: v))
            Refresh.shared.bump()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
