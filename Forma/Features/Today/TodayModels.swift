import Foundation
import Observation
import SwiftUI

// MARK: - Dashboard (GET /api/dashboard)

/// The parts of the dashboard the Today screen shows. Unused fields are simply not decoded.
struct TodayDashboard: Decodable, Sendable {
    struct Training: Decodable, Sendable {
        let hasActiveWorkout: Bool
        let activeWorkoutId: String?
    }

    struct Nutrition: Decodable, Sendable {
        let calories: Double
        let targetCalories: Double
        let proteinG: Double
        let targetProteinG: Double
        let caloriesMin: Double?
        let caloriesMax: Double?
        let showCalories: Bool?
    }

    struct WeekDay: Decodable, Sendable, Identifiable {
        let date: String
        let strength: Bool
        let run: Bool
        let plannedRun: Bool
        let hoops: Bool?
        let ride: Bool?
        var id: String { date }
    }

    struct TrainingWeek: Decodable, Sendable {
        let workoutsThisWeek: Int
        let weeklyGoal: Int?
        let weekStreak: Int
    }

    let today: Training
    let nutrition: Nutrition
    let week: [WeekDay]?
    let trainingWeek: TrainingWeek?
}

// MARK: - Training calendar (GET /api/training/calendar), only what Today needs

struct TodayPlanItem: Decodable, Sendable, Identifiable {
    let date: String
    let source: String              // schedule | hoops | coach | log
    let entryId: String?
    let templateId: String?
    let sessionId: String?
    let name: String
    let type: String?               // TrainingTypeName | Basketball | Rest
    let isRest: Bool?
    let position: Int?
    let workoutId: String?
    let hoopsSessionId: String?
    let plannedMinutes: Double?
    let minutes: Double?
    let state: String               // planned | done | partial | inProgress | skipped | missed | moved | rest | unscheduled | replaced
    let plannedFor: String?

    var id: String { "\(source)-\(entryId ?? workoutId ?? sessionId ?? hoopsSessionId ?? name)-\(date)-\(position ?? 0)" }
    var rest: Bool { isRest ?? false }
    var isPending: Bool { ["planned", "missed", "inProgress"].contains(state) }
    var isDone: Bool { ["done", "partial"].contains(state) || source == "log" }

    var sport: TodaySport {
        if type == "Basketball" { return .hoops }
        if type == "Running" || source == "coach" { return .run }
        if type == "Cycling" || type == "Ride" { return .ride }
        return .gym
    }
}

enum TodaySport: String, CaseIterable, Identifiable {
    case gym, run, ride, hoops
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .gym: Theme.strength
        case .run: Theme.run
        case .ride: Theme.ride
        case .hoops: Theme.hoops
        }
    }

    var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .run: "figure.run"
        case .ride: "bicycle"
        case .hoops: "basketball.fill"
        }
    }

    var label: String {
        switch self {
        case .gym: String(localized: "Gym")
        case .run: String(localized: "Run")
        case .ride: String(localized: "Ride")
        case .hoops: String(localized: "Hoops")
        }
    }

    var startLabel: String {
        switch self {
        case .gym: String(localized: "Start workout")
        case .run: String(localized: "Start run")
        case .ride: String(localized: "Start ride")
        case .hoops: String(localized: "Start session")
        }
    }
}

// MARK: - Notifications

struct TodayNotification: Decodable, Sendable, Identifiable {
    let id: String
    let type: String
    let title: String
    let body: String
    let link: String?
    let createdAt: Date
    let isRead: Bool
}

struct TodayUnreadCount: Decodable, Sendable {
    let count: Int
}

// MARK: - Food bits Today uses (protein tile)

struct TodayDiaryDay: Decodable, Sendable {
    struct Targets: Decodable, Sendable { let proteinG: Double? }
    let proteinG: Double?
    let targets: Targets?
}

struct TodayProteinPreset: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let proteinG: Double
    let position: Int?
}

// MARK: - Body

struct BodyMeasurement: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let measuredOn: String
    let type: String
    let value: Double
    let notes: String?
}

struct BodyTrendPoint: Decodable, Sendable, Identifiable {
    let date: String
    let value: Double
    let rollingAverage: Double
    var id: String { date }
}

struct BodyPhoto: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let takenOn: String
    let pose: String
    let notes: String?
    let sizeBytes: Int?
}

struct BodyStepsDay: Decodable, Sendable, Identifiable {
    let date: String
    let steps: Int
    let source: String?
    let updatedAt: Date?
    var id: String { date }
}

/// Days without an entry are absent: unknown, never zero.
struct BodyStepsResponse: Decodable, Sendable {
    let goal: Int
    let isDefaultGoal: Bool
    let days: [BodyStepsDay]
}

/// Measurement kinds as the API names them. Values are stored metric (kg, cm, %).
enum BodyMeasureType: String, CaseIterable, Identifiable, Hashable {
    case weight = "Weight", bodyFat = "BodyFat", waist = "Waist", chest = "Chest", hips = "Hips", neck = "Neck", shoulders = "Shoulders"
    case leftArm = "LeftArm", rightArm = "RightArm", leftThigh = "LeftThigh", rightThigh = "RightThigh", leftCalf = "LeftCalf", rightCalf = "RightCalf"

    var id: String { rawValue }

    static let checkIn: [BodyMeasureType] = [.weight, .waist, .chest]

    var label: String {
        switch self {
        case .weight: String(localized: "Weight")
        case .bodyFat: String(localized: "Body fat %")
        case .waist: String(localized: "Waist")
        case .chest: String(localized: "Chest")
        case .hips: String(localized: "Hips")
        case .neck: String(localized: "Neck")
        case .shoulders: String(localized: "Shoulders")
        case .leftArm: String(localized: "Left arm")
        case .rightArm: String(localized: "Right arm")
        case .leftThigh: String(localized: "Left thigh")
        case .rightThigh: String(localized: "Right thigh")
        case .leftCalf: String(localized: "Left calf")
        case .rightCalf: String(localized: "Right calf")
        }
    }

    @MainActor var unit: String {
        switch self {
        case .bodyFat: "%"
        case .weight: Units.weightUnit
        default: Units.imperial ? "in" : "cm"
        }
    }

    @MainActor func toDisplay(_ stored: Double) -> Double {
        switch self {
        case .bodyFat: stored
        case .weight: Units.fromKg(stored)
        default: Units.imperial ? stored / 2.54 : stored
        }
    }

    @MainActor func toStored(_ shown: Double) -> Double {
        switch self {
        case .bodyFat: shown
        case .weight: Units.toKg(shown)
        default: Units.imperial ? shown * 2.54 : shown
        }
    }

    @MainActor func display(_ stored: Double) -> String { Units.trim(toDisplay(stored), 1) }
}

/// PUT /api/body/measurements/{id} (upsert by a client-chosen id, so retries never duplicate).
struct BodySaveMeasurement: Encodable {
    let measuredOn: String
    let type: String
    let value: Double
    let notes: String?
}

// MARK: - Day helpers ("yyyy-MM-dd")

enum TodayDay {
    static func add(_ day: String, _ n: Int) -> String {
        guard let d = DateOnly.parse(day), let r = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return DateOnly.string(r)
    }

    /// Monday-first in English, Sunday-first in Hebrew (as the web app).
    static var mondayFirst: Bool { Locale.current.language.languageCode?.identifier != "he" }

    static func weekStart(_ day: String) -> String {
        guard let d = DateOnly.parse(day) else { return day }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: d) - 1   // 0 = Sunday
        let first = mondayFirst ? 1 : 0
        return add(day, -((weekday - first + 7) % 7))
    }

    static func date(_ day: String) -> Date { DateOnly.parse(day) ?? Date() }

    /// "12 Nov".
    static func short(_ day: String) -> String {
        date(day).formatted(.dateTime.day().month(.abbreviated))
    }

    /// "Tue 12 Nov".
    static func weekdayShort(_ day: String) -> String {
        date(day).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func daysBetween(_ a: String, _ b: String) -> Int {
        Int((abs(date(b).timeIntervalSince(date(a))) / 86_400).rounded())
    }

    static func parseNumber(_ raw: String) -> Double? {
        let s = raw.trimmed.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, let v = Double(s), v.isFinite else { return nil }
        return v
    }
}

// MARK: - Weekly check-in (weight, waist, chest)

struct BodyCheckInDay {
    let day: String
    let values: [BodyMeasureType: BodyMeasurement]
}

struct BodyCheckInWeek: Identifiable {
    let weekStart: String
    let values: [BodyMeasureType: BodyMeasurement]
    var id: String { weekStart }
}

enum BodyCheckIns {
    static func on(_ all: [BodyMeasurement], day: String) -> [BodyMeasureType: BodyMeasurement] {
        var out: [BodyMeasureType: BodyMeasurement] = [:]
        for type in BodyMeasureType.checkIn {
            if let m = all.first(where: { $0.type == type.rawValue && $0.measuredOn == day }) { out[type] = m }
        }
        return out
    }

    static func latest(_ all: [BodyMeasurement]) -> BodyCheckInDay? {
        let types = Set(BodyMeasureType.checkIn.map(\.rawValue))
        guard let day = all.filter({ types.contains($0.type) }).map(\.measuredOn).max() else { return nil }
        return BodyCheckInDay(day: day, values: on(all, day: day))
    }

    /// The last `count` weeks ending with this week, newest first; a week without a reading stays empty.
    static func weeks(_ all: [BodyMeasurement], today: String, count: Int = 8) -> [BodyCheckInWeek] {
        let current = TodayDay.weekStart(today)
        return (0..<count).map { i -> BodyCheckInWeek in
            let start = TodayDay.add(current, -7 * i)
            let end = TodayDay.add(start, 6)
            var values: [BodyMeasureType: BodyMeasurement] = [:]
            for type in BodyMeasureType.checkIn {
                let inWeek = all.filter { $0.type == type.rawValue && $0.measuredOn >= start && $0.measuredOn <= end }
                if let newest = inWeek.max(by: { $0.measuredOn < $1.measuredOn }) { values[type] = newest }
            }
            return BodyCheckInWeek(weekStart: start, values: values)
        }
    }
}

/// The three check-in series, loaded together.
@MainActor @Observable
final class BodyCheckInStore {
    let weight = Resource<[BodyMeasurement]>("/api/body/measurements?type=Weight")
    let waist = Resource<[BodyMeasurement]>("/api/body/measurements?type=Waist")
    let chest = Resource<[BodyMeasurement]>("/api/body/measurements?type=Chest")

    /// Filtered by type too, so a mixed list (demo data) never puts a waist in the weight column.
    var all: [BodyMeasurement] {
        (weight.value ?? []).filter { $0.type == "Weight" } + (waist.value ?? []).filter { $0.type == "Waist" } + (chest.value ?? []).filter { $0.type == "Chest" }
    }

    var loaded: Bool { weight.value != nil || waist.value != nil || chest.value != nil }

    func load() async {
        await weight.load()
        await waist.load()
        await chest.load()
    }
}
