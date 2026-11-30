import Foundation

// Models for the Hoops (basketball) screens. They mirror api/src/Forma.Api/Modules/Basketball/BasketballDtos.cs
// (camelCase JSON, enums as strings). Every field the server may omit or send as null is Optional.

// MARK: - Shared buckets

struct HoopsBucket: Codable, Sendable, Hashable {
    let key: String
    let makes: Int
    let attempts: Int
}

// MARK: - Profile

struct HoopsSkillRating: Codable, Sendable, Hashable {
    let skill: String
    let level: Int
}

struct HoopsProfile: Decodable, Sendable {
    let position: String?
    let dominantHand: String?
    let mainGoal: String?
    let notes: String?
    let ratings: [HoopsSkillRating]?
    let heightCm: Double?
    let weightKg: Double?
    let exists: Bool?
}

struct HoopsProfileInput: Encodable {
    let position: String?
    let dominantHand: String?
    let mainGoal: String?
    let notes: String?
    let ratings: [HoopsSkillRating]
    let heightCm: Double?
}

// MARK: - Library

struct HoopsDrill: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String
    let measure: String
    let category: String?
    let zone: String?
    let description: String?
    let instructions: String?
    let cues: String?
    let progression: String?
    let defaultSets: Int
    let defaultTarget: Int
    let defaultSeconds: Int?
    let defaultRestSeconds: Int?
    let isCustom: Bool
}

struct HoopsDrillInput: Encodable {
    let name: String
    let kind: String
    let measure: String
    let category: String?
    let zone: String?
    let description: String?
    let instructions: String?
    let cues: String?
    let progression: String?
    let defaultSets: Int
    let defaultTarget: Int
    let defaultSeconds: Int?
    let defaultRestSeconds: Int?
}

struct HoopsTemplateItem: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let drillId: String
    let drillName: String
    let measure: String
    let category: String?
    let zone: String?
    let setZones: [String]?
    let sets: Int
    let target: Int
    let seconds: Int?
    let restSeconds: Int?
    let notes: String?
    let instructions: String?
    let cues: String?
    let makesTarget: Int?
    let restMaxSeconds: Int?
    let repRestSeconds: Int?
    let repRestMaxSeconds: Int?
    let distanceMeters: Int?
    let side: String?
    let targetPercent: Int?
    let customCues: String?
    let intent: String?
    let drillKind: String?
    let slotKey: String?
    let section: String?
    let setLabels: [String]?
}

struct HoopsTemplate: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String
    let description: String?
    let plannedMinutes: Int?
    let isAssessment: Bool
    let level: Int?
    let isCustom: Bool
    let items: [HoopsTemplateItem]
    let category: String?
    let intensity: String?
    let intent: String?
    let equipment: [String]?
    let notes: String?
    let isFavorite: Bool?
    let lastDoneOn: String?
    let timesDone: Int?
    let key: String?
    let context: String?

    var favorite: Bool { isFavorite ?? false }
    var plannedShots: Int { items.filter { $0.measure == "Shots" }.reduce(0) { $0 + $1.sets * $1.target } }

    /// Rough length from sets, shots/reps/time and rest (shown when the workout has no planned minutes).
    var estimatedMinutes: Int {
        let seconds = items.reduce(0) { total, i in
            let work = i.measure == "Time" ? (i.seconds ?? 60) : i.target * (i.measure == "Shots" ? 6 : 4)
            return total + i.sets * work + max(0, i.sets - 1) * (i.restSeconds ?? 0) + 60
        }
        return max(5, Int((Double(seconds) / 300).rounded()) * 5)
    }
    var minutes: Int { plannedMinutes ?? estimatedMinutes }
}

struct HoopsTemplateItemInput: Encodable {
    let drillId: String
    let sets: Int
    let target: Int
    let makesTarget: Int?
    let seconds: Int?
    let restSeconds: Int?
    let zone: String?
    let setZones: [String]
    let notes: String?
    let restMaxSeconds: Int?
    let repRestSeconds: Int?
    let repRestMaxSeconds: Int?
    let distanceMeters: Int?
    let side: String?
    let targetPercent: Int?
    let cues: String?
    let intent: String?
    let slotKey: String?
    let section: String?
    let setLabels: [String]?
}

struct HoopsTemplateInput: Encodable {
    let name: String
    let kind: String
    let description: String?
    let plannedMinutes: Int?
    let category: String?
    let intensity: String?
    let intent: String?
    let equipment: [String]
    let notes: String?
    let context: String?
    let items: [HoopsTemplateItemInput]
}

// MARK: - Session summaries and analytics

struct HoopsSessionSummary: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let localDate: String
    let kind: String
    let title: String
    let status: String
    let isAssessment: Bool
    let makes: Int
    let attempts: Int
    let actualMinutes: Int?
    let rpe: Int?
    let completedAt: String?
    let context: String?
    let fatigue: Int?
    let legFatigue: Int?
    let templateId: String?
    let source: String?
}

struct HoopsDrillShots: Decodable, Sendable, Hashable {
    let key: String
    let name: String
    let category: String?
    let makes: Int
    let attempts: Int
    let sessions: Int
}

struct HoopsWeekShots: Decodable, Sendable, Hashable {
    let weekStart: String
    let makes: Int
    let attempts: Int
    let sessions: Int
}

struct HoopsWeekCategoryShots: Decodable, Sendable, Hashable {
    let weekStart: String
    let category: String
    let makes: Int
    let attempts: Int
}

struct HoopsSessionShots: Decodable, Sendable, Hashable {
    let sessionId: String
    let date: String
    let title: String
    let makes: Int
    let attempts: Int
    let context: String?
}

struct HoopsBestSession: Decodable, Sendable, Hashable {
    let category: String
    let sessionId: String
    let date: String
    let makes: Int
    let attempts: Int
}

struct HoopsShootingStats: Decodable, Sendable {
    let makes: Int
    let attempts: Int
    let sessions: Int
    let byZone: [HoopsBucket]
    let byDistance: [HoopsBucket]
    let byCategory: [HoopsBucket]
    let byDrill: [HoopsDrillShots]
    let weekly: [HoopsWeekShots]
    let weeklyByCategory: [HoopsWeekCategoryShots]
    let recentSessions: [HoopsSessionShots]
    let best: [HoopsBestSession]
    let byContext: [HoopsBucket]?
    let bySide: [HoopsBucket]?
}

struct HoopsDrillSessionRow: Decodable, Sendable, Hashable {
    let sessionId: String
    let date: String
    let title: String
    let context: String?
    let makes: Int
    let attempts: Int
    let sets: Int
    let extraSets: Int
    let plannedSets: Int
    let skipped: Bool
    let notes: String?
    let left: HoopsBucket?
    let right: HoopsBucket?
}

struct HoopsDrillHistory: Decodable, Sendable {
    let drillId: String
    let name: String
    let measure: String
    let sessions: Int
    let makes: Int
    let attempts: Int
    let sets: Int
    let left: HoopsBucket?
    let right: HoopsBucket?
    let best: HoopsDrillSessionRow?
    let minAttempts: Int
    let recent: [HoopsDrillSessionRow]
}

struct HoopsAthleticWeek: Decodable, Sendable, Hashable {
    let weekStart: String
    let sessions: Int
    let sets: Int
    let extraSets: Int
    let averageRpe: Double?
    let minutes: Int
}

struct HoopsAthleticSummary: Decodable, Sendable {
    let weeks: [HoopsAthleticWeek]
    let sessions: Int
    let averageRpe: Double?
}

struct HoopsAssessment: Decodable, Sendable, Identifiable, Hashable {
    let sessionId: String
    let date: String
    let title: String
    let makes: Int
    let attempts: Int
    let byCategory: [HoopsBucket]
    var id: String { sessionId }
}

// MARK: - Athletic tests

struct HoopsMetric: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let unit: String
    let category: String
    let lowerIsBetter: Bool
    let decimals: Int
    let protocolText: String?
    let isCustom: Bool
    let latest: Double?
    let latestOn: String?
    let best: Double?
    let count: Int

    enum CodingKeys: String, CodingKey {
        case id, name, unit, category, lowerIsBetter, decimals, isCustom, latest, latestOn, best, count
        case protocolText = "protocol"
    }

    func show(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.\(max(0, min(3, decimals)))f", v)
    }
}

struct HoopsMetricInput: Encodable {
    let name: String
    let unit: String
    let category: String
    let lowerIsBetter: Bool
    let decimals: Int
    let protocolText: String?
    enum CodingKeys: String, CodingKey {
        case name, unit, category, lowerIsBetter, decimals
        case protocolText = "protocol"
    }
}

struct HoopsMeasurement: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let metricId: String
    let value: Double
    let measuredOn: String
    let notes: String?
}

struct HoopsMeasurementInput: Encodable {
    let metricId: String
    let value: Double
    let measuredOn: String
    let notes: String?
}

/// A personal record from the gym log (GET /api/prs/), for the lower-body strength list.
struct HoopsPr: Decodable, Sendable, Hashable {
    let exerciseId: String
    let exerciseName: String
    let kind: String
    let value: Double
    let achievedAt: String
}

// MARK: - Goals and film

struct HoopsGoalProgress: Decodable, Sendable, Hashable {
    let current: Double?
    let target: Double
    let sampleAttempts: Int?
    let achieved: Bool
    let enoughData: Bool
}

struct HoopsGoal: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let title: String
    let type: String
    let category: String?
    let zone: String?
    let metricId: String?
    let target: Double
    let windowDays: Int
    let minAttempts: Int
    let dueOn: String?
    let achievedAt: String?
    let progress: HoopsGoalProgress

    var isDone: Bool { progress.achieved || achievedAt != nil }
}

struct HoopsGoalInput: Encodable {
    let title: String
    let type: String
    let category: String?
    let zone: String?
    let metricId: String?
    let target: Double
    let windowDays: Int?
    let minAttempts: Int?
    let dueOn: String?
    let achieved: Bool?
}

struct HoopsFilmNote: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let date: String
    let title: String
    let body: String?
    let kind: String
    let side: String
    let tags: [String]
    let videoUrl: String?
    let goalId: String?
    let sessionId: String?
    let updatedAt: String?
}

struct HoopsFilmNoteInput: Encodable {
    let date: String
    let title: String
    let body: String?
    let kind: String
    let side: String
    let tags: [String]
    let videoUrl: String?
    let goalId: String?
    let sessionId: String?
}

// MARK: - Overview and calendar

struct HoopsInsight: Decodable, Sendable, Hashable {
    let kind: String
    let code: String
    let values: [String: String]?
}

struct HoopsConsistencyWeek: Decodable, Sendable, Hashable {
    let weekStart: String
    let planned: Int
    let done: Int
}

struct HoopsCompetitiveSetup: Decodable, Sendable, Hashable {
    let scheduleId: String
    let scheduleName: String
    let practiceEntryId: String?
    let practiceName: String?
    let practiceWeekday: String?
}

/// One thing on a day of the shared training calendar (GET /api/training/calendar, and the Hoops overview).
struct HoopsCalendarItem: Decodable, Sendable, Hashable {
    let date: String
    let source: String
    let scheduleId: String?
    let scheduleName: String?
    let entryId: String?
    let templateId: String?
    let sessionId: String?
    let name: String
    let type: String
    let isOptional: Bool?
    let isRest: Bool?
    let position: Int?
    let workoutId: String?
    let completed: Bool?
    let hoopsTemplateId: String?
    let hoopsKind: String?
    let plannedMinutes: Int?
    let state: String?
    let plannedFor: String?
    let movedFrom: String?
    let movedTo: String?
    let hoopsSessionId: String?
    let minutes: Int?
    let flexible: Bool?
    let placed: Bool?
    let variant: String?
    let customFormat: String?
    let goal: String?
    let notes: String?
    let replacedBy: String?
    let manuallyCompleted: Bool?

    var planState: String { state ?? "planned" }
    var plannedDay: String { plannedFor ?? date }
    var isBasketball: Bool { type == "Basketball" }
    var isDone: Bool { planState == "done" || planState == "partial" }
    /// Counted toward "done of planned" (not rest, not the day a session was moved away from).
    var counts: Bool {
        source != "log" && !(isRest ?? false) && !(isOptional ?? false) && replacedBy == nil
            && !["moved", "rest", "unscheduled", "replaced"].contains(planState)
    }
    /// The weekly competitive session that has no day yet this week.
    var unplaced: Bool { (flexible ?? false) && !(placed ?? false) }
    var title: String { (flexible ?? false) && name.isEmpty ? String(localized: "Competitive session") : name }
}

struct HoopsOverview: Decodable, Sendable {
    let hasPlan: Bool
    let hasProfile: Bool
    let legacyPlan: Bool
    let weekStart: String
    let today: [HoopsCalendarItem]
    let next: HoopsCalendarItem?
    let week: [HoopsCalendarItem]
    let weekPlanned: Int
    let weekDone: Int
    let competitive: HoopsCompetitiveSetup?
    let shooting30: [HoopsBucket]
    let makes30: Int
    let attempts30: Int
    let consistency: [HoopsConsistencyWeek]
    let active: HoopsSessionSummary?
    let recent: [HoopsSessionSummary]
    let insights: [HoopsInsight]
    let goals: [HoopsGoal]
}

// MARK: - Slots ("last time") and comparison

struct HoopsSlotSet: Decodable, Sendable, Hashable {
    let makes: Int
    let attempts: Int
    let isExtra: Bool?
}

struct HoopsSlotSession: Decodable, Sendable, Hashable {
    let sessionId: String
    let date: String
    let title: String
    let context: String?
    let makes: Int
    let attempts: Int
    let sets: [HoopsSlotSet]?
    let repSets: Int?
    let extraSets: Int?
}

struct HoopsProgression: Decodable, Sendable, Hashable {
    let action: String
    let code: String
    let suggestedMakes: Int?
    let sessions: Int?
}

struct HoopsSlotHistory: Decodable, Sendable {
    let slotKey: String
    let sessions: [HoopsSlotSession]
    let best: HoopsSlotSession?
    let minAttempts: Int?
    let suggestion: HoopsProgression?
}

struct HoopsItemComparison: Decodable, Sendable, Hashable {
    let itemId: String
    let name: String
    let measure: String
    let makes: Int
    let attempts: Int
    let beforeMakes: Int?
    let beforeAttempts: Int?
    let sets: Int
    let beforeSets: Int?
    let slotBest: Bool
    let overallBest: Bool?
}

struct HoopsComparison: Decodable, Sendable {
    let previousSessionId: String?
    let previousDate: String?
    let previousTitle: String?
    let minutes: Int?
    let previousMinutes: Int?
    let rpe: Int?
    let previousRpe: Int?
    let context: String?
    let previousContext: String?
    let contextDiffers: Bool?
    let makes: Int
    let attempts: Int
    let previousMakes: Int?
    let previousAttempts: Int?
    let items: [HoopsItemComparison]
}

// MARK: - Import (TRAINING_V1)

struct HoopsImportedWorkout: Decodable, Sendable, Hashable {
    let index: Int
    let name: String
    let type: String
    let target: String
    let templateId: String?
    let hoopsTemplateId: String?
    let reused: Bool
    let nameTaken: Bool
    let scheduled: Bool
    let existingId: String?
    let updated: Bool?
}

struct HoopsImportIssue: Decodable, Sendable, Hashable {
    let path: String?
    let message: String
}

struct HoopsImportResult: Decodable, Sendable {
    let saved: Bool
    let name: String
    let workouts: [HoopsImportedWorkout]
    let unresolvedDrills: [String]?
    let newDrills: [String]?
    let unresolved: [String]?
    let warnings: [HoopsImportIssue]?
}
