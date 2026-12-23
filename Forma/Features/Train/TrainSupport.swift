import SwiftUI
import UIKit

/// Labels, number formatting and haptics shared by the Train screens (copy from web/src/lib/i18n/en.ts).
enum TrainText {
    static let muscleGroups = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Forearms", "Quads", "Hamstrings",
                               "Glutes", "Calves", "Core", "FullBody", "Other", "Adductors"]
    static let equipmentTypes = ["Barbell", "Dumbbell", "Machine", "Cable", "Bodyweight", "Kettlebell", "Band", "Other"]
    static let trackingTypes = ["WeightReps", "Bodyweight", "Duration"]
    static let setTypes = ["Warmup", "Working", "Drop", "Failure"]
    static let lowerBody: Set<String> = ["Quads", "Hamstrings", "Glutes", "Calves", "Adductors"]

    static func muscle(_ m: String) -> String { m == "FullBody" ? "Full body" : m }

    static func tracking(_ t: String) -> String {
        switch t {
        case "Bodyweight": "Bodyweight"
        case "Duration": "Time"
        default: "Weight × reps"
        }
    }

    static func setType(_ t: String) -> String {
        switch t {
        case "Warmup": "Warm-up"
        case "Drop": "Drop set"
        case "Failure": "Failure"
        default: "Working"
        }
    }

    static func setTypeShort(_ t: String) -> String {
        switch t {
        case "Warmup": "W"
        case "Drop": "D"
        case "Failure": "F"
        default: "•"
        }
    }

    static func setTypeColor(_ t: String) -> Color {
        switch t {
        case "Warmup": Theme.waiting
        case "Drop": .purple
        case "Failure": Theme.urgent
        default: .secondary
        }
    }

    static func prKind(_ k: String) -> String {
        switch k {
        case "OneRepMaxEstimate": "Est. 1RM"
        case "MaxWeight": "Heaviest weight"
        case "MaxReps": "Most reps"
        case "MaxSessionVolume": "Best volume"
        case "MaxDuration": "Longest hold"
        default: k
        }
    }

    static func suggestionAction(_ a: String?) -> String {
        switch a {
        case "increase_weight": "Add weight"
        case "add_reps": "Add a rep"
        case "repeat": "Repeat"
        case "deload": "Back off"
        default: "Suggested"
        }
    }

    @MainActor static func progressionReason(_ p: TrainProgression) -> String {
        let sets = p.reps.map { "\(TrainFormat.weightUnit(p.topWeightKg)) × \($0)" }.joined(separator: ", ")
        let range = "\(p.targetRepsMin)–\(p.targetRepsMax)"
        switch p.action {
        case "increase_weight": return "Last \(p.basedOnWorkout): \(sets). Every set reached the top of \(range) reps."
        case "add_reps": return "Last \(p.basedOnWorkout): \(sets). Inside \(range) reps — add a rep before adding load."
        case "repeat": return "Last \(p.basedOnWorkout): \(sets). Below \(range) reps — keep the same load."
        case "deload": return "Last \(p.basedOnWorkout): \(sets) was very hard and fell short of \(p.targetRepsMin) reps — ease off a little."
        default: return "Based on \(p.basedOnWorkout): \(sets)."
        }
    }

    static func sportColor(_ type: String) -> Color {
        switch type {
        case "Running": Theme.run
        case "Basketball": Theme.hoops
        case "Cardio": Theme.ride
        case "Mobility", "Recovery": .teal
        case "Rest": .secondary
        default: Theme.strength
        }
    }

    static func sportSymbol(_ type: String) -> String {
        switch type {
        case "Running": "figure.run"
        case "Basketball": "basketball.fill"
        case "Cardio": "heart.fill"
        case "Mobility": "figure.flexibility"
        case "Recovery": "leaf.fill"
        case "Rest": "moon.zzz.fill"
        case "Hybrid": "figure.mixed.cardio"
        default: "dumbbell.fill"
        }
    }

    static func planState(_ s: String) -> String {
        switch s {
        case "done": "Done"
        case "partial": "Partly done"
        case "inProgress": "In progress"
        case "skipped": "Skipped"
        case "missed": "Missed"
        case "moved": "Moved"
        case "rest": "Rest"
        case "unscheduled": "Not placed"
        case "replaced": "Replaced"
        default: "Planned"
        }
    }

    static func planStateColor(_ s: String) -> Color {
        switch s {
        case "done", "partial": Theme.ok
        case "inProgress": Theme.strength
        case "missed": Theme.urgent
        case "skipped", "moved", "replaced", "rest": .secondary
        default: Theme.run
        }
    }

    static func setCount(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }
    static func exerciseCount(_ n: Int) -> String { n == 1 ? "1 exercise" : "\(n) exercises" }
}

enum TrainFormat {
    /// "62.5" in the user's unit (no unit suffix).
    @MainActor static func weightNumber(_ kg: Double) -> String { Units.trim(Units.fromKg(kg), 2) }

    /// "62.5 kg" in the user's unit.
    @MainActor static func weightUnit(_ kg: Double) -> String { "\(weightNumber(kg)) \(Units.weightUnit)" }

    /// "12.4k" style big numbers (volume) in the user's unit.
    @MainActor static func compactWeight(_ kg: Double) -> String { compact(Units.fromKg(kg)) }

    static func compact(_ v: Double) -> String {
        if abs(v) >= 1_000_000 { return Units.trim(v / 1_000_000, 1) + "M" }
        if abs(v) >= 10_000 { return Units.trim(v / 1000, 1) + "k" }
        return Units.trim(v, 0)
    }

    /// "80 × 8", "+10 × 12", "× 12" or "1:05" for a set, in display units.
    @MainActor static func set(weightKg: Double, reps: Int, durationSeconds: Int?, tracking: String, withUnit: Bool = false) -> String {
        if tracking == "Duration" { return durationSeconds.map { Durations.clock(Double($0)) } ?? "—" }
        let unit = withUnit ? " \(Units.weightUnit)" : ""
        if tracking == "Bodyweight" { return weightKg > 0 ? "+\(weightNumber(weightKg))\(unit) × \(reps)" : "× \(reps)" }
        return "\(weightNumber(weightKg))\(unit) × \(reps)"
    }

    @MainActor static func set(_ s: TrainWorkoutSet, tracking: String, withUnit: Bool = false) -> String {
        set(weightKg: s.weightKg, reps: s.reps, durationSeconds: s.durationSeconds, tracking: tracking, withUnit: withUnit)
    }

    @MainActor static func set(_ s: TrainContextSet, tracking: String) -> String {
        set(weightKg: s.weightKg, reps: s.reps, durationSeconds: s.durationSeconds, tracking: tracking, withUnit: true)
    }

    @MainActor static func prValue(kind: String, value: Double) -> String {
        switch kind {
        case "MaxDuration": return Durations.clock(value)
        case "MaxReps": return Units.trim(value, 0)
        default: return weightUnit(value)
        }
    }

    /// Labels for a list of sets: working sets 1..n, others a letter.
    static func setLabels(_ sets: [TrainWorkoutSet]) -> [String] {
        var working = 0
        return sets.map { s in
            if s.type == "Working" { working += 1; return "\(working)" }
            return TrainText.setTypeShort(s.type)
        }
    }

    /// Cleans what the user typed into a number cell ("62,5" → 62.5). nil when not a number.
    static func parse(_ raw: String) -> Double? {
        let s = raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s == "." { return 0 }
        return Double(s)
    }
}

@MainActor
enum TrainHaptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thud() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
}

/// Round icon chip used across Train lists.
struct TrainIconChip: View {
    let symbol: String
    var tint: Color = Theme.strength
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: .circle)
            .accessibilityHidden(true)
    }
}

/// First letter of an exercise in a rounded square (the web's ExerciseAvatar).
struct TrainExerciseAvatar: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        Text(String(name.trimmed.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.strength)
            .frame(width: size, height: size)
            .background(Theme.strength.opacity(0.13), in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A numeric stepper row: "Sets   3 − +". A plain number can also be typed: tap it.
struct TrainStepperRow: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...100
    var step: Int = 1
    var format: ((Int) -> String)?

    var body: some View {
        if let format {
            Stepper(value: $value, in: range, step: step) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        } else {
            HStack {
                Text(title)
                Spacer()
                TrainNumberField(value: Double(value), placeholder: "\(value)", decimal: false, done: false) { typed in
                    // Too small (or empty) while typing isn't applied; too large stops at the limit.
                    let n = Int(typed)
                    if n >= range.lowerBound { value = min(n, range.upperBound) }
                }
                .frame(width: 60)
                .accessibilityLabel(title)
                Stepper(title, value: $value, in: range, step: step).labelsHidden()
            }
        }
    }
}

extension UIApplication {
    /// Number pads have no return key: this is their Done.
    func endEditing() { sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

extension View {
    /// Pushes the live workout logger when `isPresented` turns true (after a successful start).
    func trainActiveDestination(_ isPresented: Binding<Bool>) -> some View {
        navigationDestination(isPresented: isPresented) { TrainActiveWorkoutView() }
    }
}

/// Starts a workout (or resumes the one in progress) and reports whether to open the logger.
struct TrainStartBody: Encodable, Sendable {
    var templateId: String?
    var fromWorkoutId: String?
    var programRoutineId: String?
    var name: String?
    var scheduleEntryId: String?
    var plannedFor: String?
    /// A planned coach session: the server opens it with its exercises.
    var coachSessionId: String?
}

@MainActor
enum TrainStarter {
    /// true → push TrainActiveWorkoutView.
    static func start(_ body: TrainStartBody) async -> Bool {
        let session = TrainActiveSession.shared
        await session.refreshActive()
        if session.workout != nil { return true }
        do {
            let workout = try await API.shared.post("/api/workouts/", body, as: TrainWorkout.self)
            session.adopt(workout)
            TrainHaptics.thud()
            Refresh.shared.bump()
            return true
        } catch let e as APIError where e.code == "template_is_run" {
            Toaster.shared.show("Running routines are recorded from Run.", error: true)
        } catch let e as APIError where e.code == "workout_active" {
            // Another workout is running (started on another device or the web): open that one instead.
            await session.refreshActive()
            if session.workout != nil {
                Toaster.shared.show(String(localized: "A workout is already in progress. Finish or discard it first."))
                TrainHaptics.warning()
                return true
            }
            Toaster.shared.show(e.message, error: true)
            TrainHaptics.error()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            TrainHaptics.error()
        }
        return false
    }
}
