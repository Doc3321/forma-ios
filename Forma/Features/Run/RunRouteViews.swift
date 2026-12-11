import MapKit
import SwiftUI

/// Saved routes (GET /api/routes): drawn in the builder or saved from a run.
struct RunRoutesView: View {
    @State private var routes = Resource<[RunRouteSummary]>("/api/routes")
    @State private var building = false

    var body: some View {
        List {
            if let list = routes.value {
                if list.isEmpty {
                    EmptyState(symbol: "map", title: "No routes yet", detail: "Draw one with the builder, or save a run as a route from its menu.")
                }
                ForEach(list) { r in
                    NavigationLink { RunRouteDetailView(routeId: r.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.name).font(.headline)
                            HStack(spacing: 8) {
                                Text("\(RunFmt.dist(r.distanceKm)) \(RunFmt.distUnit)")
                                if let e = r.elevationGainM { Text("\(Int(e.rounded())) m climb") }
                                if r.sourceRunId != nil { Text("From a run") }
                            }
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if let e = routes.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Routes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { building = true } label: { Image(systemName: "plus") }.accessibilityLabel("New route")
            }
        }
        .live(routes, every: 300)
        .sheet(isPresented: $building) { RunRouteBuilderView() }
    }
}

/// One route: map, GPX and FIT course files for watches, and course-aware race pacing.
struct RunRouteDetailView: View {
    let routeId: String
    @State private var route: Resource<RunRoute>
    @State private var share: RunShareFile?
    @State private var busy = false
    @State private var targetText = ""
    @State private var pacing: RunPacingPlan?
    @State private var error: String?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(routeId: String) {
        self.routeId = routeId
        _route = State(initialValue: Resource<RunRoute>("/api/routes/\(routeId)"))
    }

    var body: some View {
        ScrollView {
            if let r = route.value {
                VStack(alignment: .leading, spacing: 18) {
                    if r.points.count > 1 { RunRouteMap(points: r.points, height: 260, paceColored: false) }
                    Card {
                        HStack {
                            RunMetric(label: "Distance", value: RunFmt.dist(r.distanceKm), unit: RunFmt.distUnit)
                            if let e = r.elevationGainM { RunMetric(label: "Climb", value: "\(Int(e.rounded()))", unit: "m") }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Send to your watch")
                        HStack(spacing: 10) {
                            Button { Task { await download("/api/routes/\(routeId)/gpx", "\(r.name).gpx") } } label: {
                                Label("GPX", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                            Button { Task { await download("/api/routes/\(routeId)/course.fit", "\(r.name).fit") } } label: {
                                Label("FIT course", systemImage: "applewatch").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                        .disabled(busy)
                        Text("Open the FIT course in Garmin Connect, or copy it to your watch's NewFiles folder. GPX works with most apps.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Race pacing")
                        Card {
                            HStack {
                                TextField("Target time (h:mm:ss)", text: $targetText).keyboardType(.numbersAndPunctuation)
                                Button("Plan") { Task { await plan() } }.buttonStyle(.glass).disabled(RunFmt.parseDuration(targetText) == nil)
                            }
                            if let p = pacing {
                                Text("Even effort: \(p.flatPace) on the flat").font(.subheadline.weight(.semibold))
                                ForEach(p.splits) { s in
                                    HStack {
                                        Text("\(s.km)").frame(width: 28, alignment: .leading).foregroundStyle(.secondary)
                                        Text("\(s.gradePercent >= 0 ? "+" : "")\(s.gradePercent, specifier: "%.1f")%").foregroundStyle(.secondary)
                                        Spacer()
                                        Text(s.pace).fontWeight(.semibold)
                                        Text(Durations.clock(s.seconds)).foregroundStyle(.secondary).frame(minWidth: 60, alignment: .trailing)
                                    }
                                    .font(.footnote.monospacedDigit())
                                }
                                if !p.note.isEmpty { Text(p.note).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    if let error { ErrorBanner(text: error) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            } else if let e = route.error {
                ErrorBanner(text: e).padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(route.value?.name ?? "Route")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel("Delete route")
            }
        }
        .live(route, every: 600)
        .runShareSheet($share)
        .confirmationDialog("Delete this route?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await Toaster.shared.run("Route deleted") { try await API.shared.delete("/api/routes/\(routeId)") }
                    dismiss()
                }
            }
        }
    }

    private func download(_ path: String, _ name: String) async {
        busy = true
        defer { busy = false }
        do { share = RunShareFile(url: try await RunFiles.download(path, fileName: name)) } catch { self.error = error.localizedDescription }
    }

    private func plan() async {
        guard let t = RunFmt.parseDuration(targetText) else { return }
        do {
            pacing = try await API.shared.post("/api/routes/\(routeId)/pacing", RunPacingPayload(targetSeconds: t), as: RunPacingPlan.self)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

/// Tap the map to add waypoints; legs follow paths and roads when snapping is on (and the server has a router).
struct RunRouteBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var waypoints: [CLLocationCoordinate2D] = []
    @State private var snap = true
    @State private var name = ""
    @State private var saving = false
    @State private var error: String?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    private var distanceKm: Double {
        guard waypoints.count > 1 else { return 0 }
        return (1..<waypoints.count).reduce(0) { $0 + RunTrack.haversineM(waypoints[$1 - 1].latitude, waypoints[$1 - 1].longitude, waypoints[$1].latitude, waypoints[$1].longitude) } / 1000
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MapReader { proxy in
                    Map(position: $camera) {
                        if waypoints.count > 1 {
                            MapPolyline(coordinates: waypoints).stroke(Theme.run, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                        ForEach(Array(waypoints.enumerated()), id: \.offset) { i, c in
                            Annotation("", coordinate: c, anchor: .center) {
                                Circle().fill(i == 0 ? RunColors.green : Theme.run).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                        }
                        UserAnnotation()
                    }
                    .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                    .onTapGesture { p in
                        if let c = proxy.convert(p, from: .local), waypoints.count < 100 {
                            waypoints.append(c)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    }
                }
                VStack(spacing: 10) {
                    HStack {
                        Text("\(RunFmt.dist(distanceKm)) \(RunFmt.distUnit)").font(.title2.weight(.bold).monospacedDigit())
                        Text("· \(waypoints.count) points").foregroundStyle(.secondary)
                        Spacer()
                        Button { if !waypoints.isEmpty { waypoints.removeLast() } } label: { Image(systemName: "arrow.uturn.backward") }
                            .buttonStyle(.glass).disabled(waypoints.isEmpty).accessibilityLabel("Undo point")
                        Button { waypoints.removeAll() } label: { Image(systemName: "trash") }
                            .buttonStyle(.glass).disabled(waypoints.isEmpty).accessibilityLabel("Clear")
                    }
                    Toggle("Follow roads and paths", isOn: $snap)
                    TextField("Route name", text: $name).textFieldStyle(.roundedBorder)
                    if let error { ErrorBanner(text: error) }
                }
                .padding(16)
            }
            .navigationTitle("New route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(saving || waypoints.count < 2 || name.trimmed.isEmpty)
                }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            _ = try await API.shared.post("/api/routes", RunCreateRoutePayload(name: String(name.trimmed.prefix(120)),
                waypoints: waypoints.map { [$0.latitude, $0.longitude] }, snap: snap), as: RunRoute.self)
            Toaster.shared.show("Route saved")
            Refresh.shared.bump()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
