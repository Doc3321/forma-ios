import Foundation

// MARK: - Profile & settings (Modules/Users, Modules/Identity)

/// GET/PUT /api/users/me/profile. The PUT takes the same shape back.
struct MoreProfile: Codable, Sendable, Hashable {
    var goals: String?
    var experience: String          // Beginner | Intermediate | Advanced
    var units: String               // Metric | Imperial
    var locale: String              // en | he
    var heightCm: Double?
    var birthDate: String?          // yyyy-MM-dd
    var weeklyWorkoutGoal: Int?
    var targetWeightKg: Double?
    var sharePersonalRecords: Bool
    var shareWorkoutActivity: Bool
    var shareRunningActivity: Bool
    var maxHeartRate: Int?
    var restingHeartRate: Int?

    /// Explicit nulls so clearing a field really clears it on the server.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(goals, forKey: .goals)
        try c.encode(experience, forKey: .experience)
        try c.encode(units, forKey: .units)
        try c.encode(locale, forKey: .locale)
        try c.encode(heightCm, forKey: .heightCm)
        try c.encode(birthDate, forKey: .birthDate)
        try c.encode(weeklyWorkoutGoal, forKey: .weeklyWorkoutGoal)
        try c.encode(targetWeightKg, forKey: .targetWeightKg)
        try c.encode(sharePersonalRecords, forKey: .sharePersonalRecords)
        try c.encode(shareWorkoutActivity, forKey: .shareWorkoutActivity)
        try c.encode(shareRunningActivity, forKey: .shareRunningActivity)
        try c.encode(maxHeartRate, forKey: .maxHeartRate)
        try c.encode(restingHeartRate, forKey: .restingHeartRate)
    }
}

/// GET/PUT /api/users/me/training-preferences.
struct MoreTrainingPrefs: Codable, Sendable, Hashable {
    var progressionIncrementKg: Double?
    var progressionSuggestions: Bool
    var askReadiness: Bool

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(progressionIncrementKg, forKey: .progressionIncrementKg)
        try c.encode(progressionSuggestions, forKey: .progressionSuggestions)
        try c.encode(askReadiness, forKey: .askReadiness)
    }
}

struct MorePasskey: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let createdAt: Date?
}

struct MoreAccessToken: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let prefix: String
    let scopes: [String]
    let status: String              // active | revoked | expired
    let createdAt: Date?
    let lastUsedAt: Date?
    let expiresAt: Date?
    let revokedAt: Date?
}

struct MoreCreatedToken: Decodable, Sendable {
    let token: String
    let accessToken: MoreAccessToken
}

// MARK: - Friends & challenges (Modules/Friends)

struct MoreFriend: Decodable, Sendable, Identifiable, Hashable {
    let userId: String
    let displayName: String
    var id: String { userId }
}

struct MoreFriendRequest: Decodable, Sendable, Identifiable, Hashable {
    let friendshipId: String
    let userId: String
    let displayName: String
    let requestedAt: Date?
    var id: String { friendshipId }
}

struct MoreFeedItem: Decodable, Sendable, Hashable {
    let type: String                // workout | run | pr
    let userId: String
    let displayName: String
    let title: String
    let detail: String
    let at: Date?
    /// Runs: the run id plus kudos / comment counts (friends' Strava runs never appear).
    var itemId: String? = nil
    var kudos: Int? = nil
    var comments: Int? = nil
    var kudoed: Bool? = nil
}

struct MoreSharedPr: Decodable, Sendable, Hashable {
    let userId: String
    let displayName: String
    let exerciseName: String
    let kind: String
    let value: Double
    let achievedAt: Date?
}

struct MoreLeaderRow: Decodable, Sendable, Identifiable, Hashable {
    let userId: String
    let displayName: String
    let value: Double
    let rank: Int
    let isMe: Bool
    var id: String { userId }
}

struct MoreChallenge: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let metric: String              // RunDistanceKm | WorkoutCount | TrainingMinutes
    let startDate: String
    let endDate: String
    let status: String              // Upcoming | Active | Finished
    let creatorId: String
    let myStatus: String            // Invited | Accepted | Declined
    let leaderboard: [MoreLeaderRow]
}

struct MoreInvite: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let code: String
    let expiresAt: Date?
    let used: Bool
}

struct MoreResetCode: Decodable, Sendable, Hashable {
    let code: String
    let expiresAt: Date?
}

// MARK: - Integrations (Modules/Integrations)

struct MoreStravaStatus: Decodable, Sendable, Hashable {
    let configured: Bool
    let connected: Bool
    let athleteName: String?
    let connectedAt: Date?
    let lastSyncAt: Date?
    let syncing: Bool
    let lastError: String?
    let importedCount: Int
}

struct MoreGarminStatus: Decodable, Sendable, Hashable {
    let directConfigured: Bool
    let viaStrava: Bool
}

struct MoreIntegrations: Decodable, Sendable, Hashable {
    let strava: MoreStravaStatus
    let garmin: MoreGarminStatus?
}

struct MoreFitResult: Decodable, Sendable {
    let kind: String?               // Run | Ride | Basketball
    let id: String?
    let outcome: String?
}

// MARK: - Movement media admin (Modules/Movements)

struct MoreMediaAccess: Decodable, Sendable, Hashable {
    let isAdmin: Bool
}

struct MoreCoverageRow: Decodable, Sendable, Identifiable, Hashable {
    let kind: String                // exercise | drill
    let id: String
    let name: String
    let guide: Bool
    let hebrewGuide: Bool
    let verified: Int
    let unverified: Int
    let rejected: Int
    var rowId: String { "\(kind)-\(id)" }
}

struct MoreMedia: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let mediaType: String           // Video | Animation | Lottie | Image | ExternalLink
    let url: String
    let contentType: String?
    let posterUrl: String?
    let thumbnailUrl: String?
    let attribution: String
    let license: String
    let source: String?
    let language: String?
    let side: String?
    let verificationStatus: String  // Verified | Unverified | Rejected
    let lastVerifiedAt: Date?
    let reviewNote: String?
}

struct MoreAdminMedia: Decodable, Sendable, Identifiable, Hashable {
    let kind: String
    let targetId: String
    let targetName: String
    let media: MoreMedia
    var id: String { media.id }
}

// MARK: - Social Studio sources (Modules/Social and the activity endpoints, read loosely)

struct MoreAchievement: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let code: String
    let sport: String               // strength | running | basketball | multi
    let date: String
    let subject: String?
    let value: Double
    let previous: Double?
    let unit: String?
    let sourceType: String?
    let sourceId: String?
    let makes: Double?
    let attempts: Double?
    let previousMakes: Double?
    let previousAttempts: Double?
}

struct MoreStrengthTotals: Decodable, Sendable, Hashable {
    let workouts: Double; let minutes: Double; let sets: Double; let reps: Double; let volumeKg: Double
}
struct MoreRunningTotals: Decodable, Sendable, Hashable {
    let runs: Double; let minutes: Double; let distanceKm: Double; let seconds: Double?; let paceSecondsPerKm: Double?
    let elevationGainM: Double?; let longestKm: Double?
}
struct MoreHoopsTotals: Decodable, Sendable, Hashable {
    let sessions: Double; let minutes: Double; let makes: Double; let attempts: Double; let games: Double?; let gameMinutes: Double?
}
struct MoreDayTotals: Decodable, Sendable, Hashable {
    let date: String; let strengthMinutes: Double; let runMinutes: Double; let hoopsMinutes: Double; let sessions: Double
}
struct MorePeriodTotals: Decodable, Sendable, Hashable {
    let from: String; let to: String; let sessions: Double; let minutes: Double; let activeDays: Double
    let strength: MoreStrengthTotals; let running: MoreRunningTotals; let hoops: MoreHoopsTotals; let days: [MoreDayTotals]
}
struct MoreWeekTotals: Decodable, Sendable, Hashable {
    let weekStart: String; let sessions: Double; let minutes: Double; let makes: Double; let attempts: Double; let distanceKm: Double; let volumeKg: Double
}
struct MoreProgress: Decodable, Sendable, Hashable {
    let current: MorePeriodTotals
    let previous: MorePeriodTotals?
    let weeks: [MoreWeekTotals]
    let weekStreak: Double
}

/// GET /api/workouts/?page=1&pageSize=10
struct MoreWorkoutRow: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let startedAt: String
    let completedAt: String?
    let totalVolumeKg: Double?
    let completedSets: Double?
}

/// GET /api/runs/?page=1&pageSize=20
struct MoreRunRow: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let startedAt: String
    let type: String
    let distanceKm: Double
    let durationSeconds: Double
}

/// GET /api/hoops/sessions?limit=60
struct MoreHoopsRow: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let localDate: String
    let kind: String
    let title: String
    let status: String
    let makes: Double?
    let attempts: Double?
    let actualMinutes: Double?
    let rpe: Double?
}

/// GET /api/workouts/{id}/summary
struct MoreRecap: Decodable, Sendable {
    struct Pr: Decodable, Sendable { let exerciseId: String; let exerciseName: String; let kind: String; let value: Double; let previousValue: Double? }
    struct BestSet: Decodable, Sendable { let reps: Double?; let weightKg: Double?; let durationSeconds: Double? }
    struct Exercise: Decodable, Sendable {
        let exerciseId: String; let exerciseName: String; let muscleGroup: String?; let tracking: String?
        let completedSets: Double?; let volumeKg: Double?; let bestSet: BestSet?; let est1Rm: Double?
    }
    let workoutId: String
    let name: String
    let startedAt: String
    let durationSeconds: Double?
    let totalVolumeKg: Double?
    let completedSets: Double?
    let totalReps: Double?
    let prs: [Pr]?
    let exercises: [Exercise]?
}

/// GET /api/runs/{id}
struct MoreRunDetail: Decodable, Sendable {
    struct Split: Decodable, Sendable { let index: Double; let distanceKm: Double; let durationSeconds: Double }
    let id: String
    let startedAt: String
    let type: String
    let distanceKm: Double
    let durationSeconds: Double
    let elevationGainM: Double?
    let avgHeartRate: Double?
    let maxHeartRate: Double?
    let cadenceSpm: Double?
    let splits: [Split]?
    let hasTrack: Bool?
    let trackJson: String?
}

/// GET /api/nutrition/diary?date=
struct MoreDiaryDay: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let id: String; let meal: String; let itemName: String; let quantity: Double?; let quantityUnit: String?
        let calories: Double; let proteinG: Double; let carbsG: Double; let fatG: Double
    }
    struct Targets: Decodable, Sendable { let proteinG: Double? }
    let date: String
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let entries: [Entry]
    let targets: Targets?
}

// MARK: - Small shared helpers

enum MoreText {
    /// "{n} activities" style placeholder fill.
    static func fill(_ template: String, _ values: [String: String]) -> String {
        var s = template
        for (k, v) in values { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
        return s
    }

    static func shortDate(_ dateOnly: String) -> String {
        guard let d = DateOnly.parse(dateOnly) else { return dateOnly }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    static func longDate(_ dateOnly: String) -> String {
        guard let d = DateOnly.parse(dateOnly) else { return dateOnly }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func initial(_ name: String) -> String {
        String(name.trimmed.prefix(1)).uppercased()
    }

    static func number(_ v: Double, _ digits: Int = 0) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}

/// Multipart form posts with optional files (the shared `API.upload` always needs exactly one file).
enum MoreMultipart {
    struct File { let field: String; let name: String; let mime: String; let data: Data }

    @discardableResult
    static func post(_ path: String, fields: [String: String], files: [File]) async throws -> Data {
        let boundary = "forma-\(UUID().uuidString)"
        var r = API.shared.request("POST", path)
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        for (k, v) in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8))
        }
        for f in files {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(f.field)\"; filename=\"\(f.name)\"\r\nContent-Type: \(f.mime)\r\n\r\n".utf8))
            body.append(f.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        r.httpBody = body
        r.timeoutInterval = 180
        return try await API.shared.send(r)
    }
}
