import Foundation
import SwiftUI

// MARK: - API models (api/src/Forma.Api/Modules/Running, Coaching, Cycling)

struct RunSplitDTO: Decodable, Sendable, Identifiable {
    let index: Int
    let distanceKm: Double
    let durationSeconds: Double
    let avgHeartRate: Int?
    let pace: String?
    let elevationGainM: Double?
    var id: Int { index }
}

struct RunPlanLink: Decodable, Sendable {
    let sessionId: String
    let title: String
    let workout: String?
    let type: String
    let targetDistanceKm: Double
    let feedback: String?
}

/// RunDto: the list endpoint omits trackJson / heartRate / planLink; the detail endpoint fills them.
struct RunActivity: Decodable, Sendable, Identifiable {
    let id: String
    let startedAt: Date
    let type: String
    let distanceKm: Double
    let durationSeconds: Double
    let pace: String?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    let cadenceSpm: Int?
    let elevationGainM: Double?
    let perceivedEffort: Int?
    let notes: String?
    let source: String?
    let plannedSessionId: String?
    let trainingLoad: Double?
    let splits: [RunSplitDTO]?
    let hasTrack: Bool?
    let trackJson: String?
    let planLink: RunPlanLink?
    let gearId: String?
    let heartRate: [[Double]]?
    let externalUrl: String?

    var secondsPerKm: Double? { distanceKm > 0 ? durationSeconds / distanceKm : nil }
    var splitList: [RunSplitDTO] { splits ?? [] }
}

struct RunWeek: Decodable, Sendable, Identifiable {
    let weekStart: String
    let distanceKm: Double
    let runs: Int
    let durationSeconds: Double
    let trainingLoad: Double?
    let longestKm: Double?
    var id: String { weekStart }
}

struct RunPr: Decodable, Sendable, Identifiable {
    let label: String
    let distanceKm: Double
    let seconds: Double
    let pace: String?
    let achievedAt: Date
    let runId: String
    var id: String { label }
}

struct RunRaceGoal: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let distance: String
    let distanceKm: Double
    let targetTimeSeconds: Double?
    let raceDate: String?
    let isAchieved: Bool?
    let predictedSeconds: Double?
}

struct RunPaceRange: Decodable, Sendable {
    let fast: Double
    let slow: Double
    let mid: Double?
}

struct RunPaceZones: Decodable, Sendable {
    let recovery: RunPaceRange
    let easy: RunPaceRange
    let marathon: RunPaceRange
    let threshold: RunPaceRange
    let interval: RunPaceRange
    let repetition: RunPaceRange

    func range(_ key: String) -> RunPaceRange? {
        switch key {
        case "recovery": recovery
        case "easy": easy
        case "marathon": marathon
        case "threshold": threshold
        case "interval": interval
        case "repetition": repetition
        default: nil
        }
    }
}

struct RunPrediction: Decodable, Sendable, Identifiable {
    let distance: String
    let distanceKm: Double
    let seconds: Double
    var id: String { distance }
}

struct RunFitness: Decodable, Sendable {
    let vdot: Double?
    let source: String?
    let zones: RunPaceZones?
    let predictions: [RunPrediction]?
    let basedOnRunAt: Date?
}

/// One workout step: a timed or distance block with an optional pace range (s/km), or a repeat group.
struct RunStep: Decodable, Sendable {
    let kind: String
    let zone: String?
    let distanceKm: Double?
    let durationSeconds: Double?
    let paceFast: Double?
    let paceSlow: Double?
    let repeats: Int?
    let steps: [RunStep]?
    let hrMin: Int?
    let hrMax: Int?
    let rpe: Double?
    let intensity: String?
    let notes: String?
}

struct RunSession: Decodable, Sendable, Identifiable {
    let id: String
    let weekNumber: Int
    let block: String
    let date: String
    let type: String
    let workout: String?
    let title: String
    let description: String?
    let steps: [RunStep]?
    let targetDistanceKm: Double
    let estimatedSeconds: Double
    let status: String
    let completedRunId: String?
    /// run, strength or mobility.
    var category: String? = nil
    /// Why the coach changed it after the plan was made: easier, unwell, holiday, return, moved, repaced.
    var adjustment: String? = nil

    var stepList: [RunStep] { steps ?? [] }
    var isRun: Bool { (category ?? "run") == "run" }
}

struct RunPlanWeek: Decodable, Sendable, Identifiable {
    let weekNumber: Int
    let block: String
    let weekStart: String
    let plannedKm: Double
    let completedKm: Double
    let sessions: [RunSession]
    var id: Int { weekNumber }
}

struct RunPlan: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let goal: String
    let goalDistance: String
    let goalDistanceKm: Double
    let raceDate: String?
    let targetTimeSeconds: Double?
    let startDate: String
    let weeksTotal: Int
    let daysPerWeek: Int?
    let runningDays: [String]?
    let strengthDays: [String]?
    let longRunDay: String?
    let experience: String?
    let vdot: Double?
    let zones: RunPaceZones?
    let status: String?
    let weeks: [RunPlanWeek]
    var difficulty: String? = nil
    var terrain: String? = nil
    var strengthBlocks: Bool? = nil
    var longestRunKm: Double? = nil
    var followsPlanId: String? = nil

    var allSessions: [RunSession] { weeks.flatMap(\.sessions) }
}

struct RunPlanFitness: Decodable, Sendable {
    let vdot: Double
    let source: String
    let zones: RunPaceZones
    let predictions: [RunPrediction]
    let racePace: Double
    var goal: RunGoalPrediction? = nil
}

/// The goal race now and at the end of the plan (a conservative projection on a flat course).
struct RunGoalPrediction: Decodable, Sendable {
    let distance: String
    let distanceKm: Double
    let nowSeconds: Double
    let planEndSeconds: Double
    let planEndVdot: Double
    let targetSeconds: Double?
    let note: String
}

struct RunPlanPreview: Decodable, Sendable {
    let plan: RunPlan
    let fitness: RunPlanFitness
}

struct RunCompletedRun: Decodable, Sendable {
    let id: String
    let distanceKm: Double
    let durationSeconds: Double
    let feedback: String?
}

struct RunSessionDetail: Decodable, Sendable {
    let planId: String
    let planName: String
    let session: RunSession
    let zones: RunPaceZones?
    let completedRun: RunCompletedRun?
    var analysis: RunWorkoutAnalysis? = nil
}

struct RunPlanReview: Decodable, Sendable {
    let adjusted: Bool
    let factor: Double
    let code: String
    let message: String
    let vdotBefore: Double?
    let vdotAfter: Double?
}

struct RunRescheduleResult: Decodable, Sendable {
    let swapped: Bool?
}

struct RunGear: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let initialKm: Double
    let totalKm: Double
    let runs: Int
    let isRetired: Bool
}

struct RunHrZone: Decodable, Sendable, Identifiable {
    let zone: Int
    let minBpm: Int
    let maxBpm: Int
    var id: Int { zone }
}

struct RunHrZones: Decodable, Sendable {
    let maxHeartRate: Int?
    let restingHeartRate: Int?
    let source: String?
    let method: String?
    let zones: [RunHrZone]
}

struct RunZonesOfRun: Decodable, Sendable {
    let seconds: [Double]
    let untrackedSeconds: Double
}

struct RunZoneWeek: Decodable, Sendable, Identifiable {
    let weekStart: String
    let seconds: [Double]
    let untrackedSeconds: Double
    var id: String { weekStart }
}

struct RunZoneDistribution: Decodable, Sendable {
    let zones: RunHrZones
    let weeks: [RunZoneWeek]
    let totalSeconds: [Double]
    let easyShare: Double?
}

struct RideActivity: Decodable, Sendable, Identifiable {
    let id: String
    let startedAt: Date
    let distanceKm: Double
    let durationSeconds: Double
    let avgSpeedKmh: Double
    let maxSpeedKmh: Double?
    let elevationGainM: Double?
    let avgHeartRate: Int?
    let indoor: Bool
    let perceivedEffort: Int?
    let notes: String?
    let hasTrack: Bool?
    let trackJson: String?
    let source: String?
    let externalUrl: String?
}

struct RideWeek: Decodable, Sendable, Identifiable {
    let weekStart: String
    let distanceKm: Double
    let rides: Int
    let durationSeconds: Double
    var id: String { weekStart }
}

// MARK: - Request bodies

struct RunSplitPayload: Encodable {
    let distanceKm: Double
    let durationSeconds: Int
    let avgHeartRate: Int?
    let elevationGainM: Double?
}

/// SaveRunRequest. `track` is [lat, lon, secondsFromStart, elevation|null] per point and marks the run as recorded.
struct RunSavePayload: Encodable {
    var id: String?
    var startedAt: Date
    var type: String
    var distanceKm: Double
    var durationSeconds: Int
    var avgHeartRate: Int?
    var maxHeartRate: Int?
    var cadenceSpm: Int?
    var elevationGainM: Double?
    var perceivedEffort: Int?
    var notes: String?
    var plannedSessionId: String?
    var splits: [RunSplitPayload]?
    var track: [[Double?]]?
    var gearId: String?
    /// One lap per flattened workout step the recorder stepped through (exact step-vs-target analysis).
    var laps: [RunLapPayload]? = nil
}

struct RunLapPayload: Codable, Sendable {
    let step: Int
    let seconds: Int
    let distanceKm: Double
}

struct RideSavePayload: Encodable {
    var id: String?
    var startedAt: Date
    var distanceKm: Double
    var durationSeconds: Int
    var elevationGainM: Double?
    var avgHeartRate: Int?
    var maxSpeedKmh: Double?
    var indoor: Bool
    var perceivedEffort: Int?
    var notes: String?
    var track: [[Double?]]?
}

struct RunCreatePlanPayload: Encodable {
    var goal: String
    var goalDistance: String
    var goalDistanceKm: Double?
    var raceDate: String?
    var planWeeks: Int?
    var targetTimeSeconds: Int?
    var daysPerWeek: Int
    var runningDays: [String]
    var strengthDays: [String]
    var longRunDay: String?
    var baselineWeeklyKm: Double?
    var experience: String
    var recentRaceKm: Double?
    var recentRaceSeconds: Int?
    var easyPaceSecondsPerKm: Int?
    var longestRunKm: Double? = nil
    var difficulty: String? = nil
    var terrain: String? = nil
    var strengthBlocks: Bool = false
}

// MARK: - Copy (web/src/lib/i18n/en.ts, runPro)

enum RunCopy {
    static let types: [String] = ["Easy", "Tempo", "Threshold", "Interval", "Long", "Race", "Recovery"]

    static func typeName(_ t: String) -> String {
        switch t {
        case "Easy": "Easy"
        case "Tempo": "Tempo"
        case "Threshold": "Threshold"
        case "Interval": "Intervals"
        case "Long": "Long run"
        case "Race": "Race"
        case "Recovery": "Recovery"
        default: t
        }
    }

    static func zoneName(_ z: String) -> String {
        switch z {
        case "recovery": "Recovery"
        case "walk": "Walk"
        case "easy": "Easy"
        case "marathon": "Marathon"
        case "threshold": "Threshold"
        case "interval": "Interval"
        case "repetition": "Repetition"
        case "race": "Race pace"
        default: z.capitalized
        }
    }

    static func zoneHint(_ z: String) -> String {
        switch z {
        case "recovery": "Very easy jogging. Between hard reps and the day after hard sessions."
        case "easy": "Conversational. Builds your aerobic engine and makes up most of your week."
        case "marathon": "Steady and strong: the pace you could hold for a marathon."
        case "threshold": "Comfortably hard, about one-hour race effort. Raises the pace you can sustain."
        case "interval": "Hard, around 5K race effort. Short reps that push your VO₂max."
        case "repetition": "Fast and relaxed with full recoveries. Builds speed and running economy."
        default: ""
        }
    }

    static let workouts: [String: String] = [
        "easy": "Easy run", "easy_strides": "Easy run + strides", "recovery": "Recovery run", "long": "Long run",
        "long_progression": "Progressive long run", "long_race_pace": "Long run with race pace", "fartlek": "Fartlek",
        "progression": "Progression run", "hills": "Hill repeats", "tempo": "Tempo run", "cruise": "Threshold intervals",
        "vo2": "Intervals", "speed": "Speed reps", "race_pace": "Race pace session", "sharpener": "Race sharpener",
        "shakeout": "Shakeout", "time_trial": "Time trial", "race": "Race day",
    ]

    static let workoutDescs: [String: String] = [
        "easy": "Relaxed and conversational. Easy days are what make the hard days work.",
        "easy_strides": "Easy running, then a few short, relaxed accelerations to keep your legs quick.",
        "recovery": "Very gentle and short. It's about blood flow, not fitness.",
        "long": "Steady, conversational pace. Time on feet builds your endurance engine.",
        "long_progression": "Start easy and finish the last section at a strong, steady effort.",
        "long_race_pace": "Easy kilometres, then a block at goal race pace on tired legs.",
        "fartlek": "Playful surges: one minute on, one minute easy. Run by feel.",
        "progression": "Start easy and get gradually faster, finishing comfortably hard.",
        "hills": "Short, strong efforts uphill with an easy jog back down. Builds power safely.",
        "tempo": "Comfortably hard: you could say a sentence, not a paragraph.",
        "cruise": "Reps at threshold with short recoveries. Smooth and controlled.",
        "vo2": "Hard but repeatable reps. The last one should feel like you could do one more.",
        "speed": "Short, fast and relaxed. Focus on quick, light form.",
        "race_pace": "Practise your goal pace so it feels familiar on race day.",
        "sharpener": "A few reps at race pace to stay sharp while you taper.",
        "shakeout": "A short easy jog with a few strides to loosen up before race day.",
        "time_trial": "An all-out effort to see how much faster you've become. Warm up well.",
        "race": "Trust the training. Start controlled, settle into goal pace and finish strong.",
    ]

    static func stepKind(_ k: String) -> String {
        switch k {
        case "warmup": "Warm-up"
        case "run": "Run"
        case "interval": "Rep"
        case "hill": "Hill rep"
        case "stride": "Stride"
        case "recovery": "Recovery"
        case "cooldown": "Cool-down"
        case "repeat": "Repeat"
        case "work": "Main set"
        default: k.capitalized
        }
    }

    static func blockHint(_ b: String) -> String {
        switch b {
        case "Base": "Building aerobic fitness and consistency."
        case "Build": "Adding threshold and interval work."
        case "Peak": "Race-specific sessions at your goal pace."
        case "Taper": "Less volume so you arrive fresh."
        default: ""
        }
    }

    static func goalName(_ g: String) -> String {
        switch g {
        case "FiveK": "5K"
        case "TenK": "10K"
        case "HalfMarathon": "Half marathon"
        case "Marathon": "Marathon"
        case "Custom": "Other race"
        case "GetFaster": "Get faster"
        case "BuildBase": "Build a base"
        case "RunFurther": "Run further"
        case "ReturnToRunning": "Path to 5K"
        case "Maintain": "Maintain fitness"
        case "Recovery": "Post-race recovery"
        default: g
        }
    }

    static func planTitle(_ plan: RunPlan) -> String {
        if plan.goal == "RunFurther" || plan.goal == "Recovery" || plan.goal == "Maintain" || plan.goal == "ReturnToRunning" { return plan.name }
        let key = plan.goal == "Race" ? plan.goalDistance : plan.goal
        let name = goalName(key)
        return name.isEmpty ? plan.name : "\(name) plan"
    }

    static func sessionTitle(workout: String?, title: String) -> String {
        if let w = workout, let n = workouts[w] { return n }
        return title
    }

    static func source(_ s: String?) -> String {
        switch s ?? "" {
        case "Manual": "Manual entry"
        case "GpxImport": "GPX import"
        case "FitImport": "FIT import"
        case "Provider": "Connected app"
        case "Recorded": "Recorded with FORMA"
        case "AppleHealth": "Apple Health"
        case "Strava": "Strava"
        case "Garmin": "Garmin"
        default: s ?? ""
        }
    }

    static func feedback(_ f: String) -> String {
        switch f {
        case "OnTarget": "On target"
        case "TooFast": "Faster than planned"
        case "TooSlow": "Slower than planned"
        default: f
        }
    }

    static func feedbackHint(_ f: String, type: String) -> String {
        switch f {
        case "OnTarget": return "Nicely paced — exactly the stimulus the plan wanted."
        case "TooFast":
            return ["Easy", "Recovery", "Long"].contains(type)
                ? "Holding back on easy days is what makes the hard days work."
                : "Strong — but faster than target adds fatigue without extra benefit."
        case "TooSlow": return "Fine on a tired day. Judge effort, not only pace."
        default: return ""
        }
    }

    static func feedbackColor(_ f: String) -> Color {
        switch f {
        case "OnTarget": Color(light: 0x34c759, dark: 0x30d158)
        case "TooFast": Color(light: 0xff9f0a, dark: 0xff9f0a)
        default: Color(light: 0x0a84ff, dark: 0x409cff)
        }
    }

    static func feedbackSymbol(_ f: String) -> String {
        switch f {
        case "OnTarget": "target"
        case "TooFast": "arrow.up"
        default: "arrow.down"
        }
    }

    static func reviewCode(_ code: String, fallback: String) -> String {
        switch code {
        case "no_history": "Not enough training history yet — keep following the plan as written."
        case "low_adherence": "You completed less than about half of the planned distance. The coming weeks are 20% lighter so the plan fits your life — consistency beats volume."
        case "missed_sessions": "You missed some planned running. The coming weeks are trimmed by 10% to keep progression safe."
        case "too_hard": "Sessions are feeling very hard. Volume drops 10% and paces ease slightly so your body can absorb the work."
        case "nudge_up": "You're hitting every session and it feels comfortable. Volume is nudged up 5%."
        case "on_track": "Training is on track. No changes needed — keep it up."
        default: fallback
        }
    }

    static func prLabel(_ l: String) -> String { l }

    static func raceDistance(_ d: String) -> String {
        switch d {
        case "FiveK": "5K"
        case "TenK": "10K"
        case "HalfMarathon": "Half marathon"
        case "Marathon": "Marathon"
        case "Custom": "Custom"
        default: d
        }
    }

    static let safetyNote = "The coach progresses conservatively and is not medical advice. Ease off if something hurts."
    static let hrZoneNames = ["Recovery", "Endurance", "Tempo", "Threshold", "VO₂ max"]
}

// MARK: - Colors

enum RunColors {
    static func type(_ t: String) -> Color {
        switch t {
        case "Easy": Color(light: 0x30b0c7, dark: 0x40c8e0)
        case "Recovery": Color(light: 0x8e8e93, dark: 0x98989d)
        case "Long": Color(light: 0x5e5ce6, dark: 0x7d7aff)
        case "Tempo", "Threshold": Color(light: 0xff9f0a, dark: 0xffb340)
        case "Interval": Color(light: 0xff375f, dark: 0xff4f73)
        case "Race": Color(light: 0x0a84ff, dark: 0x409cff)
        default: Theme.run
        }
    }

    static func zone(_ z: String) -> Color {
        switch z {
        case "recovery", "walk": Color(light: 0x8e8e93, dark: 0x98989d)
        case "easy": Color(light: 0x30b0c7, dark: 0x40c8e0)
        case "marathon": Color(light: 0x34c759, dark: 0x30d158)
        case "race": Color(light: 0x0a84ff, dark: 0x409cff)
        case "threshold": Color(light: 0xff9f0a, dark: 0xffb340)
        case "interval": Color(light: 0xff375f, dark: 0xff4f73)
        case "repetition": Color(light: 0xbf5af2, dark: 0xda8fff)
        default: Color(light: 0x30b0c7, dark: 0x40c8e0)
        }
    }

    static let hrZones: [Color] = [
        Color(light: 0x8e8e93, dark: 0x98989d), Color(light: 0x30b0c7, dark: 0x40c8e0), Color(light: 0x34c759, dark: 0x30d158),
        Color(light: 0xff9f0a, dark: 0xffb340), Color(light: 0xff375f, dark: 0xff4f73),
    ]

    static let block: [String: Color] = [
        "Base": Color(light: 0x30b0c7, dark: 0x40c8e0), "Build": Color(light: 0xff9f0a, dark: 0xffb340),
        "Peak": Color(light: 0xff375f, dark: 0xff4f73), "Taper": Color(light: 0x34c759, dark: 0x30d158),
    ]

    static let pink = Color(light: 0xff375f, dark: 0xff4f73)
    static let purple = Color(light: 0x5e5ce6, dark: 0x7d7aff)
    static let green = Color(light: 0x34c759, dark: 0x30d158)
    static let yellow = Color(light: 0xffd60a, dark: 0xffd60a)
    static let cyan = Color(light: 0x64d2ff, dark: 0x64d2ff)
}

// MARK: - Unit-aware formatting (mirrors web/src/lib/run/pace.ts)

enum RunFmt {
    static let kmPerMile = 1.609344

    @MainActor static var imperial: Bool { Units.imperial }
    @MainActor static var distUnit: String { imperial ? "mi" : "km" }
    @MainActor static var paceUnit: String { imperial ? "/mi" : "/km" }
    @MainActor static var speedUnit: String { imperial ? "mph" : "km/h" }
    @MainActor static var splitKm: Double { imperial ? kmPerMile : 1 }

    @MainActor static func toUnit(_ km: Double) -> Double { imperial ? km / kmPerMile : km }
    @MainActor static func fromUnit(_ v: Double) -> Double { imperial ? v * kmPerMile : v }

    /// Distance number in the user's unit with fixed decimals.
    @MainActor static func dist(_ km: Double, _ digits: Int = 2) -> String {
        String(format: "%.\(max(0, digits))f", toUnit(km))
    }

    /// Pace (m:ss per unit) from seconds per km.
    @MainActor static func pace(_ secondsPerKm: Double?) -> String {
        guard let s = secondsPerKm, s > 0, s.isFinite else { return "–:––" }
        return mmss(imperial ? s * kmPerMile : s)
    }

    @MainActor static func range(fast: Double, slow: Double) -> String {
        "\(pace(fast))–\(pace(slow))"
    }

    @MainActor static func speed(secondsPerKm: Double) -> String {
        guard secondsPerKm > 0 else { return "–" }
        return String(format: "%.1f", toUnit(3600 / secondsPerKm))
    }

    @MainActor static func speed(kmh: Double) -> String { String(format: "%.1f", toUnit(kmh)) }

    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "–:––" }
        let s = max(0, Int(seconds.rounded()))
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    /// "45 min" or "1:20 h".
    static func shortDuration(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 60 { return "\(m) min" }
        return "\(m / 60):\(String(format: "%02d", m % 60)) h"
    }

    /// "h:mm:ss", "m:ss" or plain minutes → seconds (web parseDuration).
    static func parseDuration(_ value: String) -> Int? {
        let raw = value.trimmed
        if raw.isEmpty { return nil }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
        if parts.contains(where: { $0 == nil || ($0 ?? 0) < 0 }) { return nil }
        let p = parts.compactMap { $0 }
        let total: Double
        switch p.count {
        case 3: total = p[0] * 3600 + p[1] * 60 + p[2]
        case 2: total = p[0] * 60 + p[1]
        case 1: total = p[0] * 60
        default: return nil
        }
        let s = Int(total.rounded())
        return s > 0 ? s : nil
    }

    /// Parses "m:ss" (or plain minutes) pace into seconds.
    static func parsePace(_ value: String) -> Int? {
        let parts = value.trimmed.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count > 2 || parts.isEmpty { return nil }
        let nums = parts.map { Double($0) }
        if nums.contains(where: { $0 == nil }) { return nil }
        let n = nums.compactMap { $0 }
        let s = n.count == 2 ? n[0] * 60 + n[1] : n[0] * 60
        return s > 0 ? Int(s.rounded()) : nil
    }

    static func number(_ text: String) -> Double? {
        Double(text.trimmed.replacingOccurrences(of: ",", with: "."))
    }

    static func day(_ dateOnly: String, _ format: Date.FormatStyle) -> String {
        guard let d = DateOnly.parse(dateOnly) else { return dateOnly }
        return d.formatted(format)
    }

    static func dayNumber(_ dateOnly: String) -> String {
        guard let d = DateOnly.parse(dateOnly) else { return "" }
        return "\(Calendar.current.component(.day, from: d))"
    }

    static func addDays(_ dateOnly: String, _ n: Int) -> String {
        guard let d = DateOnly.parse(dateOnly), let r = Calendar.current.date(byAdding: .day, value: n, to: d) else { return dateOnly }
        return DateOnly.string(r)
    }
}

// MARK: - Workout steps (mirrors web/src/lib/run/workout.ts)

struct RunFlatStep {
    let step: RunStep
    var rep: Int? = nil
    var reps: Int? = nil
}

enum RunWorkout {
    static let defaultJogPace = 420.0

    static func flatten(_ steps: [RunStep]) -> [RunFlatStep] {
        var out: [RunFlatStep] = []
        for step in steps {
            if let children = step.steps, !children.isEmpty {
                let reps = max(step.repeats ?? 1, 1)
                for i in 0..<reps {
                    for child in flatten(children) { out.append(RunFlatStep(step: child.step, rep: i + 1, reps: reps)) }
                }
            } else {
                out.append(RunFlatStep(step: step))
            }
        }
        return out
    }

    static func pace(_ s: RunStep) -> Double {
        if let f = s.paceFast, let sl = s.paceSlow, f > 0, sl > 0 { return (f + sl) / 2 }
        return defaultJogPace
    }

    static func seconds(_ s: RunStep) -> Double { s.durationSeconds ?? ((s.distanceKm ?? 0) * pace(s)).rounded() }

    static func zone(_ s: RunStep) -> String {
        if let z = s.zone { return z }
        return s.kind == "recovery" ? "recovery" : "easy"
    }

    static func color(_ s: RunStep) -> Color { RunColors.zone(zone(s)) }

    static func intensity(_ s: RunStep) -> Double {
        let order: [String: Double] = ["recovery": 0.3, "walk": 0.25, "easy": 0.45, "marathon": 0.62, "race": 0.75, "threshold": 0.78, "interval": 0.92, "repetition": 1]
        return order[zone(s)] ?? 0.45
    }

    static func isWork(_ s: RunStep) -> Bool {
        ["interval", "hill", "stride"].contains(s.kind) || (s.kind == "run" && s.zone != nil && s.zone != "easy" && s.zone != "recovery")
    }

    static func main(_ flat: [RunFlatStep]) -> RunStep? {
        if let w = flat.first(where: { isWork($0.step) && $0.step.kind != "stride" }) { return w.step }
        let paced = flat.map(\.step).filter { ($0.paceFast ?? 0) > 0 }
        return paced.max(by: { seconds($0) < seconds($1) })
    }

    static func title(_ s: RunStep) -> String {
        if s.kind == "exercise" { return s.notes ?? "Exercise" }
        if s.kind == "run", let z = s.zone {
            return z == "easy" ? "Easy run" : RunCopy.zoneName(z)
        }
        return RunCopy.stepKind(s.kind)
    }

    @MainActor static func amount(_ s: RunStep) -> String {
        if s.kind == "exercise" { return (s.durationSeconds ?? 0) > 0 ? "\(Int(((s.durationSeconds ?? 0) / 60).rounded())) min" : "" }
        if let d = s.distanceKm, d > 0 {
            if d < 1 && !RunFmt.imperial { return "\(Int((d * 1000).rounded())) m" }
            let whole = d.truncatingRemainder(dividingBy: 1) == 0 && !RunFmt.imperial
            return "\(RunFmt.dist(d, whole ? 0 : 1)) \(RunFmt.distUnit)"
        }
        let sec = s.durationSeconds ?? 0
        if sec < 120 { return "\(Int(sec)) s" }
        return "\(Int((sec / 60).rounded())) min"
    }

    @MainActor static func target(_ s: RunStep, treadmill: Bool = false) -> String {
        if s.kind == "exercise" { return s.intensity ?? "" }
        if s.kind == "hill" { return "hard uphill" }
        guard let f = s.paceFast, let sl = s.paceSlow, f > 0, sl > 0 else { return s.kind == "recovery" ? "easy jog" : "by feel" }
        if treadmill { return "\(RunFmt.speed(secondsPerKm: sl))–\(RunFmt.speed(secondsPerKm: f)) \(RunFmt.speedUnit)" }
        return "\(RunFmt.range(fast: f, slow: sl)) \(RunFmt.paceUnit)"
    }
}

// MARK: - VDOT (mirrors api/Modules/Running/Vdot.cs for the offline calculator)

enum RunVdot {
    private static func vo2(_ mpm: Double) -> Double { -4.6 + 0.182258 * mpm + 0.000104 * mpm * mpm }
    private static func fraction(_ minutes: Double) -> Double {
        0.8 + 0.1894393 * exp(-0.012778 * minutes) + 0.2989558 * exp(-0.1932605 * minutes)
    }

    static func fromPerformance(km: Double, seconds: Double) -> Double {
        guard km > 0, seconds > 0 else { return 0 }
        let minutes = seconds / 60
        return min(85, max(20, vo2(km * 1000 / minutes) / fraction(minutes)))
    }

    static func predict(vdot: Double, km: Double) -> Double {
        var lo = km * 100, hi = km * 1500
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            let minutes = mid / 60
            if vo2(km * 1000 / minutes) / fraction(minutes) > vdot { lo = mid } else { hi = mid }
        }
        return ((lo + hi) / 2).rounded()
    }

    private static func paceAt(_ vdot: Double, _ f: Double) -> Double {
        let v = vdot * f
        let velocity = (-0.182258 + (0.182258 * 0.182258 + 4 * 0.000104 * (v + 4.6)).squareRoot()) / (2 * 0.000104)
        return (60000 / velocity).rounded()
    }

    static func zones(_ vdot: Double) -> [(key: String, fast: Double, slow: Double)] {
        let marathon = (predict(vdot: vdot, km: 42.195) / 42.195).rounded()
        return [
            ("recovery", paceAt(vdot, 0.62), paceAt(vdot, 0.57)),
            ("easy", paceAt(vdot, 0.7), paceAt(vdot, 0.62)),
            ("marathon", marathon - 5, marathon + 5),
            ("threshold", paceAt(vdot, 0.89), paceAt(vdot, 0.86)),
            ("interval", paceAt(vdot, 0.985), paceAt(vdot, 0.965)),
            ("repetition", paceAt(vdot, 1.07), paceAt(vdot, 1.04)),
        ]
    }

    static let raceDistances: [(key: String, km: Double)] = [("5K", 5), ("10K", 10), ("Half marathon", 21.0975), ("Marathon", 42.195)]
}

// MARK: - GPS tracks (mirrors web/src/lib/run/track.ts)

struct RunTrackPoint: Codable, Sendable {
    var lat: Double
    var lon: Double
    var t: Double
    var ele: Double?

    var array: [Double?] { [lat, lon, t, ele] }
}

enum RunTrack {
    static func parse(_ json: String?) -> [RunTrackPoint] {
        guard let json, let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode([[Double?]].self, from: data) else { return [] }
        return raw.compactMap { p in
            guard p.count >= 3, let lat = p[0], let lon = p[1], let t = p[2] else { return nil }
            return RunTrackPoint(lat: lat, lon: lon, t: t, ele: p.count > 3 ? p[3] : nil)
        }
    }

    static func haversineM(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180
        let dLat = (lat2 - lat1) * r, dLon = (lon2 - lon1) * r
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * r) * cos(lat2 * r) * sin(dLon / 2) * sin(dLon / 2)
        return 6371000 * 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }

    static func cumulativeKm(_ pts: [RunTrackPoint]) -> [Double] {
        guard !pts.isEmpty else { return [] }
        var out = [0.0]
        for i in 1..<pts.count {
            out.append(out[i - 1] + haversineM(pts[i - 1].lat, pts[i - 1].lon, pts[i].lat, pts[i].lon) / 1000)
        }
        return out
    }

    /// Pace (s/km) per ~100 m of track, lightly smoothed.
    static func paceSeries(_ pts: [RunTrackPoint], binM: Double = 100) -> [(km: Double, pace: Double)] {
        guard pts.count > 1 else { return [] }
        let km = cumulativeKm(pts)
        var raw: [(km: Double, pace: Double)] = []
        var start = 0
        for i in 1..<pts.count {
            let meters = (km[i] - km[start]) * 1000
            if meters >= binM {
                let secs = pts[i].t - pts[start].t
                if secs > 0 { raw.append((km[i], secs / (meters / 1000))) }
                start = i
            }
        }
        var out: [(km: Double, pace: Double)] = []
        for i in raw.indices {
            let w = raw[max(0, i - 1)...min(raw.count - 1, i + 1)]
            let avg = w.reduce(0) { $0 + $1.pace } / Double(w.count)
            if avg > 120 && avg < 1200 { out.append(((raw[i].km * 100).rounded() / 100, avg)) }
        }
        return out
    }

    static func elevationSeries(_ pts: [RunTrackPoint]) -> [(km: Double, ele: Double)] {
        let km = cumulativeKm(pts)
        var out: [(km: Double, ele: Double)] = []
        var lastKm = -1.0
        for (i, p) in pts.enumerated() {
            guard let e = p.ele else { continue }
            if km[i] - lastKm < 0.05 && i != pts.count - 1 { continue }
            out.append(((km[i] * 100).rounded() / 100, e.rounded()))
            lastKm = km[i]
        }
        return out
    }

    /// Green (fast) → amber → red (slow) relative to the run's own range.
    static func paceColor(_ pace: Double, fast: Double, slow: Double) -> Color {
        let t = slow > fast ? min(max((pace - fast) / (slow - fast), 0), 1) : 0.5
        let stops: [[Double]] = [[52, 199, 89], [255, 214, 10], [255, 69, 58]]
        let seg = t < 0.5 ? 0 : 1
        let local = t < 0.5 ? t / 0.5 : (t - 0.5) / 0.5
        let c = (0..<3).map { stops[seg][$0] + (stops[seg + 1][$0] - stops[seg][$0]) * local }
        return Color(red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255)
    }
}

// MARK: - Plan helpers (mirrors web/src/components/run/plan.tsx)

enum RunPlanMath {
    static func currentWeekIndex(_ weeks: [RunPlanWeek]) -> Int {
        let today = DateOnly.today
        if let i = weeks.firstIndex(where: { $0.weekStart <= today && RunFmt.addDays($0.weekStart, 7) > today }) { return i }
        if let first = weeks.first, first.weekStart > today { return 0 }
        return max(weeks.count - 1, 0)
    }

    static func isCutback(_ weeks: [RunPlanWeek], _ index: Int) -> Bool {
        guard index > 0, index < weeks.count else { return false }
        return weeks[index].block != "Taper" && weeks[index].plannedKm < weeks[index - 1].plannedKm * 0.85
    }

    /// Optional mobility after the long run and runner strength mid-week on rest days.
    static func optionalDays(_ plan: RunPlan, _ week: RunPlanWeek) -> [String: String] {
        var result: [String: String] = [:]
        if week.sessions.contains(where: { $0.type == "Race" }) { return result }
        let runDates = Set(week.sessions.map(\.date))
        let restDays = (0..<7).map { RunFmt.addDays(week.weekStart, $0) }.filter { !runDates.contains($0) && $0 >= plan.startDate }
        let long = week.sessions.first(where: { $0.type == "Long" })
        let mobility = (long.flatMap { l in restDays.first(where: { $0 > l.date }) }) ?? restDays.last
        if let m = mobility { result[m] = "mobility" }
        if (plan.strengthDays ?? []).isEmpty {
            if let s = restDays.first(where: { d in d != mobility && (long == nil || RunFmt.addDays(d, 1) != long?.date) }) { result[s] = "strength" }
        }
        return result
    }
}
