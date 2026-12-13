import Foundation

// MARK: - Garmin Personal API link (Modules/Garmin, owner only)

/// GET /api/garmin/status. Non-owners get `available: false` and nothing else is meaningful.
struct GarminStatus: Codable, Sendable, Hashable {
    var available: Bool
    var connected: Bool
    var state: String?              // Connected | Expired | Revoked | Error
    var keyLast4: String?
    var keyExpiresOn: String?       // yyyy-MM-dd
    var expiresInDays: Int?
    var expiringSoon: Bool
    var connectedAt: Date?
    var lastTestedAt: Date?
    var lastActivitySyncAt: Date?
    var lastWellnessSyncAt: Date?
    var backfill: String            // None | Pending | Running | Done
    var backfillReachedDate: String?
    var backfillFloorDate: String?
    var activityBackfillDone: Bool
    var importedActivities: Int
    var activitiesStored: Int
    var nightsStored: Int
    var lastError: String?
    var retryAfter: Date?
    var syncRequested: Bool

    var needsNewKey: Bool { state == "Expired" || state == "Revoked" }
    var backfilling: Bool { backfill == "Pending" || backfill == "Running" }
}

struct GarminKeyBody: Encodable, Sendable {
    let apiKey: String
    let expiresOn: String
}

struct GarminTestResult: Codable, Sendable {
    var ok: Bool
    var error: String?
    var status: GarminStatus
}

// MARK: - Personal coach (Modules/Coaching/Personal, /api/coach/me)

struct CoachFactor: Codable, Sendable, Hashable, Identifiable {
    var code: String                // hrv | sleep | rhr | body_battery | load | intensity
    var subScore: Double
    var weight: Double
    var contribution: Double
    var value: Double?
    var baseline: Double?
    var deltaPct: Double?
    var z: Double?
    var baselineDays: Int?
    var unit: String
    var evidence: String
    var id: String { code }
}

struct CoachFlag: Codable, Sendable, Hashable, Identifiable {
    var code: String                // illness_risk | overreaching | load_spike | detraining | no_recent_data
    var severity: String            // alert | watch | info
    var days: Int
    var evidence: String
    var id: String { code }
}

struct CoachReadiness: Codable, Sendable, Hashable {
    var score: Int?
    var band: String
    var confidence: String
    var factors: [CoachFactor]
    var flags: [CoachFlag]
    var missingReason: String?
}

struct CoachProposal: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var kind: String                // rest | swap_easy | shorten | move
    var reason: String
    var sessionId: String
    var sessionTitle: String?
    var sessionType: String
    var sessionDate: String
    var toDate: String?
    var factor: Double?
    var evidence: String
    var readiness: Int?
    var state: String
    var createdAt: Date
}

struct CoachTodaySession: Codable, Sendable, Hashable {
    var id: String
    var date: String
    var title: String
    var workout: String?
    var type: String
    var targetKm: Double
    var status: String
    var adjustment: String?
}

struct CoachSleep: Codable, Sendable, Hashable {
    var minutes: Int
    var score: Int?
    var deepMinutes: Int?
    var lightMinutes: Int?
    var remMinutes: Int?
    var awakeMinutes: Int?
    var targetMinutes: Int
    var usualMinutes: Double?
}

struct CoachHrv: Codable, Sendable, Hashable {
    var lastNight: Int?
    var baseline: Double?
    var avg7: Double?
    var status: String?
}

struct CoachLoad: Codable, Sendable, Hashable {
    var acwr: Double?
    var acwrBand: String
    var acute: Double
    var chronic: Double
    var fitness: Double
    var fatigue: Double
    var form: Double
    var formStatus: String
    var historyDays: Int
}

struct CoachSync: Codable, Sendable, Hashable {
    var connected: Bool
    var state: String?
    var lastActivitySyncAt: Date?
    var lastWellnessSyncAt: Date?
    var backfillDone: Bool
    var stale: Bool
    var lastError: String?
}

/// GET /api/coach/me/today: the morning brief.
struct CoachHrvGate: Decodable, Sendable, Hashable {
    var state: String           // in_band | below | above | insufficient
    var mean7: Double?
    var low: Double?
    var high: Double?
    var validNights7: Int?
    var message: String?
}

struct CoachToday: Decodable, Sendable, Hashable {
    var date: String
    var readiness: CoachReadiness
    var session: CoachTodaySession?
    var proposals: [CoachProposal]
    var sleep: CoachSleep?
    var hrv: CoachHrv?
    var restingHr: Int?
    var restingHrBaseline: Double?
    var bodyBattery: Int?
    var steps: Int?
    var stressAvg: Int?
    var load: CoachLoad
    var headline: String
    var headlineText: String
    var sync: CoachSync
    /// Top-level coach additions (docs/coach-api.md §7); optional until every server has them.
    var narration: String?
    var safety: CoachSafetyCard?
    var coachSessions: [CoachSessionView]?
    var hrvGate: CoachHrvGate?
}

struct CoachTrendDay: Codable, Sendable, Hashable, Identifiable {
    var date: String
    var readiness: Int?
    var hrv: Double?
    var hrvBaseline: Double?
    var hrvLow: Double?
    var hrvHigh: Double?
    var restingHr: Int?
    var restingHrBaseline: Double?
    var sleepMinutes: Int?
    var sleepScore: Int?
    var bodyBattery: Int?
    var load: Double
    var acwr: Double?
    var steps: Int?
    var stressAvg: Int?
    var vo2Max: Double?
    var weightKg: Double?
    var id: String { date }
    var day: Date { API.parseDate(date) ?? .distantPast }
}

struct CoachWeekLoad: Codable, Sendable, Hashable, Identifiable {
    var weekStart: String
    var load: Double
    var runKm: Double
    var sessions: Int
    var hardSessions: Int
    var id: String { weekStart }
    var day: Date { API.parseDate(weekStart) ?? .distantPast }
}

struct CoachTrends: Codable, Sendable, Hashable {
    var days: Int
    var series: [CoachTrendDay]
    var weekly: [CoachWeekLoad]
}

struct CoachPrediction: Codable, Sendable, Hashable, Identifiable {
    var distanceKm: Double
    var fromVo2MaxSeconds: Int?
    var fromRunsSeconds: Int?
    var blendedSeconds: Int?
    var vo2Max: Double?
    var runsVdot: Double?
    var runsWeight: Double
    var basis: String
    var note: String?
    var gapPercent: Double?
    var id: Double { distanceKm }
}

struct CoachRaceGoal: Codable, Sendable, Hashable {
    var name: String
    var distanceKm: Double
    var raceDate: String?
    var daysToGo: Int?
    var targetSeconds: Int?
    var prediction: CoachPrediction
    var gapToTargetSeconds: Int?
    var source: String
}

struct CoachVo2Goal: Codable, Sendable, Hashable {
    var current: Double?
    var change90: Double?
    var target: Double?
    var progress: Double?
    var fitnessAge: Double?
}

struct CoachVolumeGoal: Codable, Sendable, Hashable {
    var thisWeekKm: Double
    var targetKm: Double?
    var targetSource: String
    var last4WeeksAvgKm: Double
    var progress: Double?
}

struct CoachSleepGoal: Codable, Sendable, Hashable {
    var avg7Minutes: Double?
    var targetMinutes: Int
    var nightsMet: Int
    var nightsMeasured: Int
    var avgScore7: Double?
}

struct CoachWeightGoal: Codable, Sendable, Hashable {
    var currentKg: Double?
    var goalKg: Double?
    var goalSource: String?
    var change30Kg: Double?
    var kgToGo: Double?
}

struct CoachHrvTrend: Codable, Sendable, Hashable {
    var avg7: Double?
    var baseline60: Double?
    var slopePerWeek: Double?
    var direction: String
}

struct CoachTargets: Codable, Sendable, Hashable {
    var vo2MaxTarget: Double?
    var weeklyKmTarget: Double?
    var sleepTargetMinutes: Int?
    var morningBriefPush: Bool

    /// Explicit nulls so clearing a target really clears it.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vo2MaxTarget, forKey: .vo2MaxTarget)
        try c.encode(weeklyKmTarget, forKey: .weeklyKmTarget)
        try c.encode(sleepTargetMinutes, forKey: .sleepTargetMinutes)
        try c.encode(morningBriefPush, forKey: .morningBriefPush)
    }
}

struct CoachGoals: Codable, Sendable, Hashable {
    var race: CoachRaceGoal?
    var predictions: [CoachPrediction]
    var vo2Max: CoachVo2Goal
    var volume: CoachVolumeGoal
    var sleep: CoachSleepGoal
    var weight: CoachWeightGoal
    var hrv: CoachHrvTrend
    var targets: CoachTargets
}

struct CoachCorrelation: Codable, Sendable, Hashable, Identifiable {
    var feature: String
    var outcome: String
    var n: Int
    var rho: Double?
    var strength: String
    var significant: Bool
    var enough: Bool
    var evidence: String
    var id: String { feature + outcome }
}

struct CoachGroupInsight: Codable, Sendable, Hashable, Identifiable {
    var feature: String
    var outcome: String
    var enough: Bool
    var evidence: String
    var id: String { feature + outcome }
}

struct CoachIntensity: Codable, Sendable, Hashable {
    var lowSeconds: Int
    var moderateSeconds: Int
    var highSeconds: Int
    var lowShare: Double?
    var verdict: String
    var runs: Int
}

struct CoachDecoupling: Codable, Sendable, Hashable, Identifiable {
    var runId: String
    var date: String
    var decouplingPercent: Double
    var minutes: Int
    var id: String { runId }
    var day: Date { API.parseDate(date) ?? .distantPast }
}

struct CoachEfficiency: Codable, Sendable, Hashable, Identifiable {
    var weekStart: String
    var efficiencyFactor: Double
    var runs: Int
    var id: String { weekStart }
    var day: Date { API.parseDate(weekStart) ?? .distantPast }
}

struct CoachInsights: Codable, Sendable, Hashable {
    var daysAnalysed: Int
    var correlations: [CoachCorrelation]
    var lateWorkouts: [CoachGroupInsight]
    var intensity: CoachIntensity
    var decoupling: [CoachDecoupling]
    var decouplingMedian: Double?
    var efficiency: [CoachEfficiency]
    var efficiencyChangePercent: Double?
    var acwr: Double?
    var acwrBand: String
}

struct CoachHighlight: Codable, Sendable, Hashable, Identifiable {
    var code: String
    var text: String
    var value: Double?
    var id: String { code }
}

/// GET /api/coach/me/week: the weekly review.
struct CoachWeek: Codable, Sendable, Hashable {
    var weekStart: String
    var weekEnd: String
    var complete: Bool
    var runs: Int
    var runKm: Double
    var plannedKm: Double?
    var sessionsDone: Int
    var sessionsPlanned: Int
    var load: Double
    var loadChangePercent: Double?
    var avgReadiness: Double?
    var sleepAvgMinutes: Double?
    var sleepTargetMinutes: Int
    var nightsMet: Int
    var hrvAvg: Double?
    var hrvBaseline: Double?
    var restingHrAvg: Double?
    var hardSessions: Int
    var highlights: [CoachHighlight]
    var focus: String
    var focusText: String
}
