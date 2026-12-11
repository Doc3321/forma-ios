import SwiftUI

/// Segments I made or have efforts on (GET /api/segments).
struct RunSegmentsView: View {
    @State private var segments = Resource<[RunSegmentSummary]>("/api/segments")

    var body: some View {
        List {
            if let list = segments.value {
                if list.isEmpty {
                    EmptyState(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: "No segments yet",
                               detail: "Open a run with a GPS track and choose Create segment to time yourself on a favourite stretch.")
                }
                ForEach(list) { s in
                    NavigationLink { RunSegmentDetailView(segmentId: s.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.name).font(.headline)
                            HStack(spacing: 8) {
                                Text("\(RunFmt.dist(s.distanceKm)) \(RunFmt.distUnit)")
                                if let g = s.avgGradePercent { Text("\(g, specifier: "%.1f")%") }
                                Text("\(s.myEfforts) effort\(s.myEfforts == 1 ? "" : "s")")
                                if let b = s.myBestSeconds { Text("Best \(Durations.clock(b))").fontWeight(.semibold) }
                            }
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if let e = segments.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Segments")
        .live(segments, every: 120)
    }
}

/// One segment: map, my efforts, friends leaderboard and the Local Legend (most efforts in 90 days).
struct RunSegmentDetailView: View {
    let segmentId: String
    @State private var detail: Resource<RunSegmentDetail>
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(segmentId: String) {
        self.segmentId = segmentId
        _detail = State(initialValue: Resource<RunSegmentDetail>("/api/segments/\(segmentId)"))
    }

    var body: some View {
        ScrollView {
            if let d = detail.value {
                content(d)
            } else if let e = detail.error {
                ErrorBanner(text: e).padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(detail.value?.segment.name ?? "Segment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let d = detail.value, d.segment.isMine {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { newName = d.segment.name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete segment", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
        }
        .live(detail, every: 120)
        .alert("Rename segment", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                Task { await Toaster.shared.run("Renamed") { try await API.shared.put("/api/segments/\(segmentId)", RunNamePayload(name: String(newName.trimmed.prefix(120)))) } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this segment for everyone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await Toaster.shared.run("Segment deleted") { try await API.shared.delete("/api/segments/\(segmentId)") }
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder private func content(_ d: RunSegmentDetail) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if d.points.count > 1 { RunRouteMap(points: d.points, height: 220, paceColored: false) }
            Card {
                HStack {
                    RunMetric(label: "Distance", value: RunFmt.dist(d.segment.distanceKm), unit: RunFmt.distUnit)
                    if let e = d.segment.elevationGainM { RunMetric(label: "Climb", value: "\(Int(e.rounded()))", unit: "m") }
                    if let g = d.segment.avgGradePercent { RunMetric(label: "Avg grade", value: String(format: "%.1f", g), unit: "%") }
                }
            }
            if let legend = d.localLegend {
                Card(tint: Color(light: 0xff9f0a, dark: 0xffb340)) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(legend.isMe ? "You're the Local Legend" : "Local Legend: \(legend.displayName)").font(.headline)
                            Text("\(legend.efforts) efforts in the last \(d.legendWindowDays) days").font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "crown.fill").foregroundStyle(Color(light: 0xff9f0a, dark: 0xffb340)) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Friends leaderboard")
                Card {
                    if d.leaderboard.isEmpty {
                        Text("No efforts yet. Friends who share their running with you appear here.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(d.leaderboard) { row in
                        HStack {
                            Text("\(row.rank)").font(.subheadline.weight(.bold).monospacedDigit()).frame(width: 28, alignment: .leading)
                            Text(row.isMe ? "You" : row.displayName).font(.subheadline.weight(row.isMe ? .bold : .regular)).lineLimit(1)
                            Spacer()
                            Text(row.achievedAt.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
                            Text(Durations.clock(row.seconds)).font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                        .foregroundStyle(row.isMe ? Theme.run : .primary)
                    }
                    Text("Only you and friends who share running. Strava imports are never shown to others.").font(.caption).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "My efforts", count: d.myEfforts.count)
                Card {
                    if d.myEfforts.isEmpty { Text("Run this stretch to get your first time.").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(d.myEfforts) { e in
                        NavigationLink { RunDetailView(runId: e.runId) } label: {
                            HStack {
                                if e.rank == 1 { Image(systemName: "trophy.fill").foregroundStyle(Color(light: 0xff9f0a, dark: 0xffb340)) }
                                Text(e.startedAt.formatted(.dateTime.day().month(.abbreviated).year())).font(.subheadline)
                                Spacer()
                                Text("\(RunFmt.pace(e.elapsedSeconds / max(d.segment.distanceKm, 0.001))) \(RunFmt.paceUnit)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                                Text(Durations.clock(e.elapsedSeconds)).font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }
}
