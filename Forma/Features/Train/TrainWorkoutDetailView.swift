import SwiftUI

private struct TrainFromWorkoutBody: Encodable {
    let workoutId: String
    let name: String
    let folder: String?
}

/// A finished workout: totals, records, every set and the comparison with last time (web: /train/workouts/[id]).
/// Right after finishing it doubles as the celebration screen.
struct TrainWorkoutDetailView: View {
    let id: String
    var justFinished = false
    var finishedPrs: [TrainNewPr] = []
    var onDone: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var workout: Resource<TrainWorkout>
    @State private var recap: Resource<TrainRecap>
    @State private var comparison: Resource<TrainComparison>
    @State private var saveOpen = false
    @State private var routineName = ""
    @State private var deleteConfirm = false
    @State private var goActive = false
    @State private var starting = false

    init(id: String, justFinished: Bool = false, finishedPrs: [TrainNewPr] = [], onDone: (() -> Void)? = nil) {
        self.id = id
        self.justFinished = justFinished
        self.finishedPrs = finishedPrs
        self.onDone = onDone
        _workout = State(initialValue: Resource("/api/workouts/\(id)"))
        _recap = State(initialValue: Resource("/api/workouts/\(id)/summary"))
        _comparison = State(initialValue: Resource("/api/workouts/\(id)/comparison"))
    }

    private var prs: [TrainNewPr] { recap.value?.prs ?? finishedPrs }

    var body: some View {
        List {
            if let w = workout.value {
                content(w)
            } else if let e = workout.error {
                ErrorBanner(text: e).listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .overlay(alignment: .top) { if justFinished && !prs.isEmpty { TrainConfetti().allowsHitTesting(false) } }
        .navigationTitle(justFinished ? "" : (workout.value?.name ?? ""))
        .navigationBarTitleDisplayMode(justFinished ? .inline : .large)
        .navigationBarBackButtonHidden(justFinished)
        .toolbar {
            if justFinished {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { close() } }
            }
            if let w = workout.value, w.completedAt != nil, !justFinished {
                ToolbarItem(placement: .primaryAction) {
                    CoachAskButton(context: CoachChatContext(activityId: id, label: w.name))
                }
            }
            if let w = workout.value, w.completedAt != nil {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: shareText(w)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share")
                }
            }
        }
        .live(every: 300) {
            await workout.load()
            await recap.load()
            await comparison.load()
        }
        .trainActiveDestination($goActive)
        .alert("Save as routine", isPresented: $saveOpen) {
            TextField("Routine name", text: $routineName)
            Button("Save") {
                let name = String(routineName.trimmed.prefix(120))
                guard !name.isEmpty else { return }
                Task {
                    await Toaster.shared.run(String(localized: "Saved to your routines")) {
                        try await API.shared.post("/api/templates/from-workout",
                                                  TrainFromWorkoutBody(workoutId: id, name: name, folder: nil))
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this workout?", isPresented: $deleteConfirm, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) {
                Task {
                    do {
                        try await API.shared.delete("/api/workouts/\(id)")
                        TrainHaptics.success()
                        Refresh.shared.bump()
                        close()
                    } catch {
                        Toaster.shared.show(error.localizedDescription, error: true)
                    }
                }
            }
        } message: {
            Text("It will be removed from your history and stats.")
        }
    }

    private func close() {
        if let onDone { onDone() } else { dismiss() }
    }

    @ViewBuilder
    private func content(_ w: TrainWorkout) -> some View {
        if justFinished {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: prs.isEmpty ? "checkmark" : "trophy.fill")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 84, height: 84)
                        .background((prs.isEmpty ? Theme.strength : Theme.waiting).gradient, in: .circle)
                        .symbolEffect(.bounce, value: prs.count)
                    Text("Workout complete").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Group {
                        if prs.isEmpty { Text("Nice work!") } else if prs.count == 1 { Text("1 new PR") } else { Text("\(prs.count) new PRs") }
                    }
                    .font(.largeTitle.weight(.bold))
                    Text(w.name).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                Text(w.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
        }

        Section {
            HStack(spacing: 0) {
                stat("Duration", recap.value.map { $0.durationSeconds > 0 ? Durations.clock(Double($0.durationSeconds)) : "—" } ?? "—")
                Divider()
                stat("Volume", "\(TrainFormat.compactWeight(recap.value?.totalVolumeKg ?? 0)) \(Units.weightUnit)")
                Divider()
                stat("Sets", "\(recap.value?.completedSets ?? 0)")
                Divider()
                stat("Records", "\(prs.count)", highlight: !prs.isEmpty)
            }
            .padding(.vertical, 4)
        }

        Section {
            if justFinished {
                Button { close() } label: { Text("Done").font(.headline).frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.strength)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } else {
                Button { repeatWorkout() } label: {
                    Label("Repeat workout", systemImage: "arrow.counterclockwise").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.strength)
                .disabled(starting)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }

        if !prs.isEmpty {
            Section("New records") {
                ForEach(prs) { pr in
                    HStack(spacing: 12) {
                        TrainIconChip(symbol: "trophy.fill", tint: Theme.waiting)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pr.exerciseName).font(.headline)
                            Text(TrainText.prKind(pr.kind)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(TrainFormat.prValue(kind: pr.kind, value: pr.value)).font(.headline.monospacedDigit())
                            if pr.previousValue > 0 {
                                Text("was \(TrainFormat.prValue(kind: pr.kind, value: pr.previousValue))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }

        if let notes = w.notes, !notes.isEmpty {
            Section { Label(notes, systemImage: "note.text") }
        }

        let best = Dictionary((recap.value?.exercises ?? []).map { ($0.exerciseId, $0) }, uniquingKeysWith: { a, _ in a })
        let recordIds = Set(prs.map(\.exerciseId))
        Section("Exercises") {
            ForEach(w.exercises) { entry in
                NavigationLink { TrainExerciseDetailView(id: entry.exerciseId) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(entry.exerciseName).font(.headline)
                            if recordIds.contains(entry.exerciseId) {
                                Image(systemName: "trophy.fill").font(.caption).foregroundStyle(Theme.waiting).accessibilityLabel("Record")
                            }
                        }
                        let meta = [entry.supersetGroup.map { "Superset \($0)" },
                                    best[entry.exerciseId].flatMap { b in b.est1Rm > 0 && (b.tracking ?? "WeightReps") == "WeightReps" ? "1RM \(TrainFormat.weightUnit(b.est1Rm))" : nil }]
                            .compactMap { $0 }
                        if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                        if let n = entry.notes, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(.secondary) }
                        let labels = TrainFormat.setLabels(entry.sets)
                        ForEach(Array(entry.sets.enumerated()), id: \.element.id) { i, set in
                            HStack(spacing: 10) {
                                Text(labels[i])
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(set.type == "Working" ? Color.primary : TrainText.setTypeColor(set.type))
                                    .frame(width: 24, height: 24)
                                    .background((set.type == "Working" ? Color.secondary : TrainText.setTypeColor(set.type)).opacity(0.15),
                                                in: .rect(cornerRadius: 7))
                                Text(TrainFormat.set(set, tracking: entry.trackingKind, withUnit: true)).monospacedDigit()
                                Spacer()
                                if let rpe = set.rpe { Text("RPE \(Units.trim(rpe, 1))").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }

        if w.completedAt != nil, let c = comparison.value { comparisonSection(c) }

        Section {
            if justFinished {
                Button { repeatWorkout() } label: { Label("Repeat workout", systemImage: "arrow.counterclockwise") }.disabled(starting)
            }
            Button { routineName = w.name; saveOpen = true } label: { Label("Save as routine", systemImage: "bookmark") }
        }
        Section {
            Button(role: .destructive) { deleteConfirm = true } label: {
                Label("Delete workout", systemImage: "trash").frame(maxWidth: .infinity)
            }
        }
    }

    private func stat(_ label: LocalizedStringKey, _ value: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(highlight ? Theme.waiting : .primary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func repeatWorkout() {
        starting = true
        Task {
            goActive = await TrainStarter.start(TrainStartBody(fromWorkoutId: id))
            starting = false
        }
    }

    @ViewBuilder
    private func comparisonSection(_ c: TrainComparison) -> some View {
        Section {
            if c.previousWorkoutId == nil {
                Text("First time doing \(c.name). Next time you'll see how it compares here.").foregroundStyle(.secondary)
            } else {
                if let d = TrainDates.parse(c.previousDate) {
                    Text("vs \(c.name) · \(d.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    delta("Duration", now: c.durationSeconds.map { Double($0) / 60 }, before: c.previousDurationSeconds.map { Double($0) / 60 },
                          invert: true) { "\(Units.trim($0, 0)) min" }
                    delta("Volume", now: Units.fromKg(c.volume), before: c.previousVolume.map { Units.fromKg($0) }) {
                        "\(TrainFormat.compact($0)) \(Units.weightUnit)"
                    }
                    delta("Sets", now: Double(c.sets), before: c.previousSets.map { Double($0) }) { Units.trim($0, 0) }
                }
                ForEach(c.exercises) { e in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(.subheadline.weight(.medium))
                            Text([e.now.map { TrainFormat.set($0, tracking: e.tracking ?? "WeightReps") } ?? "—",
                                  e.before.map { "Last time \(TrainFormat.set($0, tracking: e.tracking ?? "WeightReps"))" }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                if e.slotRecord { StatusPill(text: String(localized: "Best in \(c.name)"), color: Theme.strength) }
                                if e.allTimeRecord { StatusPill(text: String(localized: "All-time best"), color: Theme.waiting) }
                            }
                        }
                        Spacer()
                        Text(changeText(e))
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(["heavier", "more_reps", "longer"].contains(e.change) ? Theme.ok : .secondary)
                            .frame(maxWidth: 140, alignment: .trailing)
                    }
                }
            }
        } header: {
            Text("Compared with last time")
        }
    }

    private func delta(_ label: LocalizedStringKey, now: Double?, before: Double?, invert: Bool = false, format: (Double) -> String) -> some View {
        var text = "—"
        var good = false
        if let now, let before {
            let d = now - before
            if abs(d) < 0.5 { text = "=" } else {
                text = (d > 0 ? "+" : "−") + format(abs(d))
                good = invert ? d < 0 : d > 0
            }
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            Text(text).font(.headline.monospacedDigit()).foregroundStyle(good ? Theme.ok : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func changeText(_ e: TrainExerciseComparison) -> String {
        switch e.change {
        case "heavier": return "+\(TrainFormat.weightUnit(abs(e.weightDeltaKg)))"
        case "lighter": return "−\(TrainFormat.weightUnit(abs(e.weightDeltaKg)))"
        case "more_reps": return e.repsDelta == 1 ? String(localized: "+1 rep at the same weight") : String(localized: "+\(e.repsDelta) reps at the same weight")
        case "fewer_reps": return e.repsDelta == -1 ? String(localized: "−1 rep at the same weight") : String(localized: "−\(abs(e.repsDelta)) reps at the same weight")
        case "longer": return "+\(e.durationDelta)s"
        case "shorter": return "−\(abs(e.durationDelta))s"
        case "new": return String(localized: "New in this workout")
        case "not_done": return String(localized: "Not done this time")
        default: return String(localized: "Same")
        }
    }

    @MainActor
    private func shareText(_ w: TrainWorkout) -> String {
        var lines = ["\(w.name) · \(w.startDate.formatted(date: .abbreviated, time: .omitted))"]
        if let r = recap.value {
            lines.append("\(Durations.clock(Double(r.durationSeconds))) · \(TrainFormat.compactWeight(r.totalVolumeKg)) \(Units.weightUnit) · \(TrainText.setCount(r.completedSets))")
        }
        for e in w.exercises {
            let sets = e.sets.filter { $0.type != "Warmup" }.map { TrainFormat.set($0, tracking: e.trackingKind, withUnit: true) }
            lines.append("• \(e.exerciseName): \(sets.joined(separator: ", "))")
        }
        for pr in prs { lines.append("🏆 \(pr.exerciseName) — \(TrainText.prKind(pr.kind)) \(TrainFormat.prValue(kind: pr.kind, value: pr.value))") }
        return lines.joined(separator: "\n")
    }
}

/// A short burst of confetti for a workout with new records (skipped with Reduce Motion).
private struct TrainConfetti: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fall = false
    private let pieces: [(x: CGFloat, drift: CGFloat, delay: Double, color: Color, spin: Double)] = (0..<40).map { i in
        let colors: [Color] = [Theme.strength, Theme.run, Theme.food, Theme.waiting, Theme.hoops]
        return (CGFloat.random(in: -170...170), CGFloat.random(in: -60...60), Double.random(in: 0...0.4), colors[i % colors.count], Double.random(in: -540...540))
    }

    var body: some View {
        if !reduceMotion {
            ZStack {
                ForEach(0..<pieces.count, id: \.self) { i in
                    let p = pieces[i]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(p.color)
                        .frame(width: 7, height: 11)
                        .rotationEffect(.degrees(fall ? p.spin : 0))
                        .offset(x: p.x + (fall ? p.drift : 0), y: fall ? 520 : -20)
                        .opacity(fall ? 0 : 1)
                        .animation(.easeOut(duration: 1.8).delay(p.delay), value: fall)
                }
            }
            .frame(maxWidth: .infinity)
            .onAppear { fall = true }
        }
    }
}
