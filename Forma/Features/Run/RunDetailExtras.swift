import Charts
import SwiftUI

/// Best efforts inside one run, with PR and all-time rank badges (GET /api/runs/{id}/efforts).
struct RunEffortsCard: View {
    let runId: String
    @State private var efforts: [RunEffort] = []

    var body: some View {
        Group {
            if !efforts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Best efforts")
                    Card {
                        ForEach(efforts) { e in
                            HStack {
                                Text(e.label).font(.subheadline.weight(.semibold))
                                if e.isPr {
                                    StatusPill(text: "PR", color: Color(light: 0xff9f0a, dark: 0xffb340))
                                } else if e.rank <= 3 {
                                    StatusPill(text: e.rank == 2 ? "2nd best" : "3rd best", color: .secondary)
                                }
                                Spacer()
                                Text(Durations.clock(e.seconds)).font(.subheadline.weight(.semibold).monospacedDigit())
                                Text("\(RunFmt.pace(e.seconds / max(e.distanceKm, 0.001))) \(RunFmt.paceUnit)")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 72, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .task { efforts = (try? await API.shared.get("/api/runs/\(runId)/efforts", as: [RunEffort].self)) ?? [] }
    }
}

/// Segments this run went through (friends-only leaderboards live on the segment page).
struct RunSegmentsOnRunCard: View {
    let runId: String
    @State private var efforts: [RunSegmentOnRun] = []

    var body: some View {
        Group {
            if !efforts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Segments", count: efforts.count)
                    VStack(spacing: 8) {
                        ForEach(efforts) { e in
                            NavigationLink { RunSegmentDetailView(segmentId: e.segmentId) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: e.isPr ? "trophy.fill" : "point.topleft.down.to.point.bottomright.curvepath")
                                        .foregroundStyle(e.isPr ? Color(light: 0xff9f0a, dark: 0xffb340) : Theme.run)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                        Text("\(RunFmt.dist(e.distanceKm)) \(RunFmt.distUnit) · \(e.isPr ? "Your best" : "Rank \(e.myRank) of \(e.myEfforts)")")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Durations.clock(e.elapsedSeconds)).font(.subheadline.weight(.bold).monospacedDigit())
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                                .padding(14)
                                .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .task { efforts = (try? await API.shared.get("/api/runs/\(runId)/segments", as: [RunSegmentOnRun].self)) ?? [] }
    }
}

/// Cut a segment out of a run with a GPS track: start and end sliders over the run's distance, and a name.
struct RunCreateSegmentSheet: View {
    let run: RunActivity
    @Environment(\.dismiss) private var dismiss
    @State private var startKm = 0.0
    @State private var endKm = 1.0
    @State private var name = ""
    @State private var saving = false
    @State private var error: String?

    private var points: [RunTrackPoint] { RunTrack.parse(run.trackJson) }
    private var totalKm: Double { RunTrack.cumulativeKm(points).last ?? run.distanceKm }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RunRouteMap(points: slice, height: 200, paceColored: false).listRowInsets(EdgeInsets())
                }
                Section("Stretch") {
                    VStack(alignment: .leading) {
                        Text("Start \(RunFmt.dist(startKm)) \(RunFmt.distUnit)").font(.subheadline.monospacedDigit())
                        Slider(value: $startKm, in: 0...max(totalKm - 0.2, 0.01), step: 0.01)
                    }
                    VStack(alignment: .leading) {
                        Text("End \(RunFmt.dist(endKm)) \(RunFmt.distUnit)").font(.subheadline.monospacedDigit())
                        Slider(value: $endKm, in: min(0.2, totalKm)...max(totalKm, 0.21), step: 0.01)
                    }
                    Text("Length \(RunFmt.dist(max(endKm - startKm, 0))) \(RunFmt.distUnit)").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Name") {
                    TextField("e.g. Park hill", text: $name)
                }
                Section {
                    Text("Your efforts and your friends' runs over this stretch are matched automatically. Leaderboards only show friends who share their running with you.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let error { Section { ErrorBanner(text: error) } }
            }
            .navigationTitle("New segment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await save() } }.disabled(saving || name.trimmed.isEmpty || endKm - startKm < 0.2)
                }
            }
            .onAppear {
                startKm = 0
                endKm = min(1, totalKm)
            }
        }
    }

    private var slice: [RunTrackPoint] {
        let km = RunTrack.cumulativeKm(points)
        let s = points.indices.filter { km[$0] >= startKm && km[$0] <= endKm }.map { points[$0] }
        return s.count > 1 ? s : points
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let created = try await API.shared.post("/api/segments",
                RunCreateSegmentPayload(runId: run.id, startKm: startKm, endKm: endKm, name: String(name.trimmed.prefix(120))),
                as: RunSegmentSummary.self)
            Toaster.shared.show("Segment \"\(created.name)\" created")
            Refresh.shared.bump()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Step-by-step against targets and the coach's "why" (GET /api/runs/{id}/analysis, null when not linked).
struct RunAnalysisCard: View {
    let analysis: RunWorkoutAnalysis
    var treadmill = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "How it went")
            Card {
                if analysis.workSteps > 0 {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(analysis.workOnTarget)/\(analysis.workSteps)").font(.title.weight(.bold).monospacedDigit())
                        Text("hard efforts on target").font(.subheadline).foregroundStyle(.secondary)
                    }
                } else if let o = analysis.overall {
                    RunFeedbackBadge(feedback: o)
                }
                ForEach(analysis.why) { w in
                    Label { Text(w.text).font(.subheadline) } icon: { Image(systemName: icon(w.code)).foregroundStyle(color(w.code)) }
                }
                Text(RunCopy2.analysisSource(analysis.source)).font(.caption).foregroundStyle(.secondary)
            }
            let shown = analysis.steps.filter { $0.seconds > 0 }
            if !shown.isEmpty {
                Card {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Text("Step").gridColumnAlignment(.leading)
                            Text("Target").gridColumnAlignment(.trailing)
                            Text(treadmill ? "Speed" : "Pace").gridColumnAlignment(.trailing)
                            Text("")
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(shown) { s in
                            GridRow {
                                HStack(spacing: 6) {
                                    Capsule().fill(RunColors.zone(s.zone ?? (s.kind == "recovery" ? "recovery" : "easy"))).frame(width: 4, height: 18)
                                    Text("\(s.index + 1). \(RunCopy.stepKind(s.kind))").lineLimit(1)
                                }
                                Text(target(s)).foregroundStyle(.secondary)
                                Text(actual(s)).fontWeight(.semibold)
                                Image(systemName: s.verdict == "on" ? "checkmark.circle.fill" : s.verdict == "fast" ? "arrow.up.circle.fill" : s.verdict == "slow" ? "arrow.down.circle.fill" : "minus.circle")
                                    .foregroundStyle(RunCopy2.verdictColor(s.verdict))
                                    .accessibilityLabel(RunCopy2.verdict(s.verdict))
                            }
                            .font(.footnote.monospacedDigit())
                        }
                    }
                }
            }
        }
    }

    @MainActor private func target(_ s: RunStepResult) -> String {
        guard let f = s.targetFast, let sl = s.targetSlow else { return "–" }
        return treadmill ? "\(RunFmt.speed(secondsPerKm: sl))–\(RunFmt.speed(secondsPerKm: f))" : RunFmt.range(fast: f, slow: sl)
    }

    @MainActor private func actual(_ s: RunStepResult) -> String {
        guard let p = s.pace else { return Durations.clock(s.seconds) }
        return treadmill ? RunFmt.speed(secondsPerKm: p) : RunFmt.pace(p)
    }

    private func icon(_ code: String) -> String {
        switch code {
        case "work_on_target", "on_target": "checkmark.seal.fill"
        case "work_fast", "easy_too_fast", "recoveries_fast": "hare.fill"
        case "work_slow", "slow_overall": "tortoise.fill"
        case "work_faded": "chart.line.downtrend.xyaxis"
        case "easy_hr_high": "heart.fill"
        case "fatigue_high": "battery.25percent"
        default: "info.circle.fill"
        }
    }

    private func color(_ code: String) -> Color {
        switch code {
        case "work_on_target", "on_target": RunColors.green
        case "work_fast", "easy_too_fast", "recoveries_fast": Color(light: 0xff9f0a, dark: 0xff9f0a)
        case "easy_hr_high", "fatigue_high": RunColors.pink
        default: Theme.run
        }
    }
}

/// Loads the analysis for a run; shows nothing when the run isn't linked to a planned session.
struct RunAnalysisLoader: View {
    let runId: String
    @State private var analysis: RunWorkoutAnalysis?

    var body: some View {
        Group { if let a = analysis { RunAnalysisCard(analysis: a) } }
            .task { analysis = (try? await API.shared.get("/api/runs/\(runId)/analysis", as: RunWorkoutAnalysis?.self)) ?? nil }
    }
}
