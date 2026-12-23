import SwiftUI

/// Identifiable wrappers so sheets can be driven by `.sheet(item:)`.
struct TrainEntryRef: Identifiable, Hashable { let id: String }
struct TrainSetRef: Identifiable, Hashable {
    let entryId: String
    let setId: String
    var id: String { entryId + "/" + setId }
}
struct TrainWeightRef: Identifiable, Hashable {
    let kg: Double
    var id: Double { kg }
}
struct TrainFinished: Identifiable, Hashable {
    let id: String
    let prs: [TrainNewPr]
}

/// The live workout logger (web: /train/active). Sets, reps and weight are logged in place, a rest timer runs
/// between sets, and everything works offline: changes are saved on the device first and synced in order.
struct TrainActiveWorkoutView: View {
    @State private var session = TrainActiveSession.shared
    @State private var outbox = TrainOutbox.shared
    @Environment(\.dismiss) private var dismiss

    @State private var loading = true
    @State private var finished: TrainFinished?
    /// The bar makes room for the set being typed.
    @State private var keyboardUp = false
    @State private var pickerOpen = false
    @State private var replaceTarget: TrainEntryRef?
    @State private var menuEntry: TrainEntryRef?
    @State private var setOptions: TrainSetRef?
    @State private var warmupEntry: TrainEntryRef?
    @State private var plateWeight: TrainWeightRef?
    @State private var circuitGroup: TrainEntryRef?
    @State private var finishOpen = false
    @State private var renameOpen = false
    @State private var renameText = ""
    @State private var discardConfirm = false
    @State private var invalidSet: String?
    @State private var shake = 0
    @State private var tipsOpen = false
    /// For the usual sets and rest of an exercise added mid-workout.
    @State private var routines = Resource<[TrainTemplate]>("/api/templates/")
    @State private var scrollTarget: String?
    @AppStorage("train.ghostOpen") private var ghostOpen = false

    var body: some View {
        Group {
            if let finished = finished ?? session.justFinished {
                TrainWorkoutDetailView(id: finished.id, justFinished: true, finishedPrs: finished.prs) {
                    session.justFinished = nil
                    dismiss()
                }
            } else if let workout = session.workout {
                logger(workout)
            } else if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No workout in progress", systemImage: "dumbbell")
                } description: {
                    Text("Start a routine or an empty workout from Train.")
                } actions: {
                    Button("Back to Train") { dismiss() }.buttonStyle(.glassProminent).tint(Theme.strength)
                }
            }
        }
        .task {
            // A recap left over from an earlier finish isn't this screen's.
            if finished == nil && session.workout != nil { session.justFinished = nil }
            await session.refreshActive()
            loading = false
        }
        .onDisappear {
            if finished != nil || session.justFinished != nil { session.justFinished = nil }
        }
    }

    // MARK: Logger

    @ViewBuilder
    private func logger(_ workout: TrainWorkout) -> some View {
        let totals = session.totals
        ScrollViewReader { proxy in
        List {
            if outbox.offline && !outbox.items.isEmpty {
                Section {
                    Label("Offline · \(outbox.items.count) changes saved on this iPhone. They sync when you're back online.",
                          systemImage: "icloud.slash")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if session.shouldAskReadiness {
                Section { TrainReadinessCard { r in session.saveReadiness(r); tipsOpen = true } onSkip: { session.skipReadiness() } }
            }
            if tipsOpen, let r = workout.readiness {
                Section {
                    TrainReadinessTips(readiness: r, legDay: isLegDay(workout)) { tipsOpen = false }
                }
            }

            if workout.exercises.isEmpty {
                Section {
                    EmptyState(symbol: "dumbbell", title: "Empty workout", detail: "Add your first exercise to get going.")
                }
            } else if totals.done == 0 && !session.shouldAskReadiness {
                Section {
                    Text("Swipe a set right to complete it, left to delete it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }

            ForEach(Array(workout.exercises.enumerated()), id: \.element.id) { index, entry in
                entrySection(entry, index: index, in: workout)
            }

            Section {
                Button { pickerOpen = true } label: {
                    Label("Add exercises", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .tint(Theme.strength)
                .accessibilityIdentifier("train.addExercises")
            }
            Section {
                Button(role: .destructive) { discardConfirm = true } label: {
                    Text("Discard workout").frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .onChange(of: scrollTarget) { _, id in
            guard let id else { return }
            // To the first exercise just added, once the sheet is gone.
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                scrollTarget = nil
            }
        }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { renameText = workout.name; renameOpen = true } label: { Label("Workout name", systemImage: "pencil") }
                    Toggle(isOn: Binding(get: { session.restSound }, set: { session.restSound = $0 })) {
                        Label("Sound when rest ends", systemImage: "speaker.wave.2")
                    }
                    Divider()
                    Button(role: .destructive) { discardConfirm = true } label: { Label("Discard workout", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More options")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { hideKeyboard() }
            }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) { if !keyboardUp { bottomBar(workout, totals: totals) } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .task(id: session.exerciseSignature) { await session.loadSupport() }
        .task { await routines.load() }
        .sheet(isPresented: $pickerOpen) {
            TrainExercisePicker(title: "Add exercises", multiple: true, used: Set(workout.exercises.map(\.exerciseId))) { picked in
                scrollTarget = session.addExercises(picked, usual: TrainTargets.byExercise(routines.value ?? []))
            }
        }
        .sheet(item: $replaceTarget) { ref in
            TrainExercisePicker(title: "Replace exercise", multiple: false, used: Set(workout.exercises.map(\.exerciseId))) { picked in
                if let ex = picked.first { session.replaceExercise(entryId: ref.id, with: ex) }
            }
        }
        .sheet(item: $menuEntry) { ref in
            if let entry = session.entry(ref.id) {
                TrainExerciseMenuSheet(
                    entry: entry,
                    workoutName: workout.name,
                    index: workout.exercises.firstIndex { $0.id == ref.id } ?? 0,
                    count: workout.exercises.count,
                    onWarmups: { warmupEntry = TrainEntryRef(id: ref.id) },
                    onPlates: { plateWeight = TrainWeightRef(kg: heaviestKg(entry)) },
                    onReplace: { replaceTarget = TrainEntryRef(id: ref.id) }
                )
            }
        }
        .sheet(item: $setOptions) { ref in
            TrainSetOptionsSheet(entryId: ref.entryId, setId: ref.setId)
        }
        .sheet(item: $warmupEntry) { ref in
            if let entry = session.entry(ref.id) {
                TrainWarmupSheet(initialKg: heaviestKg(entry)) { steps in session.addWarmups(entryId: ref.id, steps: steps) }
            }
        }
        .sheet(item: $plateWeight) { ref in
            TrainPlateCalculatorSheet(initialKg: ref.kg)
        }
        .fullScreenCover(item: $circuitGroup) { ref in
            TrainCircuitRunner(group: ref.id, templateId: workout.templateId)
        }
        .sheet(isPresented: $finishOpen) {
            TrainFinishSheet(workout: workout, totals: totals) { outcome in
                switch outcome {
                case .done(let id, let prs):
                    finishOpen = false
                    withAnimation { finished = TrainFinished(id: id, prs: prs) }
                case .offline:
                    Toaster.shared.show(String(localized: "You're offline. Your sets are saved on this iPhone; finish once you're back online."), error: true)
                case .failed(let message):
                    Toaster.shared.show(message, error: true)
                }
            } onDiscard: {
                finishOpen = false
                discardConfirm = true
            }
        }
        .alert("Workout name", isPresented: $renameOpen) {
            TextField("Workout name", text: $renameText)
            Button("Save") { session.rename(renameText) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Discard this workout?", isPresented: $discardConfirm, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                Task {
                    await session.discard()
                    dismiss()
                }
            }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("Everything logged in this session will be deleted. This can't be undone.")
        }
    }

    // MARK: Exercise section

    @ViewBuilder
    private func entrySection(_ entry: TrainWorkoutExercise, index: Int, in workout: TrainWorkout) -> some View {
        let prevSets = session.previousSets(for: entry)
        let context = session.context(for: entry)
        let labels = TrainFormat.setLabels(entry.sets)
        let started = entry.sets.contains { $0.isCompleted }
        let firstInGroup = entry.supersetGroup != nil && (index == 0 || workout.exercises[index - 1].supersetGroup != entry.supersetGroup)
        let groupSize = entry.supersetGroup.map { g in workout.exercises.filter { $0.supersetGroup == g }.count } ?? 0

        Section {
            TrainEntryHeader(entry: entry, badge: supersetBadge(entry, index: index, in: workout)) { menuEntry = TrainEntryRef(id: entry.id) }

            if let notes = entry.notes, !notes.isEmpty {
                Button { menuEntry = TrainEntryRef(id: entry.id) } label: {
                    Label(notes, systemImage: "note.text")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.waiting.opacity(0.12))
            }

            if let context, context.last != nil || context.globalLast != nil {
                TrainGhostRow(entry: entry, context: context, workoutName: workout.name, open: $ghostOpen)
            }

            if !started, entry.trackingKind == "WeightReps", session.prefs?.progressionSuggestions != false,
               let progression = context?.progression {
                TrainSuggestionRow(progression: progression) {
                    session.applySuggestion(entryId: entry.id, weightKg: progression.suggestedWeightKg, reps: progression.suggestedReps)
                }
            }

            if prevSets.isEmpty && !started && context?.globalLast == nil {
                Label("First time. Log what feels right.", systemImage: "sparkles")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            TrainSetColumnsRow(tracking: entry.trackingKind, showPrevious: !prevSets.isEmpty)

            ForEach(Array(entry.sets.enumerated()), id: \.element.id) { i, set in
                let prev = i < prevSets.count ? prevSets[i] : nil
                TrainSetRow(
                    entry: entry,
                    set: set,
                    label: labels[i],
                    previous: prev,
                    showPrevious: !prevSets.isEmpty,
                    invalid: invalidSet == set.id,
                    shake: invalidSet == set.id ? shake : 0,
                    onToggle: { toggle(entry.id, set.id) },
                    onOptions: { setOptions = TrainSetRef(entryId: entry.id, setId: set.id) },
                    onCopyPrevious: { session.copyPrevious(entryId: entry.id, setId: set.id) }
                )
                .listRowBackground(set.isCompleted ? Theme.ok.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button { toggle(entry.id, set.id) } label: {
                        Label(set.isCompleted ? "Undo" : "Done", systemImage: set.isCompleted ? "arrow.uturn.backward" : "checkmark")
                    }
                    .tint(set.isCompleted ? .gray : Theme.ok)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) { session.removeSet(entryId: entry.id, setId: set.id) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }

            Button { session.addSet(entryId: entry.id) } label: {
                Label("Add set", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderless)
            .tint(.primary)
        } header: {
            if firstInGroup, let group = entry.supersetGroup, groupSize > 1 {
                HStack {
                    Label("Superset \(group)", systemImage: "link")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.strength)
                    Spacer()
                    Button { circuitGroup = TrainEntryRef(id: group) } label: {
                        Label("Play circuit", systemImage: "play.fill").font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.strength)
                    .controlSize(.small)
                }
                .textCase(nil)
            }
        }
    }

    private func supersetBadge(_ entry: TrainWorkoutExercise, index: Int, in workout: TrainWorkout) -> String? {
        guard let g = entry.supersetGroup else { return nil }
        let members = workout.exercises.filter { $0.supersetGroup == g }
        guard members.count > 1, let n = members.firstIndex(where: { $0.id == entry.id }) else { return nil }
        return "\(g)\(n + 1)"
    }

    private func toggle(_ entryId: String, _ setId: String) {
        if !session.toggleSet(entryId: entryId, setId: setId) {
            invalidSet = setId
            withAnimation(.default) { shake += 1 }
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                if invalidSet == setId { invalidSet = nil }
            }
        }
    }

    /// Heaviest weight entered for an exercise (else last session's), in kg.
    private func heaviestKg(_ entry: TrainWorkoutExercise) -> Double {
        let working = entry.sets.filter { $0.type != "Warmup" }.map(\.weightKg)
        if let top = working.max(), top > 0 { return top }
        return session.previousSets(for: entry).filter { $0.type != "Warmup" }.map(\.weightKg).max() ?? 0
    }

    private func isLegDay(_ w: TrainWorkout) -> Bool {
        let legs = w.exercises.filter { TrainText.lowerBody.contains($0.muscleGroup) }.count
        return !w.exercises.isEmpty && legs * 2 >= w.exercises.count
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: Bottom bar

    private func bottomBar(_ workout: TrainWorkout, totals: TrainActiveSession.Totals) -> some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                if session.restEndsAt != nil { TrainRestBar() }
                VStack(spacing: 10) {
                    HStack(alignment: .center, spacing: 14) {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(Durations.clock(max(0, ctx.date.timeIntervalSince(workout.startDate))))
                                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText())
                        }
                        .accessibilityLabel("Elapsed time")
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Volume").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            Text("\(TrainFormat.compactWeight(totals.volume)) \(Units.weightUnit)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Sets").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            Text("\(totals.done)/\(totals.total)").font(.subheadline.weight(.bold).monospacedDigit())
                        }
                        Spacer(minLength: 0)
                        Button { finishOpen = true } label: {
                            Text("Finish").font(.headline).lineLimit(1).fixedSize().padding(.horizontal, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .controlSize(.large)
                        .accessibilityIdentifier("train.finish")
                    }
                    ProgressBar(value: Double(totals.done), total: Double(max(totals.total, 1)), tint: Theme.strength)
                        .frame(height: 6)
                        .accessibilityLabel("\(totals.done) of \(totals.total) sets done")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Rows

/// Progress ring, name, target and rest chip; tapping opens the exercise menu.
private struct TrainEntryHeader: View {
    let entry: TrainWorkoutExercise
    let badge: String?
    let onMenu: () -> Void

    var body: some View {
        let done = entry.doneCount
        let total = entry.sets.count
        let complete = total > 0 && done == total
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: total > 0 ? CGFloat(done) / CGFloat(total) : 0)
                    .stroke(complete ? Theme.ok : Theme.strength, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.5), value: done)
                if complete {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ok)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("\(done)/\(total)").font(.system(size: 11, weight: .bold).monospacedDigit())
                }
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            Button(action: onMenu) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let badge {
                            Text(badge).font(.caption2.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Theme.strength, in: .capsule)
                        }
                        Text(entry.exerciseName).font(.headline).lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Label(restText, systemImage: "timer")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: .capsule)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button(action: onMenu) {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(Color(.tertiarySystemFill), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Exercise options: \(entry.exerciseName)")
        }
        .padding(.vertical, 4)
    }

    private var restText: String {
        let rest = entry.restSeconds ?? TrainActiveSession.defaultRest
        return rest == 0 ? String(localized: "Off") : Durations.clock(Double(rest))
    }

    private var subtitle: String {
        var parts = [TrainText.muscle(entry.muscleGroup)]
        if entry.trackingKind == "Duration" {
            if let d = entry.targetDurationSeconds { parts.append(Durations.clock(Double(d))) }
        } else if let d = entry.targetDurationSeconds, d > 0, (entry.targetRepsMax ?? 1) <= 1 {
            // A hold planned in seconds on an exercise that logs reps: the time is the target, not "1 reps".
            parts.append(Durations.clock(Double(d)))
        } else if let lo = entry.targetRepsMin, let hi = entry.targetRepsMax {
            var target = lo == hi ? "\(lo) reps" : "\(lo)–\(hi) reps"
            if let kg = entry.targetWeightKg, kg > 0 { target += " @ \(TrainFormat.weightUnit(kg))" }
            parts.append(target)
        }
        return parts.joined(separator: " · ")
    }
}

/// Column captions above the sets.
private struct TrainSetColumnsRow: View {
    let tracking: String
    let showPrevious: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("Set").frame(width: 34)
            if showPrevious { Text("Last time").frame(maxWidth: .infinity) }
            if tracking == "Duration" {
                Text("sec").frame(width: showPrevious ? 92 : nil).frame(maxWidth: showPrevious ? nil : .infinity)
            } else {
                Text(tracking == "Bodyweight" ? "+\(Units.weightUnit)" : Units.weightUnit)
                    .frame(width: showPrevious ? 70 : nil).frame(maxWidth: showPrevious ? nil : .infinity)
                Text("Reps").frame(width: showPrevious ? 56 : nil).frame(maxWidth: showPrevious ? nil : .infinity)
            }
            Image(systemName: "checkmark").frame(width: 44)
        }
        .font(.caption2.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(.secondary)
        .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
        .accessibilityHidden(true)
    }
}

/// One set: type badge, last time, weight / reps (or seconds) and the tick.
private struct TrainSetRow: View {
    let entry: TrainWorkoutExercise
    let set: TrainWorkoutSet
    let label: String
    let previous: TrainWorkoutSet?
    let showPrevious: Bool
    let invalid: Bool
    let shake: Int
    let onToggle: () -> Void
    let onOptions: () -> Void
    let onCopyPrevious: () -> Void

    @State private var session = TrainActiveSession.shared

    var body: some View {
        let done = set.isCompleted
        let timed = entry.trackingKind == "Duration"
        HStack(spacing: 8) {
            Button(action: onOptions) {
                Text(label)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(set.type == "Working" ? (done ? Theme.ok : .primary) : TrainText.setTypeColor(set.type))
                    .frame(width: 34, height: 34)
                    .background((set.type == "Working" ? (done ? Theme.ok : Color.secondary) : TrainText.setTypeColor(set.type)).opacity(0.16), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(label), \(TrainText.setType(set.type)). Options")

            if showPrevious {
                Button(action: onCopyPrevious) {
                    VStack(spacing: 0) {
                        Text(previous.map { TrainFormat.set($0, tracking: entry.trackingKind) } ?? "–")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let rpe = set.rpe {
                            Text("@\(Units.trim(rpe, 1))").font(.caption2.weight(.semibold)).foregroundStyle(Theme.strength)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.plain)
                .disabled(previous == nil || done)
                .accessibilityLabel(previous == nil ? "No previous set" : "Copy last time")
            }

            if timed {
                TrainNumberField(
                    value: Double(set.durationSeconds ?? 0),
                    placeholder: placeholderDuration,
                    decimal: false,
                    done: done,
                    onCommit: { seconds in
                        session.patchSet(entryId: entry.id, setId: set.id) { $0.durationSeconds = seconds > 0 ? Int(seconds.rounded()) : nil }
                    },
                    display: { Durations.clock($0) }
                )
                .frame(width: showPrevious ? 92 : nil)
                .frame(maxWidth: showPrevious ? nil : .infinity)
                .accessibilityLabel("Seconds")
            } else {
                TrainNumberField(
                    value: Units.fromKg(set.weightKg),
                    placeholder: placeholderWeight,
                    decimal: true,
                    done: done
                ) { display in
                    let kg = (Units.toKg(display) * 1000).rounded() / 1000
                    session.patchSet(entryId: entry.id, setId: set.id) { $0.weightKg = min(max(kg, 0), 1000) }
                }
                .frame(width: showPrevious ? 70 : nil)
                .frame(maxWidth: showPrevious ? nil : .infinity)
                .accessibilityLabel(entry.trackingKind == "Bodyweight" ? "Added weight" : "Weight in \(Units.weightUnit)")

                TrainNumberField(
                    value: Double(set.reps),
                    placeholder: placeholderReps,
                    decimal: false,
                    done: done
                ) { reps in
                    session.patchSet(entryId: entry.id, setId: set.id) { $0.reps = min(max(Int(reps.rounded()), 0), 500) }
                }
                .frame(width: showPrevious ? 56 : nil)
                .frame(maxWidth: showPrevious ? nil : .infinity)
                .accessibilityLabel("Reps")
            }

            Button(action: onToggle) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(done ? Color.white : Color.secondary.opacity(0.45))
                    .frame(width: 44, height: 38)
                    .background {
                        if done {
                            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.ok)
                        } else {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        }
                    }
                    .scaleEffect(done ? 1 : 0.96)
                    .animation(.spring(response: 0.3, dampingFraction: 0.55), value: done)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Mark set not done" : "Complete set")
            .accessibilityIdentifier("train.set.check")
        }
        .overlay {
            if invalid {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.urgent.opacity(0.7), lineWidth: 2).allowsHitTesting(false)
            }
        }
        .modifier(TrainShakeEffect(animatableData: CGFloat(shake)))
        .contextMenu {
            Menu("Set type") {
                ForEach(TrainText.setTypes, id: \.self) { type in
                    Button(TrainText.setType(type)) { session.patchSet(entryId: entry.id, setId: set.id) { $0.type = type } }
                }
            }
            if previous != nil {
                Button { onCopyPrevious() } label: { Label("Copy last time", systemImage: "arrow.down.doc") }
            }
            Button(role: .destructive) { session.removeSet(entryId: entry.id, setId: set.id) } label: { Label("Delete set", systemImage: "trash") }
        }
    }

    private var placeholderWeight: String {
        if let p = previous { return TrainFormat.weightNumber(p.weightKg) }
        if let t = entry.targetWeightKg, t > 0 { return TrainFormat.weightNumber(t) }
        return "–"
    }

    private var placeholderReps: String {
        if let p = previous, p.reps > 0 { return "\(p.reps)" }
        if let t = entry.targetRepsMin { return "\(t)" }
        return "–"
    }

    private var placeholderDuration: String {
        if let d = previous?.durationSeconds ?? entry.targetDurationSeconds { return "\(d)" }
        return "–"
    }
}

/// Numeric cell that keeps the raw text while typing ("62." stays "62.") and commits numbers as you type.
struct TrainNumberField: View {
    let value: Double
    let placeholder: String
    let decimal: Bool
    let done: Bool
    let onCommit: (Double) -> Void
    var display: ((Double) -> String)? = nil

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .focused($focused)
            .frame(minHeight: 38)
            .background(focused ? Color(.systemBackground) : (done ? Color.clear : Color(.tertiarySystemFill)),
                        in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                if focused { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.strength, lineWidth: 2) }
            }
            .onAppear { text = shown(value) }
            .onChange(of: value) { _, new in if !focused { text = shown(new) } }
            .onChange(of: focused) { _, isFocused in
                text = isFocused ? Self.raw(value) : shown(value)
                guard isFocused else { return }
                // Typing replaces the number instead of adding digits to it (60 → "65", not "6065").
                Task { @MainActor in UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
            }
            .onChange(of: text) { old, new in
                guard focused else { return }
                let cleaned = new.replacingOccurrences(of: ",", with: ".")
                let allowed = decimal ? "0123456789." : "0123456789"
                let valid = cleaned.count <= 7 && cleaned.allSatisfy { allowed.contains($0) } && cleaned.filter({ $0 == "." }).count <= 1
                guard valid, let number = TrainFormat.parse(cleaned) else { text = old; return }
                if cleaned != new { text = cleaned }
                // Emptying a ticked set to type another number: it keeps the old one until there is a new one.
                if done && (cleaned.isEmpty || cleaned == ".") { return }
                onCommit(number)
            }
    }

    private func shown(_ v: Double) -> String {
        guard v > 0 else { return "" }
        return display?(v) ?? Self.raw(v)
    }

    static func raw(_ v: Double) -> String {
        guard v > 0 else { return "" }
        if v == v.rounded() { return String(Int(v)) }
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

/// Horizontal shake for a set that can't be ticked yet.
struct TrainShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 6 * sin(animatableData * .pi * 4), y: 0))
    }
}

/// "Last time" for this exercise, collapsed to a chip until opened.
private struct TrainGhostRow: View {
    let entry: TrainWorkoutExercise
    let context: TrainEntryContext
    let workoutName: String
    @Binding var open: Bool

    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            if open { expanded } else {
                Label("Last time", systemImage: "clock.arrow.circlepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(open ? "Hide last time" : "Show last time")
    }

    private var expanded: some View {
        let slot = context.scope == "slot"
        let tracking = entry.trackingKind
        func text(_ sets: [TrainWorkoutSet]) -> String {
            sets.filter { $0.type != "Warmup" }.map { TrainFormat.set($0, tracking: tracking, withUnit: true) }.joined(separator: ", ")
        }
        return VStack(alignment: .leading, spacing: 4) {
            if let last = context.last {
                Group {
                    if slot { Text("Last \(last.workoutName)") } else { Text("Last time · all workouts") }
                }
                .font(.caption2.weight(.bold)).textCase(.uppercase).foregroundStyle(.secondary)
                Text(text(last.sets).isEmpty ? "—" : text(last.sets)).font(.subheadline.weight(.semibold).monospacedDigit())
            } else {
                Text("First time in \(workoutName)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if slot, context.last == nil, let g = context.globalLast {
                Text("Elsewhere · \(g.workoutName): \(text(g.sets))").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if slot, context.sessions >= 2, let best = context.best {
                    Text("Best here \(TrainFormat.set(best, tracking: tracking))")
                }
                if context.globalSessions >= 2, let gb = context.globalBest {
                    Text("All-time \(TrainFormat.set(gb, tracking: tracking))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Consider 82.5 kg × 4 · Add weight", with Why and Apply. Never applied by itself.
private struct TrainSuggestionRow: View {
    let progression: TrainProgression
    let onApply: () -> Void
    @State private var why = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Theme.strength)
                (Text("\(TrainFormat.weightUnit(progression.suggestedWeightKg)) × \(progression.suggestedReps)").bold()
                 + Text(" · \(TrainText.suggestionAction(progression.action))").foregroundColor(.secondary))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Why") { withAnimation { why.toggle() } }
                    .buttonStyle(.borderless)
                    .font(.footnote.weight(.semibold))
                    .tint(Theme.strength)
                Button("Apply", action: onApply)
                    .buttonStyle(.glassProminent)
                    .tint(Theme.strength)
                    .controlSize(.small)
            }
            if why {
                Text(TrainText.progressionReason(progression)).font(.footnote)
                Text("A suggestion — nothing changes unless you apply it.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Theme.strength.opacity(0.1))
    }
}

/// The floating rest countdown with −15 / +15 / Skip.
private struct TrainRestBar: View {
    @State private var session = TrainActiveSession.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let end = session.restEndsAt ?? ctx.date
            let remaining = max(0, end.timeIntervalSince(ctx.date))
            let total = Double(max(session.restTotal, 1))
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Theme.run.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: CGFloat(remaining / total))
                        .stroke(Theme.run, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.5), value: remaining)
                    Image(systemName: "timer").font(.caption.weight(.bold)).foregroundStyle(Theme.run)
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Durations.clock(remaining.rounded(.up)))
                        .font(.title3.weight(.bold).monospacedDigit())
                    Text(session.restLabel ?? String(localized: "Rest"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("−15") { session.adjustRest(by: -15) }.buttonStyle(.glass).accessibilityLabel("Minus 15 seconds")
                Button("+15") { session.adjustRest(by: 15) }.buttonStyle(.glass).accessibilityLabel("Plus 15 seconds")
                Button("Skip") { session.stopRest() }.buttonStyle(.glassProminent).tint(Theme.run)
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: .capsule)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Sheets

/// Set type and RPE for one set.
private struct TrainSetOptionsSheet: View {
    let entryId: String
    let setId: String
    @State private var session = TrainActiveSession.shared
    @Environment(\.dismiss) private var dismiss
    private let rpeValues: [Double] = [6, 6.5, 7, 7.5, 8, 8.5, 9, 9.5, 10]

    var body: some View {
        NavigationStack {
            if let entry = session.entry(entryId), let index = entry.sets.firstIndex(where: { $0.id == setId }) {
                let set = entry.sets[index]
                let label = TrainFormat.setLabels(entry.sets)[index]
                Form {
                    Section("Type") {
                        Picker("Set type", selection: Binding(get: { set.type }, set: { v in session.patchSet(entryId: entryId, setId: setId) { $0.type = v } })) {
                            ForEach(TrainText.setTypes, id: \.self) { Text(TrainText.setType($0)).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                chip("—", selected: set.rpe == nil) { session.patchSet(entryId: entryId, setId: setId) { $0.rpe = nil } }
                                ForEach(rpeValues, id: \.self) { v in
                                    chip(Units.trim(v, 1), selected: set.rpe == v) { session.patchSet(entryId: entryId, setId: setId) { $0.rpe = v } }
                                }
                            }
                        }
                    } header: { Text("RPE") } footer: { Text("Effort: 10 means nothing left in the tank.") }
                    Section {
                        Button("Delete set", role: .destructive) {
                            session.removeSet(entryId: entryId, setId: setId)
                            dismiss()
                        }
                    }
                }
                .navigationTitle("Set \(label)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            } else {
                ContentUnavailableView("Set removed", systemImage: "trash")
            }
        }
        .presentationDetents([.medium])
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { TrainHaptics.tick(); action() }) {
            Text(text).font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(minWidth: 40, minHeight: 36)
                .padding(.horizontal, 6)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Theme.strength : Color(.tertiarySystemFill), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Notes, rest, tools, history and order for one exercise.
private struct TrainExerciseMenuSheet: View {
    let entry: TrainWorkoutExercise
    let workoutName: String
    let index: Int
    let count: Int
    let onWarmups: () -> Void
    let onPlates: () -> Void
    let onReplace: () -> Void

    @State private var session = TrainActiveSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var notes = ""
    private let restPresets = [0, 30, 60, 90, 120, 150, 180, 240, 300]

    var body: some View {
        NavigationStack {
            Form {
                Section("Notes") {
                    TextField("Cues, seat height, grip…", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section("Rest timer") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(restPresets, id: \.self) { s in
                                let selected = (entry.restSeconds ?? TrainActiveSession.defaultRest) == s
                                Button {
                                    TrainHaptics.tick()
                                    session.setRest(entryId: entry.id, seconds: s)
                                } label: {
                                    Text(s == 0 ? String(localized: "Off") : Durations.clock(Double(s)))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .frame(minWidth: 48, minHeight: 36)
                                        .foregroundStyle(selected ? Color.white : Color.primary)
                                        .background(selected ? Theme.strength : Color(.tertiarySystemFill), in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section {
                    if entry.trackingKind == "WeightReps" {
                        Button { close(onWarmups) } label: { Label("Warm-up sets", systemImage: "flame") }
                        Button { close(onPlates) } label: { Label("Plate calculator", systemImage: "circle.grid.2x1") }
                    }
                    if let slot = entry.slotKey {
                        NavigationLink {
                            TrainExerciseDetailView(id: entry.exerciseId, slot: slot, workoutName: workoutName)
                        } label: { Label("History in this workout", systemImage: "clock.arrow.circlepath") }
                    }
                    NavigationLink {
                        TrainExerciseDetailView(id: entry.exerciseId)
                    } label: {
                        Label(entry.slotKey != nil ? "All \(entry.exerciseName) history" : "History & charts", systemImage: "chart.xyaxis.line")
                    }
                }
                Section {
                    Button { close(onReplace) } label: { Label("Replace exercise", systemImage: "arrow.triangle.2.circlepath") }
                    if entry.supersetGroup != nil || index < count - 1 {
                        Button { close { session.toggleSuperset(entryId: entry.id) } } label: {
                            Label(entry.supersetGroup != nil ? "Remove from superset" : "Superset with next",
                                  systemImage: entry.supersetGroup != nil ? "link.badge.plus" : "link")
                        }
                    }
                    if index > 0 {
                        Button { close { session.moveExercise(entryId: entry.id, by: -1) } } label: { Label("Move up", systemImage: "arrow.up") }
                    }
                    if index < count - 1 {
                        Button { close { session.moveExercise(entryId: entry.id, by: 1) } } label: { Label("Move down", systemImage: "arrow.down") }
                    }
                }
                Section {
                    Button(role: .destructive) { close { session.removeExercise(entryId: entry.id) } } label: {
                        Label("Remove exercise", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(entry.exerciseName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { saveNotes(); dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { notes = entry.notes ?? "" }
        .onDisappear { saveNotes() }
    }

    private func saveNotes() {
        if notes.trimmed != (entry.notes ?? "").trimmed { session.setNotes(entryId: entry.id, notes) }
    }

    private func close(_ action: @escaping () -> Void) {
        saveNotes()
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            action()
        }
    }
}

/// "Finish workout?" with totals, unticked-set warning, name and notes.
private struct TrainFinishSheet: View {
    let workout: TrainWorkout
    let totals: TrainActiveSession.Totals
    let onOutcome: (TrainFinishOutcome) -> Void
    let onDiscard: () -> Void

    @State private var session = TrainActiveSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var notes = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        stat("Duration", Durations.clock(Date().timeIntervalSince(workout.startDate)))
                        stat("Volume", "\(TrainFormat.compactWeight(totals.volume)) \(Units.weightUnit)")
                        stat("Sets", "\(totals.done)")
                    }
                }
                if totals.done == 0 {
                    Section { Text("Tick at least one set to finish, or discard the workout.").foregroundStyle(.secondary) }
                } else {
                    let unticked = totals.total - totals.done
                    if unticked > 0 {
                        Section {
                            Label(unticked == 1 ? "1 unticked set will be discarded." : "\(unticked) unticked sets will be discarded.",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Theme.waiting)
                        }
                    }
                    Section("Workout name") { TextField("Workout name", text: $name) }
                    Section("Notes") { TextField("How did it go?", text: $notes, axis: .vertical).lineLimit(3...6) }
                }
                Section {
                    if totals.done > 0 {
                        Button {
                            busy = true
                            Task {
                                let outcome = await session.finish(name: name, notes: notes)
                                busy = false
                                onOutcome(outcome)
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if busy { ProgressView() } else { Text("Finish workout").font(.headline) }
                                Spacer()
                            }
                        }
                        .disabled(busy)
                        .accessibilityIdentifier("train.finish.confirm")
                    }
                    Button("Keep going") { dismiss() }.frame(maxWidth: .infinity)
                    if totals.done == 0 {
                        Button("Discard workout", role: .destructive, action: onDiscard).frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Finish workout?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .onAppear { name = workout.name }
        .interactiveDismissDisabled(busy)
    }

    private func stat(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }
}

/// Optional check-in before a session, each 1–5.
private struct TrainReadinessCard: View {
    let onSave: (TrainReadiness) -> Void
    let onSkip: () -> Void
    @State private var r = TrainReadiness()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Quick check-in").font(.headline)
                Text("Optional · 5 seconds · helps spot patterns later").font(.caption).foregroundStyle(.secondary)
            }
            scale("Energy", $r.energy)
            scale("Overall fatigue", $r.fatigue)
            scale("Leg fatigue", $r.legFatigue)
            scale("Soreness", $r.soreness)
            scale("Motivation", $r.motivation)
            TextField("Anything worth noting? (optional)", text: Binding(get: { r.note ?? "" }, set: { r.note = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Skip", action: onSkip).buttonStyle(.glass)
                Spacer()
                Button("Save") { onSave(r) }.buttonStyle(.glassProminent).tint(Theme.strength)
            }
        }
        .padding(.vertical, 4)
    }

    private func scale(_ title: LocalizedStringKey, _ value: Binding<Int?>) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            ForEach(1...5, id: \.self) { n in
                Button {
                    TrainHaptics.tick()
                    value.wrappedValue = value.wrappedValue == n ? nil : n
                } label: {
                    Text("\(n)").font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .foregroundStyle(value.wrappedValue == n ? Color.white : Color.primary)
                        .background(value.wrappedValue == n ? Theme.strength : Color(.tertiarySystemFill), in: .circle)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Advice after a check-in (suggestions only).
private struct TrainReadinessTips: View {
    let readiness: TrainReadiness
    let legDay: Bool
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Check-in saved", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.ok)
                Spacer()
                Button { onClose() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Close")
            }
            ForEach(tips, id: \.self) { Text($0).font(.subheadline) }
            Text("Suggestions only — not medical advice.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var tips: [String] {
        var out: [String] = []
        if (readiness.legFatigue ?? 0) >= 4 {
            out.append(legDay ? String(localized: "Your legs feel heavy today. Consider keeping loads where they were rather than pushing for more.")
                              : String(localized: "Your legs feel heavy today. Consider reducing sprint and jump volume or taking longer rests."))
        }
        if let e = readiness.energy, e <= 2 { out.append(String(localized: "Energy is low today. A shorter version or a set less still counts.")) }
        if (readiness.soreness ?? 0) >= 4 { out.append(String(localized: "Quite sore today. Warm up longer and leave a rep or two in reserve.")) }
        if let m = readiness.motivation, m <= 2 { out.append(String(localized: "Low motivation days happen. Start with the first exercise and see how it goes.")) }
        if out.isEmpty { out.append(String(localized: "You're good to go. Have a great session.")) }
        return out
    }
}
