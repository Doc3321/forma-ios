import Charts
import SwiftUI

/// Run detail (web: app/(app)/run/[id]/page.tsx): hero distance, metrics, MapKit route, plan link with pace
/// feedback, work intervals with a share card (reps only), splits, pace and elevation charts, heart-rate zones, notes, edit and delete.
struct RunDetailView: View {
    let runId: String
    @State private var run: Resource<RunActivity>
    @State private var confirmDelete = false
    @State private var creatingSegment = false
    @State private var share: RunShareFile?
    @State private var sharingRun = false
    @Environment(\.dismiss) private var dismiss

    init(runId: String) {
        self.runId = runId
        _run = State(initialValue: Resource<RunActivity>("/api/runs/\(runId)"))
    }

    var body: some View {
        ScrollView {
            if let r = run.value {
                content(r)
            } else if let e = run.error {
                ErrorBanner(text: e).padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(run.value.map { $0.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) } ?? "Run")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let r = run.value {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sharingRun = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(CoachL10n.pick("Share run", "שיתוף הריצה"))
                        .accessibilityIdentifier("run.share")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CoachAskButton(context: CoachChatContext(activityId: r.id,
                                                             label: "\(r.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · Run \(r.distanceKm.clean) km"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { RunLogView(editing: r) } label: { Image(systemName: "pencil") }.accessibilityLabel("Edit")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let u = r.externalUrl, let url = URL(string: u) { Link(destination: url) { Label("Open in Strava", systemImage: "arrow.up.right.square") } }
                        if r.hasTrack == true || r.trackJson != nil {
                            Button { Task { await exportGpx(r) } } label: { Label("Export GPX", systemImage: "square.and.arrow.up") }
                            Button { Task { await saveRoute() } } label: { Label("Save as route", systemImage: "map") }
                            Button { creatingSegment = true } label: { Label("Create segment", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete run", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
        }
        .live(run, every: 60)
        .runShareSheet($share)
        .sheet(isPresented: $sharingRun) {
            if let r = run.value { RunShareView(run: r, points: RunTrack.parse(r.trackJson)) }
        }
        .sheet(isPresented: $creatingSegment) { if let r = run.value { RunCreateSegmentSheet(run: r) } }
        .confirmationDialog("Delete this run?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    var ok = false
                    await Toaster.shared.run("Run deleted") {
                        try await API.shared.delete("/api/runs/\(runId)")
                        ok = true
                    }
                    if ok { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func content(_ r: RunActivity) -> some View {
        let points = RunTrack.parse(r.trackJson)
        VStack(alignment: .leading, spacing: 18) {
            header(r)
            metrics(r)
            if points.count > 1 { RunRouteMap(points: points, height: 260) }
            if let link = r.planLink { planLink(link) }
            if r.planLink != nil { RunAnalysisLoader(runId: r.id) }
            RunIntervalsSection(runId: r.id, run: r, points: points)
            RunEffortsCard(runId: r.id)
            RunSegmentsOnRunCard(runId: r.id)
            if !r.splitList.isEmpty { RunSplitsCard(splits: r.splitList) }
            RunPaceCharts(run: r, points: points)
            RunZonesForRun(runId: r.id, heartRate: r.heartRate)
            if let n = r.notes, !n.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Notes")
                    Card { Text(n).font(.body) }
                }
            }
            if r.source != "Strava" { RunSocialSection(runId: r.id) }
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("Delete", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .padding(.top, 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
    }

    private func exportGpx(_ r: RunActivity) async {
        let name = "Run \(DateOnly.string(r.startedAt)).gpx"
        do { share = RunShareFile(url: try await RunFiles.download("/api/runs/\(runId)/gpx", fileName: name)) }
        catch { Toaster.shared.show(error.localizedDescription, error: true) }
    }

    private func saveRoute() async {
        await Toaster.shared.run("Saved to your routes") {
            _ = try await API.shared.post("/api/routes/from-run/\(runId)", RunRouteFromRunPayload(name: nil), as: RunRoute.self)
        }
    }

    private func header(_ r: RunActivity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                StatusPill(text: RunCopy.typeName(r.type), color: RunColors.type(r.type))
                Text(r.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute()))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(RunFmt.dist(r.distanceKm)).font(.system(size: 64, weight: .bold).monospacedDigit()).minimumScaleFactor(0.5)
                Text(RunFmt.distUnit).font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(RunCopy.source(r.source)).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private func metrics(_ r: RunActivity) -> some View {
        Card {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: 3), alignment: .leading, spacing: 16) {
                RunMetric(label: "Time", value: Durations.clock(r.durationSeconds))
                RunMetric(label: "Avg pace", value: RunFmt.pace(r.secondsPerKm), unit: RunFmt.paceUnit)
                if let e = r.elevationGainM { RunMetric(label: "Elevation gain", value: "\(Int(e.rounded()))", unit: "m") }
                if let hr = r.avgHeartRate, hr > 0 { RunMetric(label: "Avg HR", value: "\(hr)", unit: "bpm", color: RunColors.pink) }
                if let hr = r.maxHeartRate, hr > 0 { RunMetric(label: "Max HR", value: "\(hr)", unit: "bpm") }
                if let c = r.cadenceSpm, c > 0 { RunMetric(label: "Cadence", value: "\(c)", unit: "spm") }
                if let e = r.perceivedEffort, e > 0 { RunMetric(label: "Effort", value: "\(e)/10") }
                RunMetric(label: "Training load", value: "\(Int((r.trainingLoad ?? 0).rounded()))")
            }
        }
    }

    private func planLink(_ link: RunPlanLink) -> some View {
        NavigationLink { RunWorkoutView(sessionId: link.sessionId) } label: {
            HStack(spacing: 12) {
                Capsule().fill(RunColors.type(link.type)).frame(width: 5, height: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Planned workout").font(.footnote).foregroundStyle(.secondary)
                    Text(RunCopy.sessionTitle(workout: link.workout, title: link.title)).font(.headline).lineLimit(1)
                    if let f = link.feedback {
                        RunFeedbackBadge(feedback: f)
                        Text(RunCopy.feedbackHint(f, type: link.type)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Splits with relative-speed bars; the fastest split is called out only when one stands out.
struct RunSplitsCard: View {
    let splits: [RunSplitDTO]

    var body: some View {
        let paces = splits.map { $0.distanceKm > 0 ? $0.durationSeconds / $0.distanceKm : 0 }
        let fastestPace = paces.filter { $0 > 0 }.min() ?? 0
        let slowest = paces.max() ?? 0
        let fastest: Double? = splits.count > 1 && fastestPace < slowest ? fastestPace : nil
        let fastestIndex = fastest.flatMap { f in paces.firstIndex(of: f) }
        let hasHr = splits.contains { ($0.avgHeartRate ?? 0) > 0 }
        let hasEle = splits.contains { ($0.elevationGainM ?? 0) != 0 }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Splits")
            Card {
                HStack {
                    Text(RunFmt.distUnit).frame(width: 34, alignment: .leading)
                    Text("Pace")
                    Spacer()
                    if hasEle { Text("m").frame(width: 44, alignment: .trailing) }
                    if hasHr { Image(systemName: "heart.fill").frame(width: 44, alignment: .trailing).accessibilityLabel("Heart rate") }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(splits.enumerated()), id: \.offset) { i, s in
                    let pace = paces[i]
                    let isFastest = fastestIndex == i
                    let width: Double = fastest == nil ? 1 : (0.35 + 0.65 * ((slowest - pace) / max(slowest - (fastest ?? 0), 1)))
                    Divider()
                    HStack(spacing: 8) {
                        Text(s.distanceKm < 0.95 ? String(format: "%.2f", RunFmt.toUnit(s.distanceKm)) : "\(s.index)")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 6).fill(isFastest ? RunColors.green.opacity(0.25) : Theme.run.opacity(0.15))
                                    .frame(width: g.size.width * CGFloat(min(max(width, 0.1), 1)))
                                HStack(spacing: 6) {
                                    Text(RunFmt.pace(pace)).font(.subheadline.weight(.semibold).monospacedDigit())
                                    if isFastest { Text("FASTEST").font(.caption2.weight(.bold)) }
                                }
                                .foregroundStyle(isFastest ? RunColors.green : .primary)
                                .padding(.leading, 8)
                            }
                        }
                        .frame(height: 26)
                        if hasEle {
                            Text((s.elevationGainM ?? 0) != 0 ? "+\(Int((s.elevationGainM ?? 0).rounded()))" : "–")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        }
                        if hasHr {
                            Text(s.avgHeartRate.map { "\($0)" } ?? "–").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}

/// Pace over distance (from GPS, else one point per split; faster plots higher) and elevation.
struct RunPaceCharts: View {
    let run: RunActivity
    let points: [RunTrackPoint]

    private struct Pt: Identifiable { let id: Int; let x: Double; let y: Double }

    var body: some View {
        let pace = paceData()
        let ele = points.count > 10 ? RunTrack.elevationSeries(points).enumerated().map { Pt(id: $0.offset, x: RunFmt.toUnit($0.element.km), y: $0.element.ele) } : []
        VStack(alignment: .leading, spacing: 18) {
            if pace.count >= 2 {
                let slowest = pace.map(\.y).max() ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Pace")
                    Card {
                        Chart(pace) { p in
                            AreaMark(x: .value("Distance", p.x), yStart: .value("Slowest", slowest), yEnd: .value("Pace", p.y))
                                .foregroundStyle(LinearGradient(colors: [Theme.run.opacity(0.35), Theme.run.opacity(0)], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Distance", p.x), y: .value("Pace", p.y))
                                .foregroundStyle(Theme.run)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                                .interpolationMethod(.monotone)
                        }
                        .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                        .chartYAxis {
                            AxisMarks(position: .leading) { v in
                                AxisGridLine()
                                AxisValueLabel { if let s = v.as(Double.self) { Text(RunFmt.pace(s)) } }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { v in
                                AxisValueLabel { if let d = v.as(Double.self) { Text("\(Units.trim(d, 1)) \(RunFmt.distUnit)") } }
                            }
                        }
                        .frame(height: 170)
                    }
                }
            }
            if ele.count >= 2 {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Elevation")
                    Card {
                        let lo = (ele.map(\.y).min() ?? 0) - 5
                        let hi = (ele.map(\.y).max() ?? 0) + 5
                        Chart(ele) { p in
                            AreaMark(x: .value("Distance", p.x), yStart: .value("Base", lo), yEnd: .value("Elevation", p.y))
                                .foregroundStyle(RunColors.green.opacity(0.2))
                            LineMark(x: .value("Distance", p.x), y: .value("Elevation", p.y))
                                .foregroundStyle(RunColors.green)
                        }
                        .chartYScale(domain: lo...hi)
                        .chartXAxis {
                            AxisMarks { v in
                                AxisValueLabel { if let d = v.as(Double.self) { Text("\(Units.trim(d, 1))") } }
                            }
                        }
                        .frame(height: 110)
                    }
                }
            }
        }
    }

    private func paceData() -> [Pt] {
        let factor = RunFmt.imperial ? 1 / RunFmt.kmPerMile : 1
        if points.count > 10 {
            // y stays in s/km: the axis labels format it into the user's unit.
            return RunTrack.paceSeries(points).enumerated().map { Pt(id: $0.offset, x: $0.element.km * factor, y: $0.element.pace) }
        }
        var out: [Pt] = []
        var x = 0.0
        for (i, s) in run.splitList.enumerated() where s.distanceKm > 0 {
            x += s.distanceKm * factor
            out.append(Pt(id: i, x: x, y: s.durationSeconds / s.distanceKm))
        }
        return out
    }
}
