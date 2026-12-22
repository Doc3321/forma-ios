import Foundation

// JSON models for the Train area. Field names mirror the API's camelCase DTOs
// (api/src/Forma.Api/Modules/Strength/StrengthDtos.cs, WorkoutContext.cs, Programs.cs and
// Modules/Training/TrainingEndpoints.cs). Dates stay as strings (ISO or yyyy-MM-dd) so the local
// workout draft round-trips exactly; use `TrainDates.parse` to read them.

// MARK: - Exercises

struct TrainExercise: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let muscleGroup: String
    let equipment: String
    let isUnilateral: Bool?
    let notes: String?
    let isCustom: Bool?
    let tracking: String?
    let category: String?
    /// Other names it's known by (short names, Hebrew); only in the library list, for searching on the phone.
    var aliases: [String]?

    var trackingKind: String { tracking ?? "WeightReps" }
}

struct TrainPreviousSession: Codable, Sendable, Hashable {
    let workoutId: String
    let date: String
    let sets: [TrainWorkoutSet]
}

struct TrainExerciseSession: Codable, Sendable, Identifiable, Hashable {
    let workoutId: String
    let date: String
    let sets: [TrainWorkoutSet]
    let topWeightKg: Double
    let est1Rm: Double
    let volumeKg: Double
    let workoutName: String
    var id: String { workoutId }
}

struct TrainProgressPoint: Codable, Sendable, Identifiable, Hashable {
    let date: String
    let est1Rm: Double
    let topWeightKg: Double
    let volumeKg: Double
    let maxReps: Int
    let maxDurationSeconds: Int
    var id: String { date }
}

struct TrainRepRecord: Codable, Sendable, Identifiable, Hashable {
    let reps: Int
    let weightKg: Double
    let achievedAt: String
    var id: Int { reps }
}

struct TrainRecommendation: Codable, Sendable {
    struct Detail: Codable, Sendable {
        let suggestedWeightKg: Double
        let suggestedReps: Int
        let rationale: String?
        let action: String?
    }
    let available: Bool
    let recommendation: Detail?
}

// MARK: - Routines (templates) and programs

struct TrainCircuit: Codable, Sendable, Hashable {
    var group: String
    var workSeconds: Int
    var transitionSeconds: Int
    var roundRestSeconds: Int

    static func standard(_ group: String) -> TrainCircuit {
        TrainCircuit(group: group, workSeconds: 40, transitionSeconds: 15, roundRestSeconds: 90)
    }
}

struct TrainTemplateExercise: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let exerciseId: String
    let exerciseName: String
    let muscleGroup: String
    let position: Int
    let supersetGroup: String?
    let targetSets: Int
    let targetRepsMin: Int
    let targetRepsMax: Int
    let targetRpe: Double?
    let restSeconds: Int
    let warmupSets: Int?
    let notes: String?
    let tracking: String?
    let category: String?
    let targetRir: Double?
    let targetWeightKg: Double?
    let tempo: String?
    let targetDurationSeconds: Int?
    let details: JSONValue?
    let slotKey: String?
}

struct TrainTemplate: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let notes: String?
    let folder: String?
    let sortOrder: Int?
    let updatedAt: String?
    let exercises: [TrainTemplateExercise]
    let circuits: [TrainCircuit]?
    let type: String?
    let steps: [JSONValue]?
    let details: JSONValue?
    let runType: String?
    /// Starred: listed first, and kept first when missed sessions are rescheduled.
    let isFavorite: Bool?
    /// Finished workouts from this routine in the last 8 weeks.
    let timesDone: Int?
    let lastDoneOn: String?

    var isRun: Bool { type == "Running" }
    var favorite: Bool { isFavorite ?? false }
    var totalSets: Int { exercises.reduce(0) { $0 + $1.targetSets } }
}

struct TrainProgramExercise: Codable, Sendable, Hashable {
    let exerciseId: String
    let exerciseName: String
    let muscleGroup: String
    let warmupSets: Int
    let targetSets: Int
    let targetRepsMin: Int
    let targetRepsMax: Int
    let restSeconds: Int
    let notes: String?
}

struct TrainProgramRoutine: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let exercises: [TrainProgramExercise]
}

struct TrainProgram: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let slug: String
    let name: String
    let description: String?
    let routines: [TrainProgramRoutine]
}

struct TrainCopyProgramResult: Decodable, Sendable {
    let count: Int?
    let folder: String?
}

// MARK: - Workouts

struct TrainWorkoutSet: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var setNumber: Int
    var type: String            // Warmup | Working | Drop | Failure
    var reps: Int
    var weightKg: Double
    var rpe: Double?
    var rir: Int?
    var isCompleted: Bool
    var completedAt: String?
    var durationSeconds: Int?

    static func blank(_ number: Int, like template: TrainWorkoutSet? = nil) -> TrainWorkoutSet {
        let type: String = {
            guard let t = template?.type, t != "Warmup" else { return "Working" }
            return t
        }()
        return TrainWorkoutSet(id: clientId(), setNumber: number, type: type, reps: template?.reps ?? 0,
                               weightKg: template?.weightKg ?? 0, rpe: nil, rir: nil, isCompleted: false,
                               completedAt: nil, durationSeconds: template?.durationSeconds)
    }
}

struct TrainWorkoutExercise: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var exerciseId: String
    var exerciseName: String
    var muscleGroup: String
    var equipment: String?
    var position: Int
    var supersetGroup: String?
    var restSeconds: Int?
    var notes: String?
    var sets: [TrainWorkoutSet]
    var tracking: String?
    var targetRepsMin: Int?
    var targetRepsMax: Int?
    var targetWeightKg: Double?
    var targetDurationSeconds: Int?
    var slotKey: String?

    var trackingKind: String { tracking ?? "WeightReps" }
    var doneCount: Int { sets.filter(\.isCompleted).count }
}

struct TrainReadiness: Codable, Sendable, Hashable {
    var energy: Int?
    var fatigue: Int?
    var legFatigue: Int?
    var soreness: Int?
    var motivation: Int?
    var note: String?
}

struct TrainWorkout: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var templateId: String?
    var name: String
    var startedAt: String
    var completedAt: String?
    var notes: String?
    var exercises: [TrainWorkoutExercise]
    var readiness: TrainReadiness?

    var startDate: Date { TrainDates.parse(startedAt) ?? Date() }
}

struct TrainWorkoutSummary: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let startedAt: String
    let completedAt: String?
    let exerciseCount: Int
    let completedSets: Int
    let totalVolumeKg: Double
    let exerciseNames: [String]
}

struct TrainNewPr: Codable, Sendable, Identifiable, Hashable {
    let exerciseId: String
    let exerciseName: String
    let kind: String
    let value: Double
    let previousValue: Double
    var id: String { exerciseId + kind }
}

struct TrainPr: Codable, Sendable, Identifiable, Hashable {
    let exerciseId: String
    let exerciseName: String
    let kind: String
    let value: Double
    let achievedAt: String
    var id: String { exerciseId + kind }
}

struct TrainExerciseBest: Codable, Sendable, Hashable {
    let exerciseId: String
    let exerciseName: String
    let muscleGroup: String
    let tracking: String?
    let completedSets: Int
    let volumeKg: Double
    let bestSet: TrainWorkoutSet?
    let est1Rm: Double
}

struct TrainRecap: Codable, Sendable {
    let workoutId: String
    let name: String
    let startedAt: String
    let completedAt: String?
    let durationSeconds: Int
    let totalVolumeKg: Double
    let completedSets: Int
    let totalReps: Int
    let prs: [TrainNewPr]
    let exercises: [TrainExerciseBest]
}

struct TrainCompleteResult: Decodable, Sendable {
    let workoutId: String?
    let completedAt: String?
    let newPrs: [TrainNewPr]?
}

// MARK: - Context ("last time", suggestions) and comparison

struct TrainContextSet: Codable, Sendable, Hashable {
    let weightKg: Double
    let reps: Int
    let durationSeconds: Int?
    let est1Rm: Double
    let date: String
    let workoutName: String
}

struct TrainContextSession: Codable, Sendable, Hashable {
    let workoutId: String
    let date: String
    let workoutName: String
    let sets: [TrainWorkoutSet]
}

struct TrainProgression: Codable, Sendable, Hashable {
    let action: String
    let suggestedWeightKg: Double
    let suggestedReps: Int
    let incrementKg: Double?
    let targetRepsMin: Int
    let targetRepsMax: Int
    let basedOn: String?
    let basedOnWorkout: String
    let topWeightKg: Double
    let reps: [Int]
    let scope: String?
}

struct TrainEntryContext: Codable, Sendable, Hashable {
    let entryId: String
    let exerciseId: String
    let scope: String
    let sessions: Int
    let last: TrainContextSession?
    let best: TrainContextSet?
    let globalLast: TrainContextSession?
    let globalBest: TrainContextSet?
    let globalSessions: Int
    let progression: TrainProgression?
}

struct TrainExerciseComparison: Codable, Sendable, Identifiable, Hashable {
    let entryId: String
    let exerciseId: String
    let name: String
    let tracking: String?
    let change: String
    let now: TrainContextSet?
    let before: TrainContextSet?
    let repsDelta: Int
    let weightDeltaKg: Double
    let durationDelta: Int
    let volumeNow: Double
    let volumeBefore: Double
    let slotRecord: Bool
    let allTimeRecord: Bool
    var id: String { entryId }
}

struct TrainComparison: Codable, Sendable {
    let previousWorkoutId: String?
    let previousDate: String?
    let name: String
    let durationSeconds: Int?
    let previousDurationSeconds: Int?
    let volume: Double
    let previousVolume: Double?
    let sets: Int
    let previousSets: Int?
    let exercises: [TrainExerciseComparison]
}

struct TrainPreferences: Codable, Sendable {
    let progressionIncrementKg: Double?
    let progressionSuggestions: Bool?
    let askReadiness: Bool?
}

// MARK: - Analytics

struct TrainWeekCount: Codable, Sendable, Identifiable, Hashable {
    let weekStart: String
    let workouts: Int
    var id: String { weekStart }
}

struct TrainOverview: Codable, Sendable {
    let trainingDays: [String]
    let workoutsPerWeek: [TrainWeekCount]
    let currentWeekStreak: Int
    let longestWeekStreak: Int
    let totalWorkouts: Int
    let totalVolumeKg: Double
    let workoutsThisWeek: Int
    let setsThisWeek: Int
    let volumeThisWeekKg: Double
}

struct TrainWeeklyVolume: Codable, Sendable, Identifiable, Hashable {
    let weekStart: String
    let totalVolumeKg: Double
    let sets: Int
    let byMuscleGroup: [String: Double]?
    let setsByMuscleGroup: [String: Int]?
    var id: String { weekStart }
}

/// The few dashboard numbers the Move hub shows (GET /api/dashboard). Everything optional: other
/// screens own the rest of that payload.
struct TrainDashboard: Decodable, Sendable {
    struct Distance: Decodable, Sendable { let distanceKm: Double? }
    struct Strength: Decodable, Sendable { let workouts: Int? }
    struct Day: Decodable, Sendable { let date: String?; let hoops: Bool? }
    let runningWeek: Distance?
    let strengthWeek: Strength?
    let ridingWeek: Distance?
    let week: [Day]?
}

// MARK: - Training log (other sports, read only)

struct TrainLogRun: Decodable, Sendable, Identifiable {
    let id: String
    let startedAt: String
    let type: String?
    let distanceKm: Double?
    let durationSeconds: Double?
}

struct TrainLogRide: Decodable, Sendable, Identifiable {
    let id: String
    let startedAt: String
    let distanceKm: Double?
    let durationSeconds: Double?
}

struct TrainLogHoops: Decodable, Sendable, Identifiable {
    let id: String
    let localDate: String
    let title: String
    let kind: String?
    let status: String?
    let makes: Int?
    let attempts: Int?
    let actualMinutes: Int?
    let completedAt: String?
}

// MARK: - Calendar and schedules

struct TrainCalendarItem: Decodable, Sendable, Identifiable, Hashable {
    let date: String
    let source: String                 // schedule | hoops | coach | log
    let scheduleId: String?
    let scheduleName: String?
    let entryId: String?
    let templateId: String?
    let sessionId: String?
    let name: String
    let type: String
    let week: Int?
    let weekLabel: String?
    let deload: Bool?
    let isOptional: Bool
    let isRest: Bool
    let position: Int
    let workoutId: String?
    let completed: Bool?
    let hoopsTemplateId: String?
    let hoopsKind: String?
    let plannedMinutes: Int?
    let state: String
    let plannedFor: String
    let movedFrom: String?
    let movedTo: String?
    let hoopsSessionId: String?
    let minutes: Int?
    let minutesEstimated: Bool?
    let manuallyCompleted: Bool?
    let flexible: Bool?
    let placed: Bool?
    let replacedBy: String?
    let goal: String?
    let notes: String?
    /// The server's "counts toward planned vs done" (older servers don't send it; see `counts`).
    let serverCounts: Bool?
    /// push, pull, legs, core, cardio.
    let muscleGroups: [String]?
    /// Why a skipped session was missed: NoTime, Sick, Injured or Other (Sick and Injured are excused).
    let missReason: String?

    enum CodingKeys: String, CodingKey {
        case date, source, scheduleId, scheduleName, entryId, templateId, sessionId, name, type, week, weekLabel, deload
        case isOptional, isRest, position, workoutId, completed, hoopsTemplateId, hoopsKind, plannedMinutes, state, plannedFor
        case movedFrom, movedTo, hoopsSessionId, minutes, minutesEstimated, manuallyCompleted, flexible, placed, replacedBy
        case goal, notes, muscleGroups, missReason
        case serverCounts = "counts"
    }

    var id: String {
        "\(source)-\(entryId ?? workoutId ?? hoopsSessionId ?? sessionId ?? name)-\(plannedFor)-\(date)-\(position)"
    }
    var isDone: Bool { state == "done" || state == "partial" }
    /// A flexible session not on a day this week: shown as a week-long card, not on a day.
    var isUnplaced: Bool { (flexible ?? false) && !(placed ?? false) }
    /// Counts toward "done of planned": the server's rule when it sends one.
    var counts: Bool {
        if let serverCounts { return serverCounts }
        return source != "log" && !isRest && !isOptional && replacedBy == nil && !["moved", "rest", "unscheduled", "replaced"].contains(state)
    }
    /// Sick or injured: missed for a reason that doesn't count against you.
    var isExcused: Bool { missReason == "Sick" || missReason == "Injured" }
    /// A schedule session that can still be marked missed (one tap, then the rescheduling proposal).
    var canMarkMissed: Bool {
        source == "schedule" && !isRest && entryId != nil && !(flexible ?? false) && workoutId == nil && hoopsSessionId == nil
            && (state == "planned" || state == "missed")
    }
    /// What the rescheduling flow needs to mark this session missed.
    var missTarget: TrainMissTarget? {
        guard canMarkMissed, let entryId else { return nil }
        return TrainMissTarget(entryId: entryId, plannedFor: plannedFor, name: name)
    }
}

struct TrainWeekNote: Codable, Sendable, Hashable {
    var week: Int
    var label: String?
    var deload: Bool
    var notes: String?
}

struct TrainScheduleEntry: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var templateId: String?
    var templateName: String?
    var templateType: String?
    var weekday: String
    var weeks: [Int]?
    var position: Int
    var isOptional: Bool
    var isRest: Bool
    var label: String?
    var hoopsTemplateId: String?
    var hoopsKind: String?
    var plannedMinutes: Int?
    var isFlexible: Bool?
    var slotKey: String?
    var preferredWeekday: String?
}

struct TrainSchedule: Codable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let timeZone: String?
    let startDate: String
    let weeks: Int?
    let endDate: String?
    let isActive: Bool
    let weekNotes: [TrainWeekNote]?
    let entries: [TrainScheduleEntry]
}

struct TrainHoopsTemplate: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String?
    let isAssessment: Bool?
}

// MARK: - Import

struct TrainImportedWorkout: Decodable, Sendable, Identifiable {
    let index: Int
    let name: String
    let type: String?
    let target: String?
    let templateId: String?
    let hoopsTemplateId: String?
    let reused: Bool?
    let nameTaken: Bool?
    let scheduled: Bool?
    var id: Int { index }
}

struct TrainImportIssue: Decodable, Sendable, Hashable {
    let path: String?
    let message: String
}

struct TrainImportConflict: Decodable, Sendable, Hashable {
    struct Existing: Decodable, Sendable, Hashable { let name: String; let source: String? }
    let weekday: String
    let firstDate: String?
    let dates: Int?
    let incoming: [String]?
    let existing: [Existing]?
}

struct TrainImportResult: Decodable, Sendable {
    let saved: Bool
    let name: String?
    let workouts: [TrainImportedWorkout]?
    let scheduleId: String?
    let alreadyScheduled: Bool?
    let startDate: String?
    let weeks: Int?
    let unresolved: [String]?
    let newExercises: [String]?
    let warnings: [TrainImportIssue]?
    let conflicts: [TrainImportConflict]?
    let unresolvedDrills: [String]?
    let newDrills: [String]?
}

// MARK: - Dates

enum TrainDates {
    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return API.parseDate(s)
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    /// yyyy-MM-dd plus `days`.
    static func addDays(_ day: String, _ days: Int) -> String {
        guard let d = DateOnly.parse(day), let n = Calendar.current.date(byAdding: .day, value: days, to: d) else { return day }
        return DateOnly.string(n)
    }

    /// The Monday that starts `day`'s week: ISO weeks run Monday–Sunday, like the coach plan's weeks.
    static func weekStart(_ day: String) -> String {
        guard let d = DateOnly.parse(day) else { return day }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: d) // 1 = Sunday … 7 = Saturday
        return addDays(day, -((weekday + 5) % 7))                                   // Mon → 0 … Sun → 6
    }

    /// The Sunday that keys a flexible ("any day this week") schedule session: the server's ScheduleMath.FlexWeek,
    /// sent back as the unplaced item's `plannedFor`. Not the displayed week (that's `weekStart`, Monday).
    static func flexWeek(_ day: String) -> String {
        guard let d = DateOnly.parse(day) else { return day }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: d) // 1 = Sunday
        return addDays(day, -(weekday - 1))
    }

    /// The local calendar day of an ISO timestamp.
    static func localDay(_ iso: String) -> String {
        if iso.count == 10 { return iso }
        guard let d = parse(iso) else { return String(iso.prefix(10)) }
        return DateOnly.string(d)
    }

    static func format(_ day: String, _ style: Date.FormatStyle) -> String {
        guard let d = DateOnly.parse(day) ?? parse(day) else { return day }
        return d.formatted(style)
    }

    static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func weekdayName(_ day: String) -> String {
        guard let d = DateOnly.parse(day) else { return "" }
        let i = Calendar(identifier: .gregorian).component(.weekday, from: d) - 1
        return weekdays[max(0, min(6, i))]
    }
}
