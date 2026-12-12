import MapKit
import SwiftUI

/// Live GPS run recording (web: app/(app)/run/record/page.tsx). Ready → 3-2-1 → live (time, distance, current and
/// average pace, splits, guided workout steps with voice cues) → pause / resume / finish → summary and save to
/// POST /api/runs/ plus Apple Health. Recording continues with the screen locked and survives leaving this screen.
struct RunRecordView: View {
    let sessionId: String?

    @Environment(\.dismiss) private var dismiss
    @State private var recorder = RunRecorder.run
    @State private var session: RunSessionDetail?
    @State private var countdown: Int?
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var showMap = false
    @State private var shareLive = false

    private var effectiveSessionId: String? { recorder.rec?.sessionId ?? (recorder.rec == nil ? sessionId : nil) }
    private var title: String {
        if let s = session?.session { return RunCopy.sessionTitle(workout: s.workout, title: s.title) }
        return "Open run"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let c = countdown {
                Text(c > 0 ? "\(c)" : "")
                    .font(.system(size: 140, weight: .bold).monospacedDigit())
                    .foregroundStyle(RunColors.green)
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityLabel("\(c)")
            } else if let rec = recorder.rec {
                if rec.status == .finished {
                    RunRecordSummary(recorder: recorder, defaultType: session?.session.type ?? "Easy") { dismiss() }
                } else {
                    live(rec)
                }
            } else {
                ready
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { recorder.warmUp() }
        .onDisappear { recorder.coolDown() }
        .task(id: effectiveSessionId) { await loadSession() }
        .confirmationDialog("Finish and save this run?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Finish") { recorder.finish() }
        }
        .confirmationDialog("Discard this run? It won't be saved.", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                recorder.discard()
                dismiss()
            }
        }
    }

    // MARK: ready

    private var ready: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                    .buttonStyle(.glass).accessibilityLabel("Close")
                Spacer()
                RunGpsPill(gps: recorder.gps, accuracy: recorder.accuracy)
                Spacer()
                RunVoiceButton(recorder: recorder)
            }
            .padding(.horizontal, 16).padding(.top, 8)
            Spacer()
            VStack(spacing: 22) {
                VStack(spacing: 4) {
                    Text("Ready").font(.subheadline.weight(.semibold)).textCase(.uppercase).foregroundStyle(RunColors.green)
                    Text(title).font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                }
                if let steps = session?.session.stepList, !steps.isEmpty { RunStepBar(steps: steps, height: 56).padding(.horizontal, 16) }
                if recorder.gps == .denied {
                    VStack(spacing: 10) {
                        Text("Location is off for FORMA. Allow location access in Settings to record with GPS, or log the run manually.")
                            .font(.subheadline).foregroundStyle(Theme.urgent).multilineTextAlignment(.center)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Open Settings", destination: url).buttonStyle(.glass)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                Button { begin() } label: {
                    Text("Start").font(.system(size: 28, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 160, height: 160)
                        .background(RunColors.green, in: .circle)
                        .shadow(color: RunColors.green.opacity(0.35), radius: 30)
                }
                .buttonStyle(.plain)
                .disabled(recorder.gps == .denied)
                .opacity(recorder.gps == .denied ? 0.3 : 1)
                .accessibilityIdentifier("run.record.start")
                Toggle(isOn: $shareLive) {
                    Label("Share live location", systemImage: "dot.radiowaves.left.and.right")
                }
                .tint(RunColors.green)
                .padding(.horizontal, 32)
                Text("Keeps recording with the screen locked. Voice cues tell you each split and step.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 32)
            }
            Spacer()
        }
    }

    private func begin() {
        recorder.steps = RunWorkout.flatten(session?.session.stepList ?? []).map(\.step)
        recorder.speak(session != nil ? "Starting \(title)." : "Go!")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            for n in stride(from: 3, through: 1, by: -1) {
                withAnimation { countdown = n }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                try? await Task.sleep(for: .milliseconds(900))
            }
            countdown = nil
            recorder.start(sessionId: session?.session.id ?? sessionId)
            if shareLive { await recorder.startLiveShare() }
        }
    }

    // MARK: live

    private func live(_ rec: RunRecording) -> some View {
        let paused = rec.status == .paused
        let state = recorder.stepState()
        return VStack(spacing: 14) {
            HStack(spacing: 10) {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.headline).frame(width: 44, height: 44) }
                    .buttonStyle(.glass).accessibilityLabel("Minimize")
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                RunGpsPill(gps: recorder.gps, accuracy: nil)
                RunVoiceButton(recorder: recorder)
            }
            if let s = state { stepCard(s) }
            liveShareRow
            if showMap {
                RunLiveMap(points: rec.points).frame(height: 180).clipShape(.rect(cornerRadius: 22, style: .continuous))
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text(paused ? "Paused" : "Time").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(Durations.clock(recorder.elapsed))
                    .font(.system(size: 76, weight: .bold).monospacedDigit())
                    .foregroundStyle(RunColors.yellow)
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .opacity(paused ? 0.6 : 1)
                    .animation(paused ? .easeInOut(duration: 0.8).repeatForever() : .default, value: paused)
            }
            Divider().overlay(Color.white.opacity(0.15))
            VStack(spacing: 4) {
                Text("Distance").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(RunFmt.dist(rec.distanceKm)).font(.system(size: 76, weight: .bold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1)
                    Text(RunFmt.distUnit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            Divider().overlay(Color.white.opacity(0.15))
            HStack {
                liveStat("Pace", RunFmt.pace(recorder.currentPace), RunFmt.paceUnit, RunColors.cyan)
                Divider().frame(height: 60).overlay(Color.white.opacity(0.15))
                liveStat("Avg pace", RunFmt.pace(recorder.averagePace), RunFmt.paceUnit, .white)
            }
            if let last = rec.splits.last {
                Text("Splits \(rec.splits.count) · \(RunFmt.mmss(last.durationSeconds / max(last.distanceKm / recorder.splitKm, 0.01)))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            controls(paused: paused, rec: rec)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func stepCard(_ s: RunStepState) -> some View {
        Group {
            if let step = s.step {
                let next = s.index + 1 < recorder.steps.count ? recorder.steps[s.index + 1] : nil
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Step \(s.index + 1) of \(recorder.steps.count)")
                        Spacer()
                        if let n = next { Text("Next: \(RunWorkout.title(n)) · \(RunWorkout.amount(n))").lineLimit(1) }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(RunWorkout.title(step)).font(.title2.weight(.bold)).foregroundStyle(RunWorkout.color(step)).lineLimit(1)
                            Text(RunWorkout.target(step)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(remainingText(s)).font(.system(size: 40, weight: .bold).monospacedDigit())
                                if s.byDistance { Text(s.remaining < 1 && !RunFmt.imperial ? "m" : RunFmt.distUnit).font(.headline).foregroundStyle(.secondary) }
                            }
                            Text("left").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    ProgressBar(value: s.progress, total: 1, tint: RunWorkout.color(step)).frame(height: 6)
                    if let f = step.paceFast, let sl = step.paceSlow, f > 0, sl > 0, step.kind != "hill" {
                        RunPaceGauge(pace: recorder.currentPace, fast: f, slow: sl, band: recorder.paceBand)
                    }
                    RunStepBar(steps: recorder.steps, activeIndex: s.index, height: 30)
                }
                .padding(14)
                .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(RunWorkout.color(step), lineWidth: 2))
                .accessibilityElement(children: .combine)
            } else {
                Label("Workout complete — keep going or finish.", systemImage: "flag.checkered")
                    .font(.headline).foregroundStyle(RunColors.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 22, style: .continuous))
            }
        }
    }

    @ViewBuilder private var liveShareRow: some View {
        if let url = recorder.liveURL {
            HStack(spacing: 10) {
                Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(RunColors.green).symbolEffect(.pulse)
                Text("Sharing live").font(.footnote.weight(.semibold))
                Spacer()
                ShareLink(item: url, subject: Text("Follow my run"), message: Text("Follow my run live")) {
                    Label("Link", systemImage: "square.and.arrow.up").font(.footnote.weight(.semibold))
                }
                Button { Task { await recorder.stopLiveShare() } } label: { Text("Stop").font(.footnote.weight(.semibold)) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: .capsule)
        } else if let e = recorder.liveError {
            Text(e).font(.caption).foregroundStyle(Theme.urgent)
        }
    }

    private func remainingText(_ s: RunStepState) -> String {
        if s.byDistance {
            return s.remaining < 1 && !RunFmt.imperial ? "\(Int((s.remaining * 1000).rounded()))" : RunFmt.dist(s.remaining, 2)
        }
        return RunFmt.mmss(s.remaining)
    }

    private func liveStat(_ label: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 44, weight: .bold).monospacedDigit()).foregroundStyle(color).minimumScaleFactor(0.5).lineLimit(1)
            Text(unit).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func controls(paused: Bool, rec: RunRecording) -> some View {
        HStack(alignment: .top, spacing: 28) {
            roundButton(showMap ? "map.fill" : "map", "Map", .white, size: 64, solid: false) { withAnimation { showMap.toggle() } }
            if paused {
                roundButton("stop.fill", "Finish", Theme.urgent, size: 80, solid: false) {
                    if rec.distanceKm < 0.01 { confirmDiscard = true } else { confirmFinish = true }
                }
                roundButton("play.fill", "Resume", RunColors.green, size: 96, solid: true) { recorder.resume() }
            } else {
                roundButton("pause.fill", "Pause", RunColors.yellow, size: 96, solid: true) { recorder.pause() }
                if let st = recorder.stepState(), !st.done, st.step != nil {
                    roundButton("forward.end.fill", "Lap", .white, size: 64, solid: false) { recorder.skipStep() }
                }
            }
        }
    }

    private func roundButton(_ symbol: String, _ label: String, _ color: Color, size: CGFloat, solid: Bool, action: @escaping () -> Void) -> some View {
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

    private func loadSession() async {
        guard let id = effectiveSessionId else { session = nil; return }
        if let d = try? await API.shared.get("/api/coach/sessions/\(id)", as: RunSessionDetail.self) {
            session = d
            // A restored recording keeps guiding the session it started with.
            if recorder.rec != nil && recorder.steps.isEmpty {
                recorder.steps = RunWorkout.flatten(d.session.stepList).map(\.step)
            }
        }
    }
}

// MARK: - Summary

private struct RunRecordSummary: View {
    let recorder: RunRecorder
    let onDone: () -> Void
    @State private var type: String
    @State private var effort: Int?
    @State private var notes = ""
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false

    init(recorder: RunRecorder, defaultType: String, onDone: @escaping () -> Void) {
        self.recorder = recorder
        self.onDone = onDone
        _type = State(initialValue: defaultType)
    }

    var body: some View {
        let rec = recorder.rec
        let elapsed = rec?.accumulated ?? 0
        let distance = rec?.distanceKm ?? 0
        let splits = rec?.splits ?? []
        let paces = splits.map { $0.distanceKm > 0 ? $0.durationSeconds / $0.distanceKm : .infinity }
        let fastest = splits.count > 1 ? paces.min() : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nice run!").font(.headline).foregroundStyle(RunColors.green)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(RunFmt.dist(distance)).font(.system(size: 72, weight: .bold).monospacedDigit()).minimumScaleFactor(0.5)
                        Text(RunFmt.distUnit).font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 16)
                HStack {
                    RunMetric(label: "Time", value: Durations.clock(elapsed), color: RunColors.yellow)
                    RunMetric(label: "Avg pace", value: RunFmt.pace(distance > 0 ? elapsed / distance : nil), unit: RunFmt.paceUnit, color: RunColors.cyan)
                    if let e = rec?.elevationGainM, e > 0 { RunMetric(label: "Elevation", value: "\(Int(e.rounded()))", unit: "m") }
                }
                .padding(16)
                .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 22, style: .continuous))
                if let pts = rec?.points, pts.count > 1 { RunRouteMap(points: pts, height: 220) }
                if !splits.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Splits").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(Array(splits.enumerated()), id: \.offset) { i, s in
                            HStack {
                                Text("\(i + 1)").foregroundStyle(.secondary)
                                Spacer()
                                Text("\(RunFmt.pace(paces[i])) \(RunFmt.paceUnit)").fontWeight(.semibold)
                                    .foregroundStyle(fastest != nil && paces[i] == fastest ? RunColors.green : Color.primary)
                            }
                            .font(.subheadline.monospacedDigit())
                        }
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 22, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Run type").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(RunCopy.types, id: \.self) { t in
                                Button { type = t } label: {
                                    Text(RunCopy.typeName(t)).font(.footnote.weight(.semibold))
                                        .padding(.horizontal, 14).frame(height: 36)
                                        .foregroundStyle(type == t ? Color.white : Color.primary)
                                        .background(type == t ? Theme.run : Color.white.opacity(0.1), in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("How did it feel?").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    RunEffortPicker(value: $effort, tint: Theme.run)
                }
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(2...6)
                    .padding(12)
                    .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
                if let error { ErrorBanner(text: error) }
                Button { Task { await save() } } label: {
                    Group { if saving { ProgressView() } else { Text("Save run") } }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent).tint(RunColors.green)
                .disabled(saving)
                .accessibilityIdentifier("run.record.save")
                Button(role: .destructive) { confirmDiscard = true } label: { Text("Discard").frame(maxWidth: .infinity, minHeight: 32) }
                    .buttonStyle(.glass)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .confirmationDialog("Discard this run? It won't be saved.", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                recorder.discard()
                onDone()
            }
        }
    }

    private func save() async {
        guard let rec = recorder.rec else { return }
        error = nil
        if rec.distanceKm < 0.01 { error = "No distance recorded yet."; return }
        saving = true
        defer { saving = false }
        let payload = RunSavePayload(
            id: rec.id, startedAt: rec.startedAt, type: type,
            distanceKm: (rec.distanceKm * 1000).rounded() / 1000,
            durationSeconds: max(Int(rec.accumulated.rounded()), 1),
            avgHeartRate: nil, maxHeartRate: nil, cadenceSpm: nil,
            elevationGainM: rec.elevationGainM.rounded(),
            perceivedEffort: effort,
            notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(2000)),
            plannedSessionId: rec.sessionId,
            splits: rec.splits.isEmpty ? nil : rec.splits.map {
                RunSplitPayload(distanceKm: $0.distanceKm, durationSeconds: max(Int($0.durationSeconds.rounded()), 1), avgHeartRate: nil, elevationGainM: $0.elevationGainM)
            },
            track: rec.trackPayload, gearId: nil,
            laps: (rec.laps ?? []).isEmpty ? nil : rec.laps)
        do {
            // POST is idempotent on the recording id (a retried save returns 204), so a flaky network can't duplicate it.
            try await API.shared.post("/api/runs/", payload)
            await HealthSync.shared.saveWorkout(.running, start: rec.startedAt, end: rec.finishedAt ?? Date(), distanceMeters: rec.distanceKm * 1000)
            Toaster.shared.show("Run saved")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
            recorder.discard()
            onDone()
        } catch {
            // The recording stays on disk; the user can retry from here or from the Run tab later.
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

// MARK: - Shared recorder pieces

struct RunGpsPill: View {
    let gps: RunGpsStatus
    let accuracy: Double?

    private var label: String {
        switch gps {
        case .good: "GPS ready"
        case .acquiring: "Finding GPS…"
        case .weak: "Weak GPS"
        case .denied: "Location off"
        }
    }

    private var color: Color {
        switch gps {
        case .good: RunColors.green
        case .acquiring: RunColors.yellow
        case .weak, .denied: Theme.urgent
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "location.fill").foregroundStyle(color)
                .symbolEffect(.pulse, isActive: gps == .acquiring)
            Text(label).fontWeight(.semibold)
            if let a = accuracy, gps != .denied { Text("±\(Int(a.rounded())) m").foregroundStyle(.secondary).monospacedDigit() }
        }
        .font(.footnote)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

struct RunVoiceButton: View {
    @Bindable var recorder: RunRecorder

    var body: some View {
        Button { recorder.voice.toggle() } label: {
            Image(systemName: recorder.voice ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.headline).frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Voice cues")
        .accessibilityValue(recorder.voice ? "On" : "Off")
    }
}

/// Live route with the runner's position, following the user.
struct RunLiveMap: View {
    let points: [RunTrackPoint]
    var tint: Color = Theme.run
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        Map(position: $camera) {
            if points.count > 1 {
                MapPolyline(coordinates: points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls { MapUserLocationButton() }
    }
}

/// Where the current pace sits in the step's target range: a bar from slower (left) to faster (right).
struct RunPaceGauge: View {
    let pace: Double?
    let fast: Double
    let slow: Double
    let band: RunPaceBand?

    var body: some View {
        // Window: the range plus half its width (min 15 s) either side.
        let pad = max((slow - fast) / 2, 15)
        let lo = fast - pad, hi = slow + pad
        let pos = pace.map { min(max((hi - $0) / (hi - lo), 0), 1) }
        let color: Color = switch band {
        case .onTarget: RunColors.green
        case .fast: Color(light: 0xff9f0a, dark: 0xff9f0a)
        case .slow: Color(light: 0x0a84ff, dark: 0x409cff)
        case nil: .secondary
        }
        VStack(spacing: 3) {
            GeometryReader { g in
                let w = g.size.width
                let start = (hi - slow) / (hi - lo) * w
                let end = (hi - fast) / (hi - lo) * w
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(RunColors.green.opacity(0.35)).frame(width: max(end - start, 4)).offset(x: start)
                    if let p = pos {
                        Circle().fill(color).frame(width: 14, height: 14).offset(x: p * w - 7)
                    }
                }
            }
            .frame(height: 14)
            HStack {
                Text("Slower").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(band == .onTarget ? "On target" : band == .fast ? "Too fast" : band == .slow ? "Too slow" : "Finding pace")
                    .font(.caption.weight(.semibold)).foregroundStyle(color)
                Spacer()
                Text("Faster").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(band == .onTarget ? "Pace on target" : band == .fast ? "Pace too fast" : band == .slow ? "Pace too slow" : "Finding pace")
    }
}
