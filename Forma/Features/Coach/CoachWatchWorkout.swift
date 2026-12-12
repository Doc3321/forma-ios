import Foundation
#if canImport(WorkoutKit)
import HealthKit
import WorkoutKit
#endif

/// F17 Apple Watch parity: any builder WorkoutDoc (basketball, strength, hybrid, mobility, run, ride) becomes a
/// WorkoutKit custom workout scheduled on the paired watch. Same guards as `RunWatchScheduler` (plan runs keep that
/// path). Basketball steps are named after the drill with the dose ("5-spot 3s · 25 shots"), because the watch has no
/// basketball step types: timed steps get a time goal, everything else is an open step you finish with a lap press.
enum CoachWatchScheduler {
    static var isAvailable: Bool {
        #if canImport(WorkoutKit)
        return true
        #else
        return false
        #endif
    }

    /// Returns a short status line for the UI.
    @MainActor static func schedule(_ doc: WorkoutDoc, date: String) async -> String {
        #if canImport(WorkoutKit)
        guard doc.stepCount > 0 else { return String(localized: "Add at least one step first.") }
        let scheduler = WorkoutScheduler.shared
        var state = await scheduler.authorizationState
        if state == .notDetermined { state = await scheduler.requestAuthorization() }
        switch state {
        case .authorized: break
        case .denied: return String(localized: "FORMA isn't allowed to schedule workouts. Turn it on in Settings › Privacy › Fitness.")
        case .restricted: return String(localized: "Scheduling workouts is restricted on this iPhone.")
        default: return String(localized: "Couldn't get permission to schedule workouts.")
        }
        guard WorkoutScheduler.isSupported else { return String(localized: "Scheduling workouts needs a paired Apple Watch.") }
        guard let workout = CoachWatchWorkout.custom(doc) else { return String(localized: "This workout type can't run on Apple Watch yet.") }
        let plan = WorkoutPlan(.custom(workout))
        var day = DateComponents()
        if let d = DateOnly.parse(date) {
            day = Calendar.current.dateComponents([.year, .month, .day], from: d)
            // Today: a few minutes from now so it shows up at once; another day: 07:00.
            if Calendar.current.isDateInToday(d) {
                let soon = Calendar.current.dateComponents([.hour, .minute], from: Date().addingTimeInterval(120))
                day.hour = soon.hour
                day.minute = soon.minute
            } else {
                day.hour = 7
            }
        }
        await scheduler.schedule(plan, at: day)
        return String(localized: "Sent to your Apple Watch. Find it in the Workout app.")
        #else
        return String(localized: "Apple Watch scheduling isn't available on this device.")
        #endif
    }
}

#if canImport(WorkoutKit)
enum CoachWatchWorkout {
    /// basketball → .basketball, strength/hybrid → .functionalStrengthTraining, mobility → .flexibility,
    /// run → .running, ride → .cycling; falls back to functional strength when the watch can't run the type.
    static func activity(for sport: String) -> HKWorkoutActivityType {
        let wanted: HKWorkoutActivityType = switch sport {
        case "basketball": .basketball
        case "run": .running
        case "ride": .cycling
        case "mobility": .flexibility
        default: .functionalStrengthTraining
        }
        if CustomWorkout.supportsActivity(wanted) { return wanted }
        return .functionalStrengthTraining
    }

    static func location(for sport: String) -> HKWorkoutSessionLocationType {
        sport == "run" || sport == "ride" ? .outdoor : .indoor
    }

    static func custom(_ doc: WorkoutDoc) -> CustomWorkout? {
        let activity = activity(for: doc.sport)
        guard CustomWorkout.supportsActivity(activity) else { return nil }
        var blocks = doc.blocks.filter { !$0.steps.isEmpty }

        // A single-step warm-up / cool-down block maps to the workout's own warm-up / cool-down.
        var warmup: WorkoutStep?
        var cooldown: WorkoutStep?
        if let first = blocks.first, first.kind == "warmup", first.steps.count == 1, (first.repeats ?? 1) <= 1, (first.steps[0].repeats ?? 1) <= 1 {
            warmup = workoutStep(first.steps[0], sport: doc.sport)
            blocks.removeFirst()
        }
        if let last = blocks.last, last.kind == "cooldown", last.steps.count == 1, (last.repeats ?? 1) <= 1, (last.steps[0].repeats ?? 1) <= 1 {
            cooldown = workoutStep(last.steps[0], sport: doc.sport)
            blocks.removeLast()
        }

        var out: [IntervalBlock] = []
        for b in blocks {
            let rounds = max(b.repeats ?? 1, 1)
            if rounds > 1 {
                // Repeated block: every step (its own repeats expanded inline) + the rest between rounds.
                var steps: [IntervalStep] = b.steps.flatMap { expanded($0, sport: doc.sport) }
                if let rest = b.restBetweenS, rest > 0 { steps.append(restStep(rest)) }
                out.append(IntervalBlock(steps: steps, iterations: rounds))
            } else {
                // One round: loose steps share a block; a step with its own repeat (6×400 m + recovery) gets one.
                var loose: [IntervalStep] = []
                for s in b.steps {
                    if let n = s.repeats, n > 1 {
                        if !loose.isEmpty { out.append(IntervalBlock(steps: loose, iterations: 1)); loose = [] }
                        var pair = [interval(s, sport: doc.sport)]
                        if let r = s.recovery { pair.append(IntervalStep(.recovery, step: recoveryStep(r, sport: doc.sport))) }
                        out.append(IntervalBlock(steps: pair, iterations: n))
                    } else {
                        loose.append(contentsOf: expanded(s, sport: doc.sport))
                    }
                }
                if !loose.isEmpty { out.append(IntervalBlock(steps: loose, iterations: 1)) }
            }
        }
        guard !out.isEmpty || warmup != nil || cooldown != nil else { return nil }
        let name = doc.name.trimmed.isEmpty ? WorkoutDoc.sportTitle(doc.sport) : doc.name.trimmed
        return CustomWorkout(activity: activity, location: location(for: doc.sport), displayName: name,
                             warmup: warmup, blocks: out, cooldown: cooldown)
    }

    private static func isRecovery(_ s: WorkoutDocStep) -> Bool { ["recovery", "rest", "cooldown"].contains(s.kind ?? "") }

    private static func interval(_ s: WorkoutDocStep, sport: String) -> IntervalStep {
        IntervalStep(isRecovery(s) ? .recovery : .work, step: workoutStep(s, sport: sport))
    }

    /// A step (and its recovery) repeated `repeat` times, flattened.
    private static func expanded(_ s: WorkoutDocStep, sport: String) -> [IntervalStep] {
        let n = max(s.repeats ?? 1, 1)
        var one = [interval(s, sport: sport)]
        if let r = s.recovery { one.append(IntervalStep(.recovery, step: recoveryStep(r, sport: sport))) }
        return Array(repeating: one, count: n).flatMap { $0 }
    }

    private static func restStep(_ seconds: Int) -> IntervalStep {
        var step = WorkoutStep(goal: .time(Double(seconds), .seconds))
        step.displayName = String(localized: "Rest")
        return IntervalStep(.recovery, step: step)
    }

    static func goal(_ dose: WorkoutDose) -> WorkoutGoal {
        switch dose.kind {
        case .time: return .time(Double(dose.timeS ?? 0), .seconds)
        case .setsTime: return .time(Double((dose.sets ?? 1) * (dose.timeS ?? 0)), .seconds)
        case .distance: return .distance(dose.distanceM ?? 0, .meters)
        // Reps, shots, sets×reps, contacts and open steps end with a lap press on the watch.
        case .reps, .shots, .setsReps, .contacts, .open: return .open
        }
    }

    static func workoutStep(_ s: WorkoutDocStep, sport: String) -> WorkoutStep {
        let g = goal(s.dose)
        var step = WorkoutStep(goal: g)
        if let t = s.target, let p = t.paceSPerKm, p.count == 2, p[0] > 0, p[1] > 0, sport == "run" {
            // Pace range as a speed range (m/s): the slow end of the pace is the low end of the speed.
            let low = Measurement(value: 1000 / max(p[0], p[1]), unit: UnitSpeed.metersPerSecond)
            let high = Measurement(value: 1000 / min(p[0], p[1]), unit: UnitSpeed.metersPerSecond)
            step.alert = SpeedRangeAlert(target: low...high, metric: .current)
        }
        step.displayName = s.watchName
        return step
    }

    static func recoveryStep(_ r: WorkoutDocRecovery, sport: String) -> WorkoutStep {
        var step = WorkoutStep(goal: goal(r.dose))
        step.displayName = String(localized: "Recover · \(r.dose.label)")
        return step
    }
}
#endif
