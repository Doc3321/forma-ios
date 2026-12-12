import SwiftUI
#if canImport(WorkoutKit)
import HealthKit
import WorkoutKit
#endif

/// The pace-update rule: suggested only after a consistent pattern across several hard sessions; accept or decline.
struct RunPaceSuggestionCard: View {
    let planId: String
    @State private var suggestion: RunPaceSuggestion?
    @State private var busy = false
    @State private var refresh = Refresh.shared

    var body: some View {
        Group {
            if let s = suggestion {
                Card(tint: s.direction == "faster" ? RunColors.green : Theme.run) {
                    Label(s.direction == "faster" ? "Time for faster paces" : "Ease your paces a little",
                          systemImage: s.direction == "faster" ? "bolt.fill" : "tortoise.fill")
                        .font(.headline)
                    Text(s.message).font(.subheadline)
                    HStack {
                        paceColumn("Now", s.currentZones)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        paceColumn("New", s.suggestedZones)
                    }
                    Text("VDOT \(Units.trim(s.currentVdot, 1)) → \(Units.trim(s.suggestedVdot, 1)) · from \(s.sessionsUsed) sessions\(s.sessionsIgnored > 0 ? ", \(s.sessionsIgnored) outliers ignored" : "")")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button { Task { await accept(s) } } label: { Text("Update paces").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).tint(Theme.run)
                        Button { Task { await decline() } } label: { Text("Keep current").frame(maxWidth: .infinity) }
                            .buttonStyle(.glass)
                    }
                    .disabled(busy)
                }
            }
        }
        .task(id: refresh.tick) { await load() }
    }

    @MainActor private func paceColumn(_ title: String, _ z: RunPaceZones) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text("Easy \(RunFmt.range(fast: z.easy.fast, slow: z.easy.slow))").font(.footnote.monospacedDigit())
            Text("Threshold \(RunFmt.range(fast: z.threshold.fast, slow: z.threshold.slow))").font(.footnote.monospacedDigit())
            Text("Interval \(RunFmt.range(fast: z.interval.fast, slow: z.interval.slow))").font(.footnote.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        suggestion = (try? await API.shared.get("/api/coach/plans/\(planId)/pace-suggestion", as: RunPaceSuggestion?.self)) ?? nil
    }

    private func accept(_ s: RunPaceSuggestion) async {
        busy = true
        defer { busy = false }
        await Toaster.shared.run("Paces updated for the coming sessions") {
            _ = try await API.shared.post("/api/coach/plans/\(planId)/pace-suggestion/accept", RunAcceptPacePayload(vdot: s.suggestedVdot), as: RunAdaptationResult.self)
        }
    }

    private func decline() async {
        busy = true
        defer { busy = false }
        await Toaster.shared.run("Keeping your current paces") { try await API.shared.post("/api/coach/plans/\(planId)/pace-suggestion/decline") }
    }
}

/// Real life: holiday, not feeling 100%, back after a break, and the recovery block after race day.
struct RunPlanAdaptations: View {
    let plan: RunPlan
    @State private var holiday = false
    @State private var unwell = false
    @State private var confirmRealign = false
    @State private var confirmRecovery = false

    private var raceDone: Bool {
        guard plan.goal == "Race", let d = plan.raceDate else { return false }
        return d <= DateOnly.today
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Adjust for real life")
            VStack(spacing: 0) {
                row("airplane", Theme.run, "Holiday", "Skip or lighten days away") { holiday = true }
                Divider().padding(.leading, 52)
                row("thermometer.medium", RunColors.pink, "Not feeling 100%", "Ease or rest the next few days") { unwell = true }
                Divider().padding(.leading, 52)
                row("arrow.uturn.forward", RunColors.green, "Back after a break", "Restart gently from today") { confirmRealign = true }
                if raceDone {
                    Divider().padding(.leading, 52)
                    row("bed.double.fill", RunColors.purple, "Start recovery block", "Easy weeks after your race") { confirmRecovery = true }
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .sheet(isPresented: $holiday) { RunHolidaySheet(planId: plan.id) }
        .sheet(isPresented: $unwell) { RunUnwellSheet(planId: plan.id) }
        .confirmationDialog("Rebuild the next week from how long you've been away?", isPresented: $confirmRealign, titleVisibility: .visible) {
            Button("Realign plan") {
                Task {
                    await Toaster.shared.run(nil) {
                        let r = try await API.shared.post("/api/coach/plans/\(plan.id)/realign", EmptyBody(), as: RunAdaptationResult.self)
                        Toaster.shared.show(r.changed > 0 ? "Next week eased: \(r.changed) sessions changed" : "You're on track. Nothing to change.")
                    }
                }
            }
        }
        .confirmationDialog("Close this plan and start easy recovery weeks?", isPresented: $confirmRecovery, titleVisibility: .visible) {
            Button("Start recovery") {
                Task { await Toaster.shared.run("Recovery block started") { _ = try await API.shared.post("/api/coach/plans/\(plan.id)/recovery", EmptyBody(), as: RunPlanIdResult.self) } }
            }
        }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(.white).frame(width: 30, height: 30).background(color, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct RunHolidaySheet: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var from = Date()
    @State private var to = Calendar.current.date(byAdding: .day, value: 6, to: Date()) ?? Date()
    @State private var keepRunning = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("From", selection: $from, in: Date()..., displayedComponents: .date)
                DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                Toggle("I'll still run a little", isOn: $keepRunning)
                Text(keepRunning ? "Sessions in those days become short easy runs." : "Sessions in those days are skipped. After a week or more away, the first days back are eased.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let error { ErrorBanner(text: error) }
            }
            .navigationTitle("Holiday")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Apply") { Task { await apply() } } }
            }
        }
    }

    private func apply() async {
        do {
            let r = try await API.shared.post("/api/coach/plans/\(planId)/holiday",
                RunHolidayPayload(from: DateOnly.string(from), to: DateOnly.string(to), keepRunning: keepRunning), as: RunAdaptationResult.self)
            Toaster.shared.show("\(r.changed) session\(r.changed == 1 ? "" : "s") adjusted")
            Refresh.shared.bump()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct RunUnwellSheet: View {
    let planId: String
    @Environment(\.dismiss) private var dismiss
    @State private var days = 3
    @State private var sick = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker("How are you?", selection: $sick) {
                    Text("A bit off").tag(false)
                    Text("Sick").tag(true)
                }
                .pickerStyle(.segmented)
                Stepper("For \(days) day\(days == 1 ? "" : "s")", value: $days, in: 1...14)
                Text(sick ? "Running is skipped for those days and the next three are eased. Rest is training too." : "Hard sessions become easy runs and easy runs get shorter.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Not medical advice. If you have a fever or chest symptoms, don't run.").font(.footnote).foregroundStyle(.secondary)
                if let error { ErrorBanner(text: error) }
            }
            .navigationTitle("Not feeling 100%")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Apply") { Task { await apply() } } }
            }
        }
    }

    private func apply() async {
        do {
            let r = try await API.shared.post("/api/coach/plans/\(planId)/unwell", RunUnwellPayload(days: days, sick: sick), as: RunAdaptationResult.self)
            Toaster.shared.show("\(r.changed) session\(r.changed == 1 ? "" : "s") adjusted")
            Refresh.shared.bump()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Watch delivery

/// "Send to watch": schedule on Apple Watch with WorkoutKit, or share the FIT workout file (Garmin, COROS, Wahoo).
struct RunSendToWatch: View {
    let session: RunSession
    @State private var share: RunShareFile?
    @State private var busy = false
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Send to watch")
            HStack(spacing: 10) {
                if RunWatchScheduler.isAvailable {
                    Button { Task { await scheduleApple() } } label: { Label("Apple Watch", systemImage: "applewatch").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                }
                Button { Task { await shareFit() } } label: { Label("FIT file", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .disabled(busy)
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
            Text("The FIT workout opens in Garmin Connect, or copy it to the watch's NewFiles folder over USB.").font(.caption).foregroundStyle(.secondary)
        }
        .runShareSheet($share)
    }

    private func shareFit() async {
        busy = true
        defer { busy = false }
        do {
            let name = "\(session.date) \(RunCopy.sessionTitle(workout: session.workout, title: session.title)).fit"
            share = RunShareFile(url: try await RunFiles.download("/api/coach/sessions/\(session.id)/workout.fit", fileName: name))
        } catch { status = error.localizedDescription }
    }

    private func scheduleApple() async {
        busy = true
        defer { busy = false }
        status = await RunWatchScheduler.schedule(session)
    }
}

/// Builds a WorkoutKit custom workout from the plan's steps and schedules it on the paired Apple Watch.
enum RunWatchScheduler {
    static var isAvailable: Bool {
        #if canImport(WorkoutKit)
        return true
        #else
        return false
        #endif
    }

    /// Returns a short status line for the UI.
    @MainActor static func schedule(_ session: RunSession) async -> String {
        #if canImport(WorkoutKit)
        let scheduler = WorkoutScheduler.shared
        var state = await scheduler.authorizationState
        if state == .notDetermined { state = await scheduler.requestAuthorization() }
        switch state {
        case .authorized: break
        case .denied: return "FORMA isn't allowed to schedule workouts. Turn it on in Settings › Privacy › Fitness."
        case .restricted: return "Scheduling workouts is restricted on this iPhone."
        default: return "Couldn't get permission to schedule workouts."
        }
        guard WorkoutScheduler.isSupported else { return "Scheduling workouts needs a paired Apple Watch." }
        let workout = RunWatchWorkout.custom(session)
        let plan = WorkoutPlan(.custom(workout))
        var day = DateComponents()
        if let d = DateOnly.parse(session.date) {
            day = Calendar.current.dateComponents([.year, .month, .day], from: d)
            day.hour = 7
        }
        await scheduler.schedule(plan, at: day)
        return "Scheduled on your Apple Watch. Find it in the Workout app."
        #else
        return "Apple Watch scheduling isn't available on this device."
        #endif
    }
}

#if canImport(WorkoutKit)
enum RunWatchWorkout {
    static func custom(_ session: RunSession) -> CustomWorkout {
        var steps = session.stepList.filter { $0.kind != "exercise" }
        let warmup = steps.first?.kind == "warmup" ? steps.removeFirst() : nil
        let cooldown = steps.last?.kind == "cooldown" ? steps.removeLast() : nil
        var blocks: [IntervalBlock] = []
        var loose: [IntervalStep] = []
        func flushLoose() {
            if !loose.isEmpty { blocks.append(IntervalBlock(steps: loose, iterations: 1)); loose = [] }
        }
        for s in steps {
            if let children = s.steps, !children.isEmpty {
                flushLoose()
                let inner = children.map { IntervalStep($0.kind == "recovery" || $0.kind == "walk" ? .recovery : .work, step: workoutStep($0)) }
                blocks.append(IntervalBlock(steps: inner, iterations: max(s.repeats ?? 1, 1)))
            } else {
                loose.append(IntervalStep(s.kind == "recovery" || s.kind == "walk" ? .recovery : .work, step: workoutStep(s)))
            }
        }
        flushLoose()
        let name = RunCopy.sessionTitle(workout: session.workout, title: session.title)
        return CustomWorkout(activity: .running, location: .outdoor, displayName: name,
                             warmup: warmup.map(workoutStep), blocks: blocks, cooldown: cooldown.map(workoutStep))
    }

    static func workoutStep(_ s: RunStep) -> WorkoutStep {
        let goal: WorkoutGoal
        if let km = s.distanceKm, km > 0 {
            goal = .distance(km, .kilometers)
        } else if let sec = s.durationSeconds, sec > 0 {
            goal = .time(sec, .seconds)
        } else {
            goal = .open
        }
        var step = WorkoutStep(goal: goal)
        if let fast = s.paceFast, let slow = s.paceSlow, fast > 0, slow > 0, s.kind != "hill" {
            // Pace range as a speed range (m/s): the slow end of the pace is the low end of the speed.
            let low = Measurement(value: 1000 / slow, unit: UnitSpeed.metersPerSecond)
            let high = Measurement(value: 1000 / fast, unit: UnitSpeed.metersPerSecond)
            step.alert = SpeedRangeAlert(target: low...high, metric: .current)
        }
        if s.kind != "exercise" { step.displayName = RunWorkout.title(s) }
        return step
    }
}
#endif
