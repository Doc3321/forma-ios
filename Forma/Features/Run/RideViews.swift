import Charts
import MapKit
import SwiftUI

// MARK: - Ride home (web: app/(app)/ride/page.tsx)

/// Rides: this week, the one primary action (record), history with delete.
struct RideHomeView: View {
    @State private var rides = Resource<[RideActivity]>("/api/rides/?page=1&pageSize=30")
    @State private var weeks = Resource<[RideWeek]>("/api/rides/weekly?weeks=8")
    @State private var recorder = RunRecorder.ride
    @State private var recording = false
    @State private var toDelete: RideActivity?

    var body: some View {
        List {
            Section {
                weekCard
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            if recorder.isActive {
                Section {
                    Button { recording = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: recorder.rec?.status == .running ? "record.circle" : "pause.circle.fill")
                                .font(.title2).foregroundStyle(recorder.rec?.status == .running ? Theme.urgent : Theme.waiting)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recorder.rec?.status == .finished ? "Ride waiting to be saved" : "Ride in progress").font(.headline)
                                Text("\(Units.distance((recorder.rec?.distanceKm ?? 0) * 1000)) · \(Durations.clock(recorder.elapsed))")
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Section("Rides") {
                if let list = rides.value {
                    if list.isEmpty {
                        ContentUnavailableView {
                            Label("No rides yet", systemImage: "bicycle")
                        } description: {
                            Text("Record one or log a ride you already did.")
                        } actions: {
                            NavigationLink { RideLogView() } label: { Text("Log a ride") }.buttonStyle(.glass)
                        }
                    } else {
                        ForEach(list) { r in
                            NavigationLink { RideDetailView(ride: r) } label: { RideRow(ride: r) }
                                .swipeActions {
                                    Button(role: .destructive) { toDelete = r } label: { Label("Delete", systemImage: "trash") }
                                }
                                .contextMenu {
                                    Button(role: .destructive) { toDelete = r } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                } else if let e = rides.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Ride")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { RideLogView() } label: { Label("Log a ride", systemImage: "square.and.pencil") }
            }
        }
        .live(every: 30) {
            await rides.load()
            await weeks.load()
        }
        .fullScreenCover(isPresented: $recording) { RideRecordView() }
        .confirmationDialog("Delete this ride? This can't be undone.", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let r = toDelete { Task { await Toaster.shared.run("Ride deleted") { try await API.shared.delete("/api/rides/\(r.id)") } } }
            }
        }
    }

    private var weekCard: some View {
        let list = weeks.value ?? []
        let monday = RunHomeView.mondayString()
        let current = list.last.flatMap { $0.weekStart >= monday ? $0 : nil }
        let maxKm = max(1, list.map(\.distanceKm).max() ?? 1)
        return VStack(alignment: .leading, spacing: 16) {
            Text("Outdoor rides and indoor trainer sessions.").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This week").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(RunFmt.dist(current?.distanceKm ?? 0, 1)).font(.system(size: 44, weight: .bold).monospacedDigit())
                        Text(RunFmt.distUnit).font(.headline).foregroundStyle(.secondary)
                    }
                    Text("\(current?.rides ?? 0) rides · \(Durations.clock(current?.durationSeconds ?? 0))")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(list) { w in
                        Capsule().fill(Theme.ride.opacity(w.id == list.last?.id ? 1 : 0.3))
                            .frame(width: 10, height: max(8, 56 * CGFloat(w.distanceKm / maxKm)))
                    }
                }
                .frame(height: 56, alignment: .bottom)
                .accessibilityHidden(true)
            }
            Button { recording = true } label: {
                Label("Record a ride", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.glassProminent).tint(Theme.ride)
            .accessibilityIdentifier("ride.record")
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

private struct RideRow: View {
    let ride: RideActivity

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ride.indoor ? "house.fill" : "bicycle").foregroundStyle(Theme.ride)
                .frame(width: 40, height: 40).background(Theme.ride.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(ride.distanceKm > 0 ? "\(RunFmt.dist(ride.distanceKm, 1)) \(RunFmt.distUnit)" : (ride.indoor ? "Indoor" : ""))
                        .font(.headline.monospacedDigit())
                    Text("· \(Durations.clock(ride.durationSeconds))").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    if let s = ride.source, !s.isEmpty { StatusPill(text: s.capitalized) }
                }
                Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    @MainActor private var detail: String {
        var parts = [ride.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))]
        if ride.avgSpeedKmh > 0 { parts.append("\(RunFmt.speed(kmh: ride.avgSpeedKmh)) \(RunFmt.speedUnit)") }
        if let e = ride.elevationGainM, e > 0 { parts.append("↑\(Int(e.rounded())) m") }
        return parts.joined(separator: " · ")
    }
}

/// Ride detail: stats and the recorded route (GET /api/rides/{id} carries the track).
private struct RideDetailView: View {
    let ride: RideActivity
    @State private var full: Resource<RideActivity>

    init(ride: RideActivity) {
        self.ride = ride
        _full = State(initialValue: Resource<RideActivity>("/api/rides/\(ride.id)"))
    }

    var body: some View {
        let r = full.value ?? ride
        let points = RunTrack.parse(r.trackJson)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(RunFmt.dist(r.distanceKm, 1)).font(.system(size: 64, weight: .bold).monospacedDigit())
                    Text(RunFmt.distUnit).font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Card {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3), alignment: .leading, spacing: 16) {
                        RunMetric(label: "Time", value: Durations.clock(r.durationSeconds))
                        RunMetric(label: "Avg speed", value: RunFmt.speed(kmh: r.avgSpeedKmh), unit: RunFmt.speedUnit, color: Theme.ride)
                        if let m = r.maxSpeedKmh { RunMetric(label: "Max speed", value: RunFmt.speed(kmh: m), unit: RunFmt.speedUnit) }
                        if let e = r.elevationGainM { RunMetric(label: "Elevation gain", value: "\(Int(e.rounded()))", unit: "m") }
                        if let hr = r.avgHeartRate { RunMetric(label: "Avg HR", value: "\(hr)", unit: "bpm", color: RunColors.pink) }
                        if let e = r.perceivedEffort { RunMetric(label: "Effort", value: "\(e)/10") }
                    }
                }
                if points.count > 1 { RunRouteMap(points: points, height: 260, tint: Theme.ride, paceColored: false) }
                if let n = r.notes, !n.isEmpty { Card { Text(n) } }
                if let u = r.externalUrl, let url = URL(string: u) {
                    Link(destination: url) { Label("Open in Strava", systemImage: "arrow.up.right.square") }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(r.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
        .navigationBarTitleDisplayMode(.inline)
        .task { await full.load() }
    }
}

// MARK: - Log a ride (web: app/(app)/ride/log/page.tsx)

struct RideLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var indoor = false
    @State private var startedAt = Date()
    @State private var distance = ""
    @State private var minutes = ""
    @State private var elevation = ""
    @State private var hr = ""
    @State private var effort: Int?
    @State private var notes = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Picker("Where", selection: $indoor) {
                    Text("Outdoor").tag(false)
                    Text("Indoor").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Distance (\(RunFmt.distUnit))").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0", text: $distance).keyboardType(.decimalPad)
                            .font(.system(size: 34, weight: .bold).monospacedDigit()).foregroundStyle(Theme.ride)
                    }
                    Divider().padding(.horizontal, 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Duration (min)").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0", text: $minutes).keyboardType(.numberPad)
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                    }
                }
                if let s = avgSpeed {
                    LabeledContent("Avg speed") { Text("\(String(format: "%.1f", s)) \(RunFmt.speedUnit)").monospacedDigit() }
                }
                DatePicker("When", selection: $startedAt, in: ...Date().addingTimeInterval(3600))
            }
            Section("More details") {
                LabeledContent("Elevation gain (m)") {
                    TextField("–", text: $elevation).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Avg heart rate") {
                    TextField("–", text: $hr).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Effort (1–10)")
                    RunEffortPicker(value: $effort, tint: Theme.ride)
                }
                .padding(.vertical, 4)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6)
            }
            if let error { Section { ErrorBanner(text: error) } }
            Section {
                Button { Task { await save() } } label: {
                    Text("Save").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent).tint(Theme.ride)
                .disabled(busy)
            }
            .listRowBackground(Color.clear)
        }
        .navigationTitle("Log a ride")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy) }
        }
    }

    /// In the user's speed unit.
    private var avgSpeed: Double? {
        guard let d = RunFmt.number(distance), d > 0, let m = RunFmt.number(minutes), m > 0 else { return nil }
        return d / (m / 60)
    }

    private func save() async {
        let km = RunFmt.number(distance).map { RunFmt.fromUnit($0) } ?? 0
        let secs = Int(((RunFmt.number(minutes) ?? 0) * 60).rounded())
        if secs <= 0 || (!indoor && km <= 0) { error = "Enter a distance or a duration."; return }
        error = nil
        let payload = RideSavePayload(
            id: nil, startedAt: startedAt, distanceKm: max(km, 0), durationSeconds: secs,
            elevationGainM: RunFmt.number(elevation), avgHeartRate: RunFmt.number(hr).map { Int($0.rounded()) },
            maxSpeedKmh: nil, indoor: indoor, perceivedEffort: effort,
            notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(2000)), track: nil)
        busy = true
        defer { busy = false }
        do {
            try await API.shared.post("/api/rides/", payload)
            await HealthSync.shared.saveWorkout(.cycling, start: startedAt, end: startedAt.addingTimeInterval(Double(secs)),
                                                distanceMeters: km > 0 ? km * 1000 : nil)
            Toaster.shared.show("Ride saved")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

// MARK: - Record a ride (web: app/(app)/ride/record/page.tsx)

/// GPS ride recorder: time, distance, speed and max speed, one control; keeps recording with the screen locked.
struct RideRecordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var recorder = RunRecorder.ride
    @State private var showMap = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: recorder.isActive ? "chevron.down" : "xmark").font(.headline).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass).accessibilityLabel(recorder.isActive ? "Minimize" : "Close")
                    Spacer()
                    RunGpsPill(gps: recorder.gps, accuracy: recorder.rec == nil ? recorder.accuracy : nil)
                    Spacer()
                    RunVoiceButton(recorder: recorder)
                }
                Text(hint).font(.footnote).foregroundStyle(recorder.gps == .denied ? Theme.urgent : .secondary).multilineTextAlignment(.center)
                if showMap { RunLiveMap(points: recorder.rec?.points ?? [], tint: Theme.ride).frame(height: 180).clipShape(.rect(cornerRadius: 22, style: .continuous)) }
                Spacer(minLength: 0)
                numbers
                Spacer(minLength: 0)
                if let error { ErrorBanner(text: error) }
                controls
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        }
        .preferredColorScheme(.dark)
        .onAppear { recorder.warmUp() }
        .onDisappear { recorder.coolDown() }
        .confirmationDialog("Discard this ride? It won't be saved.", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                recorder.discard()
                dismiss()
            }
        }
    }

    private var hint: String {
        switch recorder.gps {
        case .denied: "Location access is off. Allow it in Settings to record with GPS, or log the ride manually."
        case .acquiring: "Waiting for GPS…"
        default: "Keeps recording with the screen locked."
        }
    }

    private var numbers: some View {
        let rec = recorder.rec
        let status = rec?.status
        let elapsed = recorder.elapsed
        let km = rec?.distanceKm ?? 0
        let avg = elapsed > 0 ? km / (elapsed / 3600) : 0
        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(status == .paused ? "Paused" : "Time").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(Durations.clock(elapsed)).font(.system(size: 76, weight: .bold).monospacedDigit()).foregroundStyle(RunColors.yellow)
                    .minimumScaleFactor(0.5).lineLimit(1)
            }
            Divider().overlay(Color.white.opacity(0.15))
            VStack(spacing: 4) {
                Text("Distance").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(RunFmt.dist(km)).font(.system(size: 76, weight: .bold).monospacedDigit()).foregroundStyle(Theme.ride)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(RunFmt.distUnit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            Divider().overlay(Color.white.opacity(0.15))
            HStack {
                stat(status == .running ? "Speed" : "Avg speed", RunFmt.speed(kmh: status == .running ? (rec?.currentSpeedKmh ?? 0) : avg))
                Divider().frame(height: 60).overlay(Color.white.opacity(0.15))
                stat("Max speed", RunFmt.speed(kmh: rec?.maxSpeedKmh ?? 0))
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 44, weight: .bold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1)
            Text(RunFmt.speedUnit).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var controls: some View {
        switch recorder.rec?.status {
        case .none:
            VStack(spacing: 8) {
                Button {
                    recorder.steps = []
                    recorder.start(sessionId: nil)
                    recorder.speak("Go!")
                } label: {
                    Image(systemName: "play.fill").font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 112, height: 112)
                        .background(Theme.ride, in: .circle)
                        .shadow(color: Theme.ride.opacity(0.45), radius: 25)
                }
                .buttonStyle(.plain)
                .disabled(recorder.gps == .denied)
                .opacity(recorder.gps == .denied ? 0.3 : 1)
                .accessibilityLabel("Start")
                .accessibilityIdentifier("ride.record.start")
                Text("Start").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ride)
            }
        case .some(.finished):
            VStack(spacing: 10) {
                if let pts = recorder.rec?.points, pts.count > 1, !showMap {
                    RunRouteMap(points: pts, height: 160, tint: Theme.ride, paceColored: false)
                }
                Button { Task { await save() } } label: {
                    Group { if saving { ProgressView() } else { Text("Save ride") } }.font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent).tint(Theme.ride)
                .disabled(saving)
                Button(role: .destructive) { confirmDiscard = true } label: { Text("Discard").frame(maxWidth: .infinity, minHeight: 32) }
                    .buttonStyle(.glass)
            }
        case .some(let status):
            HStack(alignment: .top, spacing: 28) {
                roundButton(showMap ? "map.fill" : "map", "Map", .white, 64, solid: false) { withAnimation { showMap.toggle() } }
                if status == .paused {
                    roundButton("stop.fill", "Finish", Theme.urgent, 80, solid: false) {
                        if (recorder.rec?.distanceKm ?? 0) < 0.01 && (recorder.rec?.accumulated ?? 0) < 60 { confirmDiscard = true } else { recorder.finish() }
                    }
                    roundButton("play.fill", "Resume", RunColors.green, 96, solid: true) { recorder.resume() }
                } else {
                    roundButton("pause.fill", "Pause", RunColors.yellow, 96, solid: true) { recorder.pause() }
                }
            }
        }
    }

    private func roundButton(_ symbol: String, _ label: String, _ color: Color, _ size: CGFloat, solid: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(solid ? Color.black : color)
                    .frame(width: size, height: size)
                    .background(solid ? color : color.opacity(0.22), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(color)
        }
    }

    private func save() async {
        guard let rec = recorder.rec else { return }
        error = nil
        let secs = max(Int(rec.accumulated.rounded()), 1)
        let km = (rec.distanceKm * 100).rounded() / 100
        if km <= 0 { error = "No distance recorded. Log the ride manually instead."; return }
        let payload = RideSavePayload(
            id: rec.id, startedAt: rec.startedAt, distanceKm: km, durationSeconds: secs,
            elevationGainM: rec.elevationGainM > 0 ? rec.elevationGainM.rounded() : nil, avgHeartRate: nil,
            maxSpeedKmh: rec.maxSpeedKmh > 0 ? min((rec.maxSpeedKmh * 10).rounded() / 10, 150) : nil,
            indoor: false, perceivedEffort: nil, notes: nil, track: rec.trackPayload)
        saving = true
        defer { saving = false }
        do {
            try await API.shared.post("/api/rides/", payload)
            await HealthSync.shared.saveWorkout(.cycling, start: rec.startedAt, end: rec.finishedAt ?? Date(), distanceMeters: rec.distanceKm * 1000)
            Toaster.shared.show("Ride saved")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
            recorder.discard()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
