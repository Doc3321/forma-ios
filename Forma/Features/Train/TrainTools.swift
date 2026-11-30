import AudioToolbox
import SwiftUI

/// Lifting math (web/src/lib/strength-math.ts). Works in the user's display unit unless named otherwise.
enum TrainMath {
    static func epley(_ w: Double, _ reps: Int) -> Double {
        guard w > 0, reps > 0 else { return 0 }
        return reps == 1 ? w : w * (1 + Double(reps) / 30)
    }

    static func brzycki(_ w: Double, _ reps: Int) -> Double {
        guard w > 0, reps > 0, reps < 37 else { return 0 }
        return reps == 1 ? w : w * 36 / Double(37 - reps)
    }

    /// Average of Epley and Brzycki.
    static func oneRepMax(_ w: Double, _ reps: Int) -> Double {
        if reps == 1 { return w }
        let a = epley(w, reps), b = brzycki(w, reps)
        return b > 0 ? (a + b) / 2 : a
    }

    static func weightForReps(_ oneRm: Double, _ reps: Int) -> Double {
        reps <= 1 ? oneRm : oneRm / (1 + Double(reps) / 30)
    }

    static func roundTo(_ v: Double, _ step: Double) -> Double {
        guard step > 0 else { return (v * 10).rounded() / 10 }
        return ((v / step).rounded() * step * 100).rounded() / 100
    }

    static func bars(imperial: Bool) -> [Double] { imperial ? [45, 35, 25] : [20, 15, 10] }
    static func plates(imperial: Bool) -> [Double] { imperial ? [45, 35, 25, 10, 5, 2.5] : [25, 20, 15, 10, 5, 2.5, 1.25, 0.5] }

    /// Greedy per-side loading (optimal for standard plate sets).
    static func plateLoad(target: Double, bar: Double, available: [Double]) -> (perSide: [Double], achieved: Double) {
        var left = max(0, (target - bar) / 2)
        var perSide: [Double] = []
        for plate in available.sorted(by: >) {
            while left + 1e-6 >= plate {
                perSide.append(plate)
                left -= plate
            }
        }
        let achieved = ((bar + perSide.reduce(0, +) * 2) * 100).rounded() / 100
        return (perSide, achieved)
    }

    static let warmupSchemes: [(key: String, name: String, steps: [(percent: Double, reps: Int)])] = [
        ("standard", "Standard", [(0, 10), (0.4, 5), (0.6, 3), (0.8, 2)]),
        ("quick", "Quick", [(0.5, 5), (0.75, 3)]),
        ("heavy", "Heavy single", [(0, 10), (0.4, 5), (0.55, 3), (0.7, 2), (0.85, 1), (0.93, 1)]),
    ]

    /// Ramp from the empty bar to just under the working weight, rounded to what the plates can make.
    static func warmups(working: Double, scheme: String, bar: Double, increment: Double) -> [(weight: Double, reps: Int)] {
        guard working > 0, let s = warmupSchemes.first(where: { $0.key == scheme }) else { return [] }
        var out: [(weight: Double, reps: Int)] = []
        for step in s.steps {
            let raw = step.percent == 0 ? bar : working * step.percent
            let weight = max(min(bar, working), roundTo(raw, increment))
            if weight >= working { continue }
            if let last = out.last, abs(last.weight - weight) < 1e-6 { continue }
            out.append((weight, step.reps))
        }
        return out
    }

    static func plateColor(_ plate: Double, imperial: Bool) -> Color {
        let kg = imperial ? plate * 0.4536 : plate
        if kg >= 24 { return Color(red: 0.9, green: 0.21, blue: 0.17) }
        if kg >= 19 { return Color(red: 0.18, green: 0.44, blue: 0.87) }
        if kg >= 14 { return Color(red: 0.95, green: 0.76, blue: 0.19) }
        if kg >= 9 { return Color(red: 0.18, green: 0.66, blue: 0.31) }
        if kg >= 4 { return Color(white: 0.93) }
        if kg >= 2 { return Color(white: 0.17) }
        return Color(white: 0.63)
    }
}

// MARK: - Plate calculator

struct TrainPlateCalculatorSheet: View {
    var initialKg: Double = 0
    @Environment(\.dismiss) private var dismiss
    @State private var target = ""
    @State private var bar: Double = 20
    @AppStorage("train.plates.metric") private var metricPlates = "25,20,15,10,5,2.5,1.25"
    @AppStorage("train.plates.imperial") private var imperialPlates = "45,35,25,10,5,2.5"

    private var imperial: Bool { Units.imperial }
    private var available: [Double] {
        (imperial ? imperialPlates : metricPlates).split(separator: ",").compactMap { Double($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Target weight")
                        TextField("0", text: $target)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.bold).monospacedDigit())
                        Text(Units.weightUnit).foregroundStyle(.secondary)
                    }
                    Picker("Bar", selection: $bar) {
                        ForEach(TrainMath.bars(imperial: imperial), id: \.self) { Text("\(Units.trim($0, 2)) \(Units.weightUnit)").tag($0) }
                    }
                }
                if let value = TrainFormat.parse(target), value > 0 {
                    let load = TrainMath.plateLoad(target: value, bar: bar, available: available)
                    Section("Per side") {
                        TrainBarbellDiagram(perSide: load.perSide, imperial: imperial)
                            .frame(height: 90)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        if load.perSide.isEmpty {
                            Text("Just the bar").foregroundStyle(.secondary)
                        } else {
                            ForEach(grouped(load.perSide), id: \.plate) { item in
                                HStack {
                                    Circle().fill(TrainMath.plateColor(item.plate, imperial: imperial)).frame(width: 14, height: 14)
                                        .overlay(Circle().stroke(Color.secondary.opacity(0.3)))
                                    Text("\(Units.trim(item.plate, 2)) \(Units.weightUnit)")
                                    Spacer()
                                    Text("× \(item.count)").monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                        }
                        if abs(load.achieved - value) > 0.001 {
                            Label("Closest you can load: \(Units.trim(load.achieved, 2)) \(Units.weightUnit)", systemImage: "info.circle")
                                .foregroundStyle(Theme.waiting)
                        }
                    }
                }
                Section("Available plates") {
                    ForEach(TrainMath.plates(imperial: imperial), id: \.self) { plate in
                        Toggle("\(Units.trim(plate, 2)) \(Units.weightUnit)", isOn: Binding(
                            get: { available.contains(plate) },
                            set: { on in
                                var list = available.filter { $0 != plate }
                                if on { list.append(plate) }
                                let s = list.sorted(by: >).map { Units.trim($0, 2).replacingOccurrences(of: ",", with: "") }.joined(separator: ",")
                                if imperial { imperialPlates = s } else { metricPlates = s }
                            }))
                    }
                }
            }
            .navigationTitle("Plate calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
        .onAppear {
            bar = TrainMath.bars(imperial: imperial)[0]
            if initialKg > 0 { target = TrainNumberField.raw((Units.fromKg(initialKg) * 100).rounded() / 100) }
        }
    }

    private func grouped(_ plates: [Double]) -> [(plate: Double, count: Int)] {
        var counts: [Double: Int] = [:]
        for p in plates { counts[p, default: 0] += 1 }
        return counts.map { (plate: $0.key, count: $0.value) }.sorted { $0.plate > $1.plate }
    }
}

/// One side of the bar, heaviest plate inside.
struct TrainBarbellDiagram: View {
    let perSide: [Double]
    let imperial: Bool

    var body: some View {
        GeometryReader { g in
            let maxPlate = (TrainMath.plates(imperial: imperial).first ?? 25)
            HStack(spacing: 2) {
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 40, height: 10)
                Rectangle().fill(Color.secondary.opacity(0.7)).frame(width: 8, height: 30)
                ForEach(Array(perSide.enumerated()), id: \.offset) { _, plate in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(TrainMath.plateColor(plate, imperial: imperial))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.15)))
                        .frame(width: max(8, min(18, g.size.width / 20)), height: max(24, g.size.height * CGFloat(0.35 + 0.65 * plate / maxPlate)))
                }
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(height: 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement()
        .accessibilityLabel("\(perSide.count) plates per side")
    }
}

// MARK: - Warm-up generator

struct TrainWarmupSheet: View {
    var initialKg: Double = 0
    let onAdd: ([(kg: Double, reps: Int)]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = ""
    @State private var scheme = "standard"
    @State private var bar: Double = 20

    private var imperial: Bool { Units.imperial }

    var body: some View {
        let steps = TrainMath.warmups(working: TrainFormat.parse(working) ?? 0, scheme: scheme, bar: bar, increment: imperial ? 5 : 2.5)
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Working weight")
                        TextField("0", text: $working)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.bold).monospacedDigit())
                        Text(Units.weightUnit).foregroundStyle(.secondary)
                    }
                    Picker("Ramp", selection: $scheme) {
                        ForEach(TrainMath.warmupSchemes, id: \.key) { Text($0.name).tag($0.key) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Bar", selection: $bar) {
                        ForEach(TrainMath.bars(imperial: imperial), id: \.self) { Text("\(Units.trim($0, 2)) \(Units.weightUnit)").tag($0) }
                    }
                }
                Section {
                    if steps.isEmpty {
                        Text("Enter your working weight.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                            HStack {
                                Text("W\(i + 1)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.waiting).frame(width: 36, alignment: .leading)
                                Text("\(Units.trim(step.weight, 2)) \(Units.weightUnit)").monospacedDigit()
                                Spacer()
                                Text("× \(step.reps)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("Rounded to your plates. Warm-ups don't count toward volume or records.")
                }
            }
            .navigationTitle("Warm-up sets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(steps.isEmpty ? "Add" : "Add \(steps.count)") {
                        onAdd(steps.map { (kg: Units.toKg($0.weight), reps: $0.reps) })
                        TrainHaptics.success()
                        dismiss()
                    }
                    .disabled(steps.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            bar = TrainMath.bars(imperial: imperial)[0]
            if initialKg > 0 { working = TrainNumberField.raw((Units.fromKg(initialKg) * 100).rounded() / 100) }
        }
    }
}

// MARK: - 1RM calculator

struct TrainOneRepMaxSheet: View {
    var initialWeight: Double = 0   // display units
    var initialReps: Int = 5
    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var reps = 5

    var body: some View {
        let w = TrainFormat.parse(weight) ?? 0
        let oneRm = TrainMath.oneRepMax(w, reps)
        let step: Double = Units.imperial ? 5 : 2.5
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Weight")
                        TextField("0", text: $weight)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.bold).monospacedDigit())
                        Text(Units.weightUnit).foregroundStyle(.secondary)
                    }
                    TrainStepperRow(title: String(localized: "Reps"), value: $reps, range: 1...20)
                }
                Section {
                    HStack {
                        Text("Estimated 1RM")
                        Spacer()
                        Text(oneRm > 0 ? "\(Units.trim(oneRm, 1)) \(Units.weightUnit)" : "—")
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.strength)
                    }
                } footer: {
                    Text("Average of the Epley and Brzycki formulas. Most accurate from 1–10 reps.")
                }
                if oneRm > 0 {
                    Section("Estimated rep maxes") {
                        ForEach([1, 2, 3, 5, 8, 10, 12, 15], id: \.self) { r in
                            HStack {
                                Text("\(r) RM").monospacedDigit()
                                Spacer()
                                Text("\(Units.trim(TrainMath.roundTo(TrainMath.weightForReps(oneRm, r), step), 2)) \(Units.weightUnit)").monospacedDigit()
                            }
                        }
                    }
                    Section("% of 1RM") {
                        ForEach([100, 95, 90, 85, 80, 75, 70, 65, 60, 50], id: \.self) { p in
                            HStack {
                                Text("\(p)%").monospacedDigit()
                                Spacer()
                                Text("\(Units.trim(TrainMath.roundTo(oneRm * Double(p) / 100, step), 2)) \(Units.weightUnit)").monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle("1RM calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear {
            if initialWeight > 0 { weight = TrainNumberField.raw((initialWeight * 10).rounded() / 10) }
            reps = initialReps
        }
    }
}

// MARK: - Circuit runner

extension TrainActiveSession {
    /// Circuit stations tick their next open working set (without starting the rest timer).
    func completeNextSet(entryId: String, workSeconds: Int) {
        guard let entry = entry(entryId) else { return }
        guard let set = entry.sets.first(where: { !$0.isCompleted && $0.type != "Warmup" }) ?? entry.sets.first(where: { !$0.isCompleted }),
              let index = entry.sets.firstIndex(where: { $0.id == set.id }) else { return }
        let prevSets = previousSets(for: entry)
        let prev = index < prevSets.count ? prevSets[index] : nil
        let weight = set.weightKg > 0 ? set.weightKg : (prev?.weightKg ?? 0)
        let reps = set.reps > 0 ? set.reps : ((prev?.reps ?? 0) > 0 ? (prev?.reps ?? 0) : (entry.targetRepsMin ?? 0))
        let duration = set.durationSeconds ?? prev?.durationSeconds ?? (entry.trackingKind == "Duration" ? workSeconds : nil)
        guard entry.trackingKind == "Duration" || reps > 0 else { return }
        patchSet(entryId: entryId, setId: set.id) {
            $0.weightKg = weight
            $0.reps = reps
            $0.durationSeconds = duration
            $0.isCompleted = true
            $0.completedAt = TrainDates.iso(Date())
        }
    }
}

/// Gym clock for a superset run as a circuit: work at each station, a short transition, rest between rounds.
struct TrainCircuitRunner: View {
    let group: String
    let templateId: String?

    private enum PhaseKind { case prepare, work, transition, rest }
    private struct Phase { let kind: PhaseKind; let seconds: Int; let round: Int; let station: Int }

    @State private var session = TrainActiveSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var circuit = TrainCircuit.standard("A")
    @State private var startedAt: Date?
    @State private var pausedAt: Date?
    @State private var pausedTotal: TimeInterval = 0
    @State private var lastIndex = -1

    private var entries: [TrainWorkoutExercise] { (session.workout?.exercises ?? []).filter { $0.supersetGroup == group } }
    private var rounds: Int { max(1, entries.map { $0.sets.filter { $0.type != "Warmup" }.count }.max() ?? 1) }

    private var phases: [Phase] {
        var out = [Phase(kind: .prepare, seconds: 5, round: 1, station: 0)]
        let count = entries.count
        guard count > 0 else { return out }
        for r in 1...rounds {
            for s in 0..<count {
                out.append(Phase(kind: .work, seconds: circuit.workSeconds, round: r, station: s))
                if s < count - 1, circuit.transitionSeconds > 0 {
                    out.append(Phase(kind: .transition, seconds: circuit.transitionSeconds, round: r, station: s + 1))
                }
            }
            if r < rounds, circuit.roundRestSeconds > 0 { out.append(Phase(kind: .rest, seconds: circuit.roundRestSeconds, round: r, station: 0)) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            Group {
                if startedAt == nil { setup } else { runner }
            }
            .navigationTitle("Superset \(group) circuit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task {
            circuit = TrainCircuit.standard(group)
            guard let templateId else { return }
            if let t = try? await API.shared.get("/api/templates/\(templateId)", as: TrainTemplate.self),
               let saved = t.circuits?.first(where: { $0.group == group }) {
                circuit = saved
            }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var setup: some View {
        Form {
            Section("Stations") {
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    Label(e.exerciseName, systemImage: "\(i + 1).circle.fill")
                }
                Text("\(rounds) rounds").foregroundStyle(.secondary)
            }
            Section("Timing") {
                TrainStepperRow(title: String(localized: "Work"), value: $circuit.workSeconds, range: 5...600, step: 5) { Durations.clock(Double($0)) }
                TrainStepperRow(title: String(localized: "Transition"), value: $circuit.transitionSeconds, range: 0...300, step: 5) { Durations.clock(Double($0)) }
                TrainStepperRow(title: String(localized: "Rest between rounds"), value: $circuit.roundRestSeconds, range: 0...900, step: 15) { Durations.clock(Double($0)) }
            }
            Section {
                Button {
                    startedAt = Date()
                    UIApplication.shared.isIdleTimerDisabled = true
                    TrainHaptics.thud()
                } label: {
                    Label("Start circuit", systemImage: "play.fill").frame(maxWidth: .infinity).font(.headline)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.strength)
                .disabled(entries.isEmpty)
            }
        }
    }

    private var runner: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let elapsed = elapsedSeconds(at: ctx.date)
            let state = position(elapsed)
            VStack(spacing: 24) {
                Spacer()
                if let state {
                    let phase = phases[state.index]
                    Text(title(phase)).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                    Text(Durations.clock(Double(state.remaining).rounded(.up)))
                        .font(.system(size: 96, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(color(phase.kind))
                        .contentTransition(.numericText())
                    Text("Round \(phase.round) of \(rounds)").font(.headline).foregroundStyle(.secondary)
                    if phase.kind != .work, let next = nextWork(after: state.index) {
                        Text("Next: \(entries[next.station].exerciseName)").foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 80)).foregroundStyle(Theme.ok)
                    Text("Circuit done").font(.title.weight(.bold))
                    Button("Back to workout") { dismiss() }.buttonStyle(.glassProminent).tint(Theme.strength)
                }
                Spacer()
                if state != nil {
                    HStack(spacing: 16) {
                        Button {
                            if let p = pausedAt { pausedTotal += Date().timeIntervalSince(p); pausedAt = nil } else { pausedAt = Date() }
                            TrainHaptics.tap()
                        } label: {
                            Label(pausedAt == nil ? "Pause" : "Resume", systemImage: pausedAt == nil ? "pause.fill" : "play.fill")
                                .frame(minWidth: 120)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .controlSize(.large)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .onChange(of: state?.index ?? phases.count) { old, new in phaseChanged(from: old, to: new) }
        }
    }

    private func elapsedSeconds(at now: Date) -> Double {
        guard let start = startedAt else { return 0 }
        let paused = pausedTotal + (pausedAt.map { now.timeIntervalSince($0) } ?? 0)
        return max(0, now.timeIntervalSince(start) - paused)
    }

    private func position(_ elapsed: Double) -> (index: Int, remaining: Double)? {
        var left = elapsed
        for (i, p) in phases.enumerated() {
            if left < Double(p.seconds) { return (i, Double(p.seconds) - left) }
            left -= Double(p.seconds)
        }
        return nil
    }

    private func phaseChanged(from old: Int, to new: Int) {
        guard old != new, old >= 0, old < phases.count else { return }
        let finished = phases[old]
        if finished.kind == .work, finished.station < entries.count {
            session.completeNextSet(entryId: entries[finished.station].id, workSeconds: circuit.workSeconds)
        }
        TrainHaptics.success()
        AudioServicesPlaySystemSound(SystemSoundID(new >= phases.count ? 1025 : 1057))
    }

    private func nextWork(after index: Int) -> Phase? {
        phases.dropFirst(index + 1).first { $0.kind == .work }
    }

    private func title(_ p: Phase) -> String {
        switch p.kind {
        case .prepare: return String(localized: "Get ready")
        case .work: return p.station < entries.count ? entries[p.station].exerciseName : String(localized: "Work")
        case .transition: return String(localized: "Switch")
        case .rest: return String(localized: "Rest")
        }
    }

    private func color(_ k: PhaseKind) -> Color {
        switch k {
        case .prepare: Theme.waiting
        case .work: Theme.strength
        case .transition, .rest: Theme.run
        }
    }
}
