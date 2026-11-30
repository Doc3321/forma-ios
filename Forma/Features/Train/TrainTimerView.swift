import AudioToolbox
import SwiftUI
import UserNotifications

/// Gym clock: stopwatch with laps, a countdown, and intervals (Tabata, EMOM…) (web: /train/timer).
/// Keeps the screen on while running and buzzes through a local notification when locked.
struct TrainTimerView: View {
    private enum Mode: String, CaseIterable { case stopwatch, timer, intervals }
    private enum PhaseKind { case prepare, work, rest }
    private struct Phase { let kind: PhaseKind; let seconds: Int; let round: Int }
    private struct Preset { let name: String; let work: Int; let rest: Int; let rounds: Int }

    private let timerPresets = [30, 60, 90, 120, 180, 300, 600]
    private let intervalPresets = [
        Preset(name: "Tabata", work: 20, rest: 10, rounds: 8),
        Preset(name: "EMOM", work: 60, rest: 0, rounds: 10),
        Preset(name: "40 / 20", work: 40, rest: 20, rounds: 10),
        Preset(name: "E2MOM", work: 120, rest: 0, rounds: 6),
    ]

    @State private var mode: Mode = .timer
    @State private var startedAt: Date?
    @State private var pausedAt: Date?
    @State private var pausedTotal: TimeInterval = 0
    @State private var laps: [TimeInterval] = []
    @State private var duration = 90
    @State private var work = 20
    @State private var rest = 10
    @State private var rounds = 8
    @State private var finished = false
    @State private var lastCue = ""
    @AppStorage("train.clockSound") private var sound = true

    private var running: Bool { startedAt != nil && pausedAt == nil }

    private var phases: [Phase] {
        var out = [Phase(kind: .prepare, seconds: 5, round: 1)]
        for r in 1...max(1, rounds) {
            out.append(Phase(kind: .work, seconds: work, round: r))
            if rest > 0 && r < rounds { out.append(Phase(kind: .rest, seconds: rest, round: r)) }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: $mode) {
                Text("Timer").tag(Mode.timer)
                Text("Intervals").tag(Mode.intervals)
                Text("Stopwatch").tag(Mode.stopwatch)
            }
            .pickerStyle(.segmented)
            .padding()
            .disabled(startedAt != nil)

            TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                let elapsed = elapsed(at: ctx.date)
                VStack(spacing: 18) {
                    Spacer(minLength: 10)
                    display(elapsed)
                    Spacer(minLength: 10)
                }
                .frame(maxWidth: .infinity)
                .onChange(of: cueKey(elapsed)) { _, key in cue(key) }
            }

            if startedAt == nil { setup }
            if mode == .stopwatch && !laps.isEmpty { lapList }
            controls
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Gym clock")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sound.toggle() } label: { Image(systemName: sound ? "speaker.wave.2.fill" : "speaker.slash.fill") }
                    .accessibilityLabel(sound ? "Sound on" : "Sound off")
            }
        }
        .onChange(of: running) { _, isRunning in UIApplication.shared.isIdleTimerDisabled = isRunning }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["forma.train.clock"])
        }
    }

    // MARK: Display

    @ViewBuilder
    private func display(_ elapsed: TimeInterval) -> some View {
        switch mode {
        case .stopwatch:
            Text(precise(elapsed))
                .font(.system(size: 76, weight: .bold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal)
        case .timer:
            let remaining = max(0, Double(duration) - elapsed)
            ZStack {
                Circle().stroke(Theme.strength.opacity(0.15), lineWidth: 14)
                Circle().trim(from: 0, to: CGFloat(duration > 0 ? remaining / Double(duration) : 0))
                    .stroke(Theme.strength, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(Durations.clock(remaining.rounded(.up)))
                    .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(remaining == 0 && startedAt != nil ? Theme.ok : .primary)
            }
            .frame(width: 260, height: 260)
        case .intervals:
            if let p = position(elapsed) {
                let phase = phases[p.index]
                VStack(spacing: 8) {
                    Text(phaseName(phase.kind)).font(.title2.weight(.bold)).foregroundStyle(phaseColor(phase.kind))
                    Text(Durations.clock(p.remaining.rounded(.up)))
                        .font(.system(size: 88, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(phaseColor(phase.kind))
                    Text("Round \(phase.round) of \(rounds)").font(.headline).foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "flag.checkered").font(.system(size: 56)).foregroundStyle(Theme.ok)
                    Text("Done").font(.largeTitle.weight(.bold))
                    Text(Durations.clock(Double(phases.reduce(0) { $0 + $1.seconds }))).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var setup: some View {
        Group {
            switch mode {
            case .timer:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(timerPresets, id: \.self) { s in
                            TrainChip(text: Durations.clock(Double(s)), selected: duration == s) { duration = s }
                        }
                    }
                    .padding(.horizontal)
                }
                Stepper("Custom: \(Durations.clock(Double(duration)))", value: $duration, in: 5...3600, step: 5)
                    .padding(.horizontal)
            case .intervals:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(intervalPresets, id: \.name) { p in
                            TrainChip(text: p.name, selected: work == p.work && rest == p.rest && rounds == p.rounds) {
                                work = p.work; rest = p.rest; rounds = p.rounds
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                VStack(spacing: 6) {
                    Stepper("Work \(Durations.clock(Double(work)))", value: $work, in: 5...600, step: 5)
                    Stepper("Rest \(Durations.clock(Double(rest)))", value: $rest, in: 0...600, step: 5)
                    Stepper("Rounds \(rounds)", value: $rounds, in: 1...50)
                }
                .padding(.horizontal)
            case .stopwatch:
                EmptyView()
            }
        }
        .padding(.bottom, 8)
    }

    private var lapList: some View {
        List {
            ForEach(Array(laps.enumerated().reversed()), id: \.offset) { i, t in
                HStack {
                    Text("Lap \(i + 1)")
                    Spacer()
                    Text(precise(t - (i > 0 ? laps[i - 1] : 0))).monospacedDigit()
                    Text(precise(t)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .frame(maxHeight: 220)
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 16) {
                if startedAt != nil {
                    Button { reset() } label: { Label("Reset", systemImage: "arrow.counterclockwise").frame(minWidth: 90) }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    if mode == .stopwatch && running {
                        Button {
                            laps.append(elapsed(at: Date()))
                            TrainHaptics.tick()
                        } label: { Label("Lap", systemImage: "flag").frame(minWidth: 70) }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
                Button { toggle() } label: {
                    Label(running ? "Pause" : (startedAt == nil ? "Start" : "Resume"), systemImage: running ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .frame(minWidth: 120)
                }
                .buttonStyle(.glassProminent)
                .tint(running ? Theme.waiting : Theme.strength)
                .controlSize(.large)
                .disabled(finished && mode != .stopwatch)
            }
            .padding()
        }
    }

    // MARK: Logic

    private func elapsed(at now: Date) -> TimeInterval {
        guard let start = startedAt else { return 0 }
        let paused = pausedTotal + (pausedAt.map { now.timeIntervalSince($0) } ?? 0)
        return max(0, now.timeIntervalSince(start) - paused)
    }

    private func position(_ elapsed: TimeInterval) -> (index: Int, remaining: Double)? {
        var left = elapsed
        for (i, p) in phases.enumerated() {
            if left < Double(p.seconds) { return (i, Double(p.seconds) - left) }
            left -= Double(p.seconds)
        }
        return nil
    }

    private var total: Double {
        switch mode {
        case .timer: Double(duration)
        case .intervals: Double(phases.reduce(0) { $0 + $1.seconds })
        case .stopwatch: 0
        }
    }

    /// Changes whenever a beep is due: phase changes, the last three seconds, the end.
    private func cueKey(_ elapsed: TimeInterval) -> String {
        guard startedAt != nil else { return "" }
        switch mode {
        case .stopwatch:
            return ""
        case .timer:
            let remaining = Double(duration) - elapsed
            if remaining <= 0 { return "end" }
            let s = Int(remaining.rounded(.up))
            return s <= 3 ? "pip\(s)" : "run"
        case .intervals:
            guard let p = position(elapsed) else { return "end" }
            let s = Int(p.remaining.rounded(.up))
            return s <= 3 ? "pip\(p.index)-\(s)" : "phase\(p.index)"
        }
    }

    private func cue(_ key: String) {
        guard !key.isEmpty, key != lastCue else { return }
        lastCue = key
        if key == "end" {
            finished = true
            pausedAt = Date()
            TrainHaptics.success()
            if sound { AudioServicesPlaySystemSound(SystemSoundID(1005)) }
            return
        }
        if key.hasPrefix("pip") {
            TrainHaptics.tick()
            if sound { AudioServicesPlaySystemSound(SystemSoundID(1103)) }
        } else if key.hasPrefix("phase") {
            TrainHaptics.thud()
            if sound { AudioServicesPlaySystemSound(SystemSoundID(1057)) }
        }
    }

    private func toggle() {
        if startedAt == nil {
            startedAt = Date()
            pausedAt = nil
            pausedTotal = 0
            finished = false
            lastCue = ""
            TrainHaptics.thud()
        } else if let p = pausedAt {
            pausedTotal += Date().timeIntervalSince(p)
            pausedAt = nil
        } else {
            pausedAt = Date()
        }
        scheduleEndNotification()
    }

    private func reset() {
        startedAt = nil
        pausedAt = nil
        pausedTotal = 0
        laps = []
        finished = false
        lastCue = ""
        scheduleEndNotification()
    }

    /// A local notification for the end of a countdown, so the clock still buzzes with the phone locked.
    private func scheduleEndNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["forma.train.clock"])
        guard running, mode != .stopwatch else { return }
        let left = total - elapsed(at: Date())
        guard left > 1 else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Time's up")
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "forma.train.clock", content: content,
                                             trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
        }
    }

    private func precise(_ t: TimeInterval) -> String {
        let tenths = Int((t * 10).rounded(.down)) % 10
        return "\(Durations.clock(t.rounded(.down))).\(tenths)"
    }

    private func phaseName(_ k: PhaseKind) -> String {
        switch k {
        case .prepare: String(localized: "Get ready")
        case .work: String(localized: "Work")
        case .rest: String(localized: "Rest")
        }
    }

    private func phaseColor(_ k: PhaseKind) -> Color {
        switch k {
        case .prepare: Theme.waiting
        case .work: Theme.strength
        case .rest: Theme.run
        }
    }
}
