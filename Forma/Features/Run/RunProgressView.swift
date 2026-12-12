import Charts
import SwiftUI

/// Running progress (web: app/(app)/run/progress/page.tsx): 12-week distance / long-run trend, race predictions,
/// best efforts, race goals, and heart-rate + pace zones.
struct RunProgressView: View {
    @State private var weekly = Resource<[RunWeek]>("/api/runs/weekly?weeks=12")
    @State private var prs = Resource<[RunPr]>("/api/runs/prs")
    @State private var fitness = Resource<RunFitness>("/api/runs/fitness")
    @State private var goals = Resource<[RunRaceGoal]>("/api/race-goals/")
    @State private var zoneDist = Resource<RunZoneDistribution>("/api/runs/zones?weeks=8")
    @State private var chart = "distance"
    @State private var addingGoal = false
    @State private var goalToDelete: RunRaceGoal?
    @State private var zonesOpen = false

    private struct WeekPoint: Identifiable {
        let id: String
        let label: String
        let distance: Double
        let longest: Double?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                distanceSection
                RunFormSection()
                predictionsSection
                RunPredictionTrendSection()
                bestEffortsSection
                raceGoalsSection
                zonesSection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Progress")
        .live(every: 60) {
            await weekly.load()
            await prs.load()
            await fitness.load()
            await goals.load()
            await zoneDist.load()
        }
        .sheet(isPresented: $addingGoal) { RunAddGoalSheet() }
        .confirmationDialog("Delete \(goalToDelete?.name ?? "")?", isPresented: Binding(get: { goalToDelete != nil }, set: { if !$0 { goalToDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let g = goalToDelete { Task { await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/race-goals/\(g.id)") } } }
            }
        }
    }

    /// Fills empty weeks so the chart shows a true 12-week window.
    private var points: [WeekPoint] {
        let byWeek = Dictionary((weekly.value ?? []).map { ($0.weekStart, $0) }, uniquingKeysWith: { a, _ in a })
        let cal = Calendar.current
        let monday = DateOnly.parse(RunHomeView.mondayString()) ?? Date()
        return (0..<12).map { i in
            let d = cal.date(byAdding: .day, value: -(11 - i) * 7, to: monday) ?? monday
            let key = DateOnly.string(d)
            let w = byWeek[key]
            return WeekPoint(id: key, label: d.formatted(.dateTime.day().month(.abbreviated)),
                             distance: w.map { RunFmt.toUnit($0.distanceKm) } ?? 0, longest: w?.longestKm.map { RunFmt.toUnit($0) })
        }
    }

    private var distanceSection: some View {
        let pts = points
        let avg = pts.reduce(0) { $0 + $1.distance } / Double(max(pts.count, 1))
        let longest = pts.compactMap(\.longest).max() ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Weekly distance")
            Card {
                if weekly.value == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("This week").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.1f", pts.last?.distance ?? 0)).font(.largeTitle.weight(.bold).monospacedDigit())
                                Text(RunFmt.distUnit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Avg / week").font(.caption).foregroundStyle(.secondary)
                            Text(String(format: "%.1f", avg)).font(.headline.monospacedDigit())
                        }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Longest").font(.caption).foregroundStyle(.secondary)
                            Text(String(format: "%.1f", longest)).font(.headline.monospacedDigit())
                        }
                        .padding(.leading, 12)
                    }
                    Chart(pts) { p in
                        if chart == "distance" {
                            BarMark(x: .value("Week", p.label), y: .value("Distance", p.distance))
                                .foregroundStyle(Theme.run)
                                .cornerRadius(5)
                        } else if let l = p.longest {
                            LineMark(x: .value("Week", p.label), y: .value("Longest", l))
                                .foregroundStyle(RunColors.purple)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                            PointMark(x: .value("Week", p.label), y: .value("Longest", l))
                                .foregroundStyle(RunColors.purple)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: pts.enumerated().filter { $0.offset % 3 == 0 || $0.offset == pts.count - 1 }.map(\.element.label)) { _ in
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 180)
                    Picker("Chart", selection: $chart) {
                        Text("Weekly distance").tag("distance")
                        Text("Long run trend").tag("longest")
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private var predictionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Race predictions")
            if let f = fitness.value, let v = f.vdot, let preds = f.predictions, !preds.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(preds) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.distance).font(.footnote).foregroundStyle(.secondary)
                            Text(Durations.clock(p.seconds)).font(.title2.weight(.bold).monospacedDigit())
                            Text("\(RunFmt.pace(p.distanceKm > 0 ? p.seconds / p.distanceKm : nil)) \(RunFmt.paceUnit)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
                    }
                }
                Text("From your best effort in the last 12 weeks · VDOT \(Units.trim(v, 1))").font(.footnote).foregroundStyle(.secondary)
            } else {
                Card { Text("Run 3 km or more to unlock race predictions and pace zones.").font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    private var bestEffortsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Best efforts")
            let list = prs.value ?? []
            if list.isEmpty {
                Card { Text("Run 1 km or more to set your first best effort.").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { pr in
                        NavigationLink {
                            if pr.label == "Longest run" { RunDetailView(runId: pr.runId) } else { RunPrHistoryView(label: pr.label) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "trophy.fill").foregroundStyle(Color(light: 0xd4a000, dark: 0xffcc00))
                                    .frame(width: 32, height: 32).background(Color(light: 0xd4a000, dark: 0xffcc00).opacity(0.15), in: .circle)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pr.label)
                                    Text(pr.achievedAt.formatted(.dateTime.day().month(.abbreviated).year())).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(pr.label == "Longest run" ? "\(RunFmt.dist(pr.distanceKm)) \(RunFmt.distUnit)" : Durations.clock(pr.seconds))
                                        .font(.headline.monospacedDigit())
                                    Text("\(RunFmt.pace(pr.distanceKm > 0 ? pr.seconds / pr.distanceKm : nil)) \(RunFmt.paceUnit)")
                                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if pr.id != list.last?.id { Divider().padding(.leading, 58) }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private var raceGoalsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Race goals")
                Button { addingGoal = true } label: { Label("New goal", systemImage: "plus") }.font(.subheadline.weight(.medium)).tint(Theme.run)
            }
            let list = goals.value ?? []
            if list.isEmpty {
                Card { Text("Set a race to see how your fitness compares to your goal time.").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { g in
                        HStack(spacing: 12) {
                            Image(systemName: g.isAchieved == true ? "checkmark.seal.fill" : "flag.fill")
                                .foregroundStyle(g.isAchieved == true ? RunColors.green : Theme.run)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.name).lineLimit(1)
                                Text(goalLine(g)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { goalToDelete = g } label: { Image(systemName: "trash").foregroundStyle(.secondary).frame(width: 44, height: 44) }
                                .buttonStyle(.plain).accessibilityLabel("Delete")
                        }
                        .padding(.leading, 14).padding(.vertical, 4)
                        if g.id != list.last?.id { Divider().padding(.leading, 44) }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private func goalLine(_ g: RunRaceGoal) -> String {
        var parts: [String] = []
        if let d = g.raceDate { parts.append(RunFmt.day(d, .dateTime.day().month(.abbreviated))) }
        if let t = g.targetTimeSeconds { parts.append("Target \(Durations.clock(t))") }
        if let p = g.predictedSeconds { parts.append("Predicted \(Durations.clock(p))") }
        return parts.isEmpty ? RunCopy.raceDistance(g.distance) : parts.joined(separator: " · ")
    }

    private var zonesSection: some View {
        DisclosureGroup(isExpanded: $zonesOpen) {
            VStack(alignment: .leading, spacing: 18) {
                RunWeeklyZones(dist: zoneDist.value)
                if let z = fitness.value?.zones {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Your pace zones").font(.headline)
                            Spacer()
                            if let v = fitness.value?.vdot { Text("VDOT \(Units.trim(v, 1))").font(.footnote).foregroundStyle(.secondary) }
                        }
                        RunZonesList(zones: z)
                    }
                }
            }
            .padding(.top, 10)
        } label: {
            Label("Training zones", systemImage: "heart.text.square.fill").foregroundStyle(RunColors.pink)
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        .tint(RunColors.pink)
    }
}

/// Weekly stacked minutes per heart-rate zone with an 80/20 check.
private struct RunWeeklyZones: View {
    let dist: RunZoneDistribution?

    private struct Bar: Identifiable {
        let id: String
        let week: String
        let zone: Int
        let minutes: Double
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Heart-rate zones").font(.headline)
            if let d = dist {
                let tracked = d.totalSeconds.reduce(0, +)
                if d.zones.zones.isEmpty {
                    Text("Add your birth date or max heart rate in More to see heart-rate zones.").font(.subheadline).foregroundStyle(.secondary)
                } else if tracked == 0 {
                    Text("Log average heart rate (or per-split heart rate) to see time in zones.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    if let share = d.easyShare {
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Easy running").font(.footnote).foregroundStyle(.secondary)
                                Text("\(Int((share * 100).rounded()))%").font(.largeTitle.weight(.bold).monospacedDigit())
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(share >= 0.75 ? "Nicely polarized" : "Too much moderate–hard running")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(share >= 0.75 ? Theme.ok : Theme.waiting)
                                Text("Aim for about 80% easy (zones 1–2)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("Weekly time in zones").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Chart(bars(d)) { b in
                        BarMark(x: .value("Week", b.week), y: .value("Minutes", b.minutes))
                            .foregroundStyle(by: .value("Zone", "Z\(b.zone + 1)"))
                    }
                    .chartForegroundStyleScale(range: RunColors.hrZones)
                    .chartLegend(.hidden)
                    .frame(height: 150)
                    Divider()
                    RunHrBreakdown(seconds: d.totalSeconds, zones: d.zones.zones, untracked: 0)
                    if let s = RunHrText.source(d.zones) { Text(s).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                ProgressView()
            }
        }
    }

    private func bars(_ d: RunZoneDistribution) -> [Bar] {
        d.weeks.flatMap { w in
            w.seconds.enumerated().map { i, s in
                Bar(id: "\(w.weekStart)-\(i)", week: RunFmt.day(w.weekStart, .dateTime.day().month(.abbreviated)), zone: i, minutes: s / 60)
            }
        }
    }
}

private struct RunAddGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var distance = "FiveK"
    @State private var customKm = ""
    @State private var name = ""
    @State private var targetTime = ""
    @State private var hasDate = false
    @State private var raceDate = Calendar.current.date(byAdding: .month, value: 2, to: Date()) ?? Date()
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("Race distance", selection: $distance) {
                    ForEach(["FiveK", "TenK", "HalfMarathon", "Marathon", "Custom"], id: \.self) { d in Text(RunCopy.raceDistance(d)).tag(d) }
                }
                if distance == "Custom" {
                    TextField("Distance (km)", text: $customKm).keyboardType(.decimalPad)
                }
                TextField("Name", text: $name, prompt: Text(RunCopy.raceDistance(distance)))
                TextField("Target time", text: $targetTime, prompt: Text("0:25:00")).keyboardType(.numbersAndPunctuation)
                Toggle("Race date", isOn: $hasDate)
                if hasDate { DatePicker("Date", selection: $raceDate, displayedComponents: .date) }
                if let error { ErrorBanner(text: error) }
            }
            .navigationTitle("New goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        error = nil
        let target = targetTime.trimmed.isEmpty ? nil : RunFmt.parseDuration(targetTime)
        if !targetTime.trimmed.isEmpty && target == nil { error = "Enter a time like 45:00 or 1:05:30."; return }
        let km = RunFmt.number(customKm)
        if distance == "Custom" && !((km ?? 0) > 0) { error = "Custom races need a distance in km."; return }
        struct ReqBody: Encodable {
            let name: String
            let distance: String
            let distanceKm: Double?
            let targetTimeSeconds: Int?
            let raceDate: String?
        }
        let body = ReqBody(name: name.trimmed.isEmpty ? RunCopy.raceDistance(distance) : String(name.trimmed.prefix(120)),
                        distance: distance, distanceKm: distance == "Custom" ? km : nil, targetTimeSeconds: target,
                        raceDate: hasDate ? DateOnly.string(raceDate) : nil)
        busy = true
        defer { busy = false }
        do {
            let _: JSONValue = try await API.shared.post("/api/race-goals/", body, as: JSONValue.self)
            Toaster.shared.show("Goal saved")
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
