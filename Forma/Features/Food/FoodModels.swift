import Foundation
import SwiftUI

// MARK: - Meals

/// A diary meal slot. The API sends and expects "Breakfast" | "Lunch" | "Dinner" | "Snack".
enum FoodMeal: String, CaseIterable, Identifiable, Hashable, Sendable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"
    case snack = "Snack"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: String(localized: "Breakfast")
        case .lunch: String(localized: "Lunch")
        case .dinner: String(localized: "Dinner")
        case .snack: String(localized: "Snacks")
        }
    }

    static func title(_ raw: String?) -> String { FoodMeal(rawValue: raw ?? "")?.title ?? (raw ?? "") }

    /// The meal for the time of day (same cut-offs as the web's Add Meal).
    static func forNow(_ now: Date = Date()) -> FoodMeal {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let h = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        return h < 11 ? .breakfast : h < 16 ? .lunch : h < 22 ? .dinner : .snack
    }

    /// The protein-only log uses a slightly earlier snack cut-off (web `mealForTime`).
    static func forProtein(_ now: Date = Date()) -> FoodMeal {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let h = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        return h < 11 ? .breakfast : h < 16 ? .lunch : h < 21.5 ? .dinner : .snack
    }
}

// MARK: - Targets and the day

struct FoodRange: Codable, Sendable, Hashable {
    let target: Double
    let min: Double
    let max: Double
}

struct FoodTargets: Decodable, Sendable, Hashable {
    let caloriesKcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let waterMl: Double
    var caloriesMin: Double?
    var caloriesMax: Double?
    var proteinMinG: Double?
    var proteinMaxG: Double?
    var goal: String?
    var secondaryGoal: String?
    var activity: String?
    var source: String?
    var reason: String?
    var trackingMode: String?
    var showCalories: Bool?
    var activityHints: Bool?
    var supplementReminders: Bool?
    var timeZone: String?
    var isSetUp: Bool?
    var caloriesRange: FoodRange?
    var proteinRange: FoodRange?
}

struct FoodDayLog: Decodable, Sendable, Hashable {
    let state: String
    let reason: String
    let mealsLogged: Int
}

struct FoodCheckIn: Decodable, Sendable, Hashable {
    var completeness: String?
    var hunger: Int?
    var energy: Int?
    var recovery: Int?
    var note: String?
}

struct FoodDiaryEntry: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let date: String
    let meal: String
    var foodItemId: String?
    var recipeId: String?
    let itemName: String
    let quantity: Double
    let quantityUnit: String
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    var fiberG: Double?
    var sugarG: Double?
    var sodiumMg: Double?
    var source: String?
    var confidence: String?
    var estimateNote: String?
    var mealLogId: String?
    var eatenAt: String?
    var loggedAt: String?
    var corrected: Bool?
    var verification: String?
    var sourceRef: String?
    var servingNote: String?
    var input: String?

    var isProteinOnly: Bool { input == "ProteinOnly" }
    var eatenDate: Date? { eatenAt.flatMap { API.parseDate($0) } }
}

struct FoodDaySummary: Decodable, Sendable {
    let date: String
    let targets: FoodTargets
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let entries: [FoodDiaryEntry]
    var log: FoodDayLog?
    var checkIn: FoodCheckIn?
    var fiberG: Double?
    var sodiumMg: Double?
}

struct FoodWaterExtra: Decodable, Sendable, Identifiable, Hashable {
    let supplementId: String
    let name: String
    let ml: Double
    var id: String { supplementId }
}

struct FoodWaterDay: Decodable, Sendable {
    var date: String?
    let totalMl: Double
    let targetMl: Double
    var baseMl: Double?
    var extras: [FoodWaterExtra]?
}

struct FoodDayContext: Decodable, Sendable {
    let labels: [String]
    var hint: String?
    var sessions: [String]?
}

// MARK: - Foods, recipes, presets

struct FoodItem: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    var brand: String?
    var barcode: String?
    let source: String
    let caloriesPer100g: Double
    let proteinPer100g: Double
    let carbsPer100g: Double
    let fatPer100g: Double
    var fiberPer100g: Double?
    var sugarPer100g: Double?
    var sodiumMgPer100g: Double?
    var servingSizeG: Double?
    var servingName: String?
    let isVerified: Bool
    let isMine: Bool
    let sharedWithFriends: Bool
    var externalId: String?
    var labelIssues: [String]?
}

struct FoodBarcodeLookup: Decodable, Sendable {
    let found: Bool
    var food: FoodItem?
    var needsReview: Bool?
}

struct FoodRecipeIngredient: Decodable, Sendable, Hashable {
    let foodItemId: String
    let foodName: String
    let quantityG: Double
}

struct FoodRecipe: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let servings: Double
    var notes: String?
    let caloriesPerServing: Double
    let proteinPerServing: Double
    let carbsPerServing: Double
    let fatPerServing: Double
    let ingredients: [FoodRecipeIngredient]
}

struct FoodProteinPreset: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let proteinG: Double
    var position: Int?
}

// MARK: - Meals (saved, recent)

struct FoodSavedMealItem: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    var foodItemId: String?
    var recipeId: String?
    let itemName: String
    let quantity: Double
    let quantityUnit: String
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    var source: String?
    var confidence: String?
    var estimateNote: String?
}

struct FoodSavedMeal: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    var defaultMeal: String?
    let isFavorite: Bool
    let timesUsed: Int
    var lastUsedAt: String?
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let items: [FoodSavedMealItem]
}

struct FoodRecentMeal: Decodable, Sendable, Identifiable, Hashable {
    let date: String
    let meal: String
    let items: [String]
    let calories: Double
    let proteinG: Double
    let count: Int
    var id: String { "\(date)-\(meal)" }
}

// MARK: - Meal reading (typed, AI, photo)

struct FoodAiAllowance: Decodable, Sendable, Hashable {
    let callsLeft: Int
    let photosLeft: Int
}

struct FoodAiStatus: Decodable, Sendable {
    let enabled: Bool
    var left: FoodAiAllowance?
}

struct FoodPortionOption: Decodable, Sendable, Hashable {
    let size: String
    let grams: Double
}

struct FoodAssumption: Decodable, Sendable, Hashable {
    let code: String
    var count: Double?
    var unit: String?
    var grams: Double
}

struct FoodPer100: Decodable, Sendable, Hashable {
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    var fiberG: Double?
}

struct FoodPortionQuestion: Decodable, Sendable, Hashable {
    let options: [FoodPortionOption]
    let chosen: String
}

struct FoodParsedItem: Decodable, Sendable, Hashable {
    let text: String
    let name: String
    let kind: String
    var foodItemId: String?
    var recipeId: String?
    var referenceKey: String?
    let quantity: Double
    var unit: String?
    var grams: Double?
    var calories: Double?
    var proteinG: Double?
    var carbsG: Double?
    var fatG: Double?
    var fiberG: Double?
    var source: String?
    var confidence: String?
    var assumption: FoodAssumption?
    var question: FoodPortionQuestion?
    var per100: FoodPer100?
    var units: [String: Double]?
    var note: String?
    var verification: String?
    var sourceRef: String?
    var brand: String?
    var labelIssues: [String]?
    var attribution: String?
    var ambiguous: Bool?
    var productHint: Bool?
    var gramsLow: Double?
    var gramsHigh: Double?
    var alternatives: [FoodParsedItem]?
    var servingNote: String?
}

struct FoodClarification: Decodable, Sendable, Hashable {
    let id: String
    let kind: String
    var forItem: Int?
    let ingredient: String
    var referenceKey: String?
    let reason: String
    var likelihood: String?
    let options: [FoodPortionOption]
    let item: FoodParsedItem
}

struct FoodKnownMeal: Decodable, Sendable, Hashable {
    let id: String
    let name: String
}

struct FoodParseResult: Decodable, Sendable {
    let items: [FoodParsedItem]
    var savedMeal: FoodKnownMeal?
    var aiAvailable: Bool?
    var usedAi: Bool?
    var questions: [FoodClarification]?
    var notes: [String]?
    var allowance: FoodAiAllowance?
}

// MARK: - Reviews and summaries

struct FoodInsight: Decodable, Sendable, Hashable {
    let code: String
    let tone: String
    var values: [String: JSONValue]?
}

struct FoodWeekDay: Decodable, Sendable, Identifiable, Hashable {
    let date: String
    let state: String
    var reason: String?
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let sessions: Int
    var proteinInRange: Bool?
    var id: String { date }
}

struct FoodAverages: Decodable, Sendable, Hashable {
    let days: Int
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
}

struct FoodTrend: Decodable, Sendable, Hashable {
    var current: Double?
    var previous: Double?
    var change: Double?
    var count: Int?
    var previousCount: Int?
}

struct FoodTrainingSummary: Decodable, Sendable, Hashable {
    let sessions: Int
    var strength: Int?
    var basketball: Int?
    var running: Int?
    let legDays: Int
    let restDays: Int
}

struct FoodRecovery: Decodable, Sendable, Hashable {
    var energy: Double?
    var recovery: Double?
    var hunger: Double?
    let samples: Int
}

struct FoodAdherence: Decodable, Sendable, Identifiable, Hashable {
    let supplementId: String
    let name: String
    let scheduledDays: Int
    let takenDays: Int
    let skippedDays: Int
    let asNeeded: Bool
    let asNeededTimes: Int
    var id: String { supplementId }
}

struct FoodWeekReview: Decodable, Sendable {
    let from: String
    let to: String
    let days: [FoodWeekDay]
    let completeDays: Int
    let partialDays: Int
    let emptyDays: Int
    var averages: FoodAverages?
    var proteinInRangeDays: Int?
    let training: FoodTrainingSummary
    var weight: FoodTrend?
    var waist: FoodTrend?
    let recovery: FoodRecovery
    var supplements: [FoodAdherence]?
    let observations: [FoodInsight]
    let nextSteps: [FoodInsight]
    let targets: FoodTargets
}

struct FoodProposal: Decodable, Sendable, Hashable {
    let caloriesKcal: Double
    let caloriesMin: Double
    let caloriesMax: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let change: Double
}

struct FoodGoalReview: Decodable, Sendable {
    let status: String
    var goal: String?
    let windowDays: Int
    let reasons: [FoodInsight]
    let missing: [FoodInsight]
    var proposal: FoodProposal?
    var weightChangePerWeek: Double?
    var waistChange: Double?
    var strength: String?
    var energy: String?
    var completeDays: Int?
    var weighIns: Int?
}

struct FoodPeriodDay: Decodable, Sendable, Identifiable, Hashable {
    let date: String
    let calories: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    var id: String { date }
}

struct FoodPeriodSummary: Decodable, Sendable {
    let from: String
    let to: String
    let targets: FoodTargets
    let days: [FoodPeriodDay]
    let avgCalories: Double
    let avgProteinG: Double
    let avgCarbsG: Double
    let avgFatG: Double
    let daysLogged: Int
    var completeDays: Int?
    var partialDays: Int?
}

struct FoodGoalChange: Decodable, Sendable, Identifiable {
    let id: String
    let at: String
    let source: String
    var reason: String?
    var before: [String: JSONValue]?
    var after: [String: JSONValue]?
}

struct FoodEstimateInputs: Decodable, Sendable, Hashable {
    let ageYears: Double
    let heightCm: Double
    let weightKg: Double
    var sex: String?
    let activity: String
    let goal: String
}

struct FoodTargetEstimate: Decodable, Sendable, Hashable {
    let bmr: Double
    let activityFactor: Double
    let maintenance: Double
    let goalFactor: Double
    let caloriesKcal: Double
    let caloriesMin: Double
    let caloriesMax: Double
    let proteinPerKg: Double
    let proteinG: Double
    let proteinMinG: Double
    let proteinMaxG: Double
    let fatPerKg: Double
    let fatG: Double
    let carbsG: Double
}

struct FoodEstimateResponse: Decodable, Sendable {
    let inputs: FoodEstimateInputs
    let estimate: FoodTargetEstimate
    let fromProfile: [String]
}

// MARK: - Supplements

enum FoodSupplementCategory: String, CaseIterable, Identifiable, Sendable {
    case vitamin = "Vitamin", mineral = "Mineral", protein = "Protein", creatine = "Creatine", omega3 = "Omega3"
    case electrolyte = "Electrolyte", herbal = "Herbal", medication = "Medication", other = "Other"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .vitamin: String(localized: "Vitamin")
        case .mineral: String(localized: "Mineral")
        case .protein: String(localized: "Protein")
        case .creatine: String(localized: "Creatine")
        case .omega3: String(localized: "Omega-3")
        case .electrolyte: String(localized: "Electrolytes")
        case .herbal: String(localized: "Herbal")
        case .medication: String(localized: "Medication")
        case .other: String(localized: "Other")
        }
    }
    static func title(_ raw: String) -> String { FoodSupplementCategory(rawValue: raw)?.title ?? raw }
}

/// One time of day a supplement is taken. Also the write shape (id omitted for new times).
struct FoodSchedule: Codable, Sendable, Hashable {
    var id: String?
    var time: String
    var daysMask: Int
    var label: String?
    var reminder: Bool
    var repeatAfterMinutes: Int?

    static let everyDay = 127
}

struct FoodSupplement: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    var dose: Double?
    var unit: String?
    var instructions: String?
    var startDate: String?
    var endDate: String?
    let isActive: Bool
    let schedules: [FoodSchedule]
    var withFood: Bool?
    var extraWaterMl: Int?
}

struct FoodDose: Decodable, Sendable, Identifiable, Hashable {
    let supplementId: String
    let name: String
    var dose: Double?
    var unit: String?
    var instructions: String?
    var scheduleId: String?
    var time: String?
    var label: String?
    let state: String
    var logId: String?
    var recordedAt: String?
    var snoozedUntil: String?
    var withFood: Bool?
    var id: String { "\(supplementId)-\(scheduleId ?? "any")" }

    var doseText: String {
        let d: String? = dose.map { v in "\(Units.trim(v, 2))\(unit.map { " \($0)" } ?? "")" }
        return [d, label, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct FoodSupplementLog: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let supplementId: String
    var scheduleId: String?
    let date: String
    let status: String
    let at: String
}

struct FoodSupplementHistory: Decodable, Sendable {
    let from: String
    let to: String
    let supplements: [FoodAdherence]
    var logs: [FoodSupplementLog]?
}

// MARK: - Write payloads

struct FoodAddDiaryPayload: Encodable {
    var id: String? = nil
    let date: String
    let meal: String
    var foodItemId: String? = nil
    var recipeId: String? = nil
    let quantity: Double
    var manualName: String? = nil
    var manualCalories: Double? = nil
    var manualProteinG: Double? = nil
    var manualCarbsG: Double? = nil
    var manualFatG: Double? = nil
    var proteinOnly: Bool? = nil
}

struct FoodUpdateDiaryPayload: Encodable {
    let meal: String
    let quantity: Double
    var itemName: String? = nil
    var calories: Double? = nil
    var proteinG: Double? = nil
    var carbsG: Double? = nil
    var fatG: Double? = nil
    var eatenAt: String? = nil
}

struct FoodSaveFoodPayload: Encodable {
    var name: String = ""
    var brand: String? = nil
    var barcode: String? = nil
    var caloriesPer100g: Double = 0
    var proteinPer100g: Double = 0
    var carbsPer100g: Double = 0
    var fatPer100g: Double = 0
    var fiberPer100g: Double? = nil
    var sugarPer100g: Double? = nil
    var sodiumMgPer100g: Double? = nil
    var servingSizeG: Double? = nil
    var servingName: String? = nil
    var sharedWithFriends: Bool = false
}

struct FoodTargetsPayload: Encodable {
    let caloriesKcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let waterMl: Int
    var caloriesMin: Double? = nil
    var caloriesMax: Double? = nil
    var proteinMinG: Double? = nil
    var proteinMaxG: Double? = nil
    var goal: String? = nil
    var secondaryGoal: String? = nil
    var activity: String? = nil
    var source: String? = nil
    var reason: String? = nil
}

struct FoodPreferencesPayload: Encodable {
    var trackingMode: String? = nil
    var showCalories: Bool? = nil
    var activityHints: Bool? = nil
    var supplementReminders: Bool? = nil
    var timeZone: String? = nil
}

struct FoodEstimatePayload: Encodable {
    var ageYears: Int? = nil
    var heightCm: Double? = nil
    var weightKg: Double? = nil
    var sex: String? = nil
    let activity: String
    let goal: String
}

struct FoodCheckInPayload: Encodable {
    var completeness: String? = nil
    var hunger: Int? = nil
    var energy: Int? = nil
    var recovery: Int? = nil
    var clearCompleteness: Bool? = nil
}

struct FoodMealItemPayload: Encodable {
    var foodItemId: String? = nil
    var recipeId: String? = nil
    let quantity: Double
    var unit: String? = nil
    var name: String? = nil
    var calories: Double? = nil
    var proteinG: Double? = nil
    var carbsG: Double? = nil
    var fatG: Double? = nil
    var fiberG: Double? = nil
    var source: String? = nil
    var confidence: String? = nil
    var estimateNote: String? = nil
    var corrected: Bool? = nil
    var sourceRef: String? = nil
    var servingNote: String? = nil
    var input: String? = nil
}

struct FoodLogMealPayload: Encodable {
    let id: String
    let date: String
    let meal: String
    let items: [FoodMealItemPayload]
    var eatenAt: String? = nil
    var saveAs: String? = nil
}

struct FoodSaveMealPayload: Encodable {
    let name: String
    var defaultMeal: String? = nil
    let isFavorite: Bool
    var items: [FoodMealItemPayload]? = nil
    var fromDate: String? = nil
    var fromMeal: String? = nil
}

struct FoodLogSavedPayload: Encodable {
    let id: String
    let date: String
    var meal: String? = nil
    var quantities: [Double]? = nil
}

struct FoodCopyPayload: Encodable {
    let fromDate: String
    let toDate: String
    var meal: String? = nil
    var toMeal: String? = nil
}

struct FoodWaterPayload: Encodable {
    let date: String
    let ml: Int
}

struct FoodParsePayload: Encodable {
    let text: String
    let locale: String
}

struct FoodRecipeIngredientPayload: Encodable {
    let foodItemId: String
    let quantityG: Double
}

struct FoodRecipePayload: Encodable {
    let name: String
    let servings: Double
    var notes: String? = nil
    let ingredients: [FoodRecipeIngredientPayload]
}

struct FoodPresetPayload: Encodable {
    let name: String
    let proteinG: Double
}

struct FoodSupplementPayload: Encodable, Equatable {
    var name: String = ""
    var category: String = FoodSupplementCategory.other.rawValue
    var dose: Double? = nil
    var unit: String? = nil
    var instructions: String? = nil
    var startDate: String? = nil
    var endDate: String? = nil
    var isActive: Bool = true
    var schedules: [FoodSchedule] = [FoodSchedule(id: nil, time: "21:00", daysMask: FoodSchedule.everyDay, label: nil, reminder: true, repeatAfterMinutes: nil)]
    var withFood: Bool = false
    var extraWaterMl: Int? = nil

    init() {}

    init(_ s: FoodSupplement) {
        name = s.name
        category = s.category
        dose = s.dose
        unit = s.unit
        instructions = s.instructions
        startDate = s.startDate
        endDate = s.endDate
        isActive = s.isActive
        schedules = s.schedules
        withFood = s.withFood ?? false
        extraWaterMl = s.extraWaterMl
    }
}

struct FoodDosePayload: Encodable {
    let scheduleId: String?
    let status: String
    var logId: String? = nil
}

struct FoodSnoozePayload: Encodable {
    let scheduleId: String
    let date: String
    let minutes: Int
}

struct FoodDeleteDataPayload: Encodable {
    let scope: String
    let confirm: String
}

// MARK: - Shared helpers

enum FoodAPI {
    /// The device's offset east of UTC in minutes, as the API expects for day boundaries.
    static var tz: Int { TimeZone.current.secondsFromGMT() / 60 }

    /// "he" or "en" for the meal reader.
    static var locale: String { Locale.current.language.languageCode?.identifier == "he" ? "he" : "en" }

    /// HH:mm on the device clock (dose states of today).
    static func localTime(_ now: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func addDays(_ date: String, _ delta: Int) -> String {
        guard let d = DateOnly.parse(date), let next = Calendar.current.date(byAdding: .day, value: delta, to: d) else { return date }
        return DateOnly.string(next)
    }

    static func dayLabel(_ date: String, today: String = DateOnly.today) -> String {
        if date == today { return String(localized: "Today") }
        guard let d = DateOnly.parse(date) else { return date }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func short(_ date: String) -> String {
        guard let d = DateOnly.parse(date) else { return date }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    /// ISO timestamp for a yyyy-MM-dd day at a local time.
    static func iso(date: String, time: Date) -> String? {
        guard let day = DateOnly.parse(date) else { return nil }
        let t = Calendar.current.dateComponents([.hour, .minute], from: time)
        var c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        c.hour = t.hour
        c.minute = t.minute
        guard let d = Calendar.current.date(from: c) else { return nil }
        let f = ISO8601DateFormatter()
        return f.string(from: d)
    }

    static func number(_ text: String) -> Double? {
        let t = text.trimmed.replacingOccurrences(of: ",", with: ".")
        return t.isEmpty ? nil : Double(t)
    }

    static func litres(_ ml: Double) -> String { Units.trim((ml / 10).rounded() / 100, 2) }
}

enum FoodColor {
    static let protein = Theme.run
    static let calories = Theme.food
    static let carbs = Theme.waiting
    static let fat = Theme.strength
    static let water = Theme.ride
}

/// What each tracking mode shows. All modes share the same data; switching only changes the view.
struct FoodModeView {
    let mode: String
    let showCalories: Bool
    var showMacros: Bool { mode != "Light" }
    var showMicros: Bool { mode == "Detailed" }
    var showTimes: Bool { mode == "Detailed" }
    var showSources: Bool { mode == "Detailed" }

    init(_ t: FoodTargets?) {
        mode = t?.trackingMode ?? "Light"
        showCalories = t?.showCalories ?? true
    }
}

/// Fills {name} placeholders the way the web does (big numbers whole, small ones to a decimal).
enum FoodFmt {
    static func fill(_ template: String, _ values: [String: JSONValue]?, signed: [String] = []) -> String {
        var out = ""
        var i = template.startIndex
        while i < template.endIndex {
            let c = template[i]
            if c == "{", let close = template[i...].firstIndex(of: "}") {
                let key = String(template[template.index(after: i)..<close])
                out += render(values?[key], sign: signed.contains(key))
                i = template.index(after: close)
            } else {
                out.append(c)
                i = template.index(after: i)
            }
        }
        return out
    }

    static func render(_ v: JSONValue?, sign: Bool = false) -> String {
        guard let v else { return "–" }
        switch v {
        case .number(let n):
            let s = num(n)
            return sign && n > 0 ? "+" + s : s
        case .string(let s): return s
        case .bool(let b): return b ? "yes" : "no"
        default: return "–"
        }
    }

    static func num(_ v: Double) -> String {
        let a = abs(v)
        if a >= 100 { return Units.trim(v.rounded(), 0) }
        if a >= 10 { return Units.trim(v, 1) }
        return Units.trim(v, 3)
    }

    static func range(_ r: FoodRange) -> String { "Range \(num(r.min))–\(num(r.max))" }

    /// "In your range" / "20 g to your range" / "Above your range", with the range.
    static func rangeHint(_ value: Double, _ range: FoodRange?, unit: String, withGap: Bool) -> String? {
        guard let range else { return nil }
        let span = FoodFmt.range(range)
        if value >= range.min && value <= range.max { return String(localized: "In your range") + " · " + span }
        if value > range.max { return String(localized: "Above your range") + " · " + span }
        return withGap ? "\(Int((range.min - value).rounded())) \(unit) " + String(localized: "to your range") + " · " + span : span
    }

    static func insight(_ i: FoodInsight) -> String? {
        guard let t = FoodText.insights[i.code] else { return nil }
        return fill(t, i.values, signed: ["change", "perWeek"])
    }
}

/// English copy for server codes (from the web's en.ts).
enum FoodText {
    static let dayStates: [String: String] = ["Complete": "Fully logged", "Partial": "Partly logged", "NotLogged": "Nothing logged"]
    static let dayReasons: [String: String] = [
        "meals_logged": "{n} meals logged", "near_range": "close to your usual intake", "few_meals": "only part of the day so far",
        "marked_complete": "you marked it complete", "marked_partial": "you marked it partly logged", "no_entries": "",
    ]
    static let sources: [String: String] = [
        "Food": "Your food", "Label": "Label data (unreviewed)", "Recipe": "Your recipe", "Manual": "Typed by you",
        "Reference": "Typical values", "Ai": "AI estimate", "Database": "Food database",
    ]
    static let confidence: [String: String] = ["High": "Exact", "Medium": "Estimate", "Low": "Rough estimate"]
    static let assumptions: [String: String] = [
        "unit": "{count} {unit} ≈ {grams} g", "generic_unit": "{count} {unit} ≈ {grams} g (rough guess)", "grams_number": "read as {grams} g",
        "portion": "assumed a {unit} portion ≈ {grams} g", "default": "assumed {count} {unit} ≈ {grams} g", "ml": "{count} ml ≈ {grams} g",
        "ai_portion": "portion estimated by the AI ≈ {grams} g", "photo_estimate": "estimated from the photo ≈ {grams} g",
    ]
    static let units: [String: String] = [
        "piece": "pcs", "slice": "slice", "cup": "cup", "glass": "glass", "tbsp": "tbsp", "tsp": "tsp", "bowl": "bowl", "plate": "plate",
        "serving": "serving", "scoop": "scoop", "container": "container", "can": "can", "bar": "bar", "handful": "handful", "bottle": "bottle",
        "g": "g", "ml": "ml",
    ]
    static let sizes: [String: String] = [
        "small": "small", "medium": "medium", "large": "large", "regular": "regular", "thin": "thin", "half": "half", "whole": "whole",
        "quarter": "quarter", "plate": "plate",
    ]
    static let labelIssues: [String: String] = [
        "energy_mismatch": "The calories on this label don't match its macros.",
        "macros_over_100": "The macros on this label add up to more than 100 g per 100 g.",
        "missing_macros": "This label has calories but no macros.",
        "zero_energy": "This label shows 0 kcal despite having macros.",
    ]
    static let hiddenReasons: [String: String] = [
        "egg_cooked_in_fat": "Eggs are usually cooked in oil or butter.", "fried": "Fried food soaks up oil.",
        "salad_dressing": "Salads often come with dressing or oil.",
    ]
    static let hiddenOptions: [String: String] = ["none": "None", "little": "A little", "some": "Some", "lot": "A lot"]
    static let contextLabels: [String: String] = [
        "rest": "Rest day", "basketball": "Basketball", "heavy_legs": "Heavy leg day", "strength": "Strength",
        "long_run": "Long run", "running": "Run", "multiple": "More than one session",
    ]
    static let contextHints: [String: String] = [
        "high_volume": "High training volume today. Make sure you're eating enough to support recovery.",
        "rest_day": "Rest day. Recovery still runs on food — your targets stay the same.",
    ]
    static let doseStates: [String: String] = [
        "Upcoming": "Later", "Due": "Due", "Taken": "Taken", "Skipped": "Skipped", "NotRecorded": "Not recorded", "AsNeeded": "As needed",
    ]
    static let modes: [String: String] = ["Light": "Light", "Balanced": "Balanced", "Detailed": "Detailed"]
    static let modeHints: [String: String] = [
        "Light": "Protein, meals and supplements. Calories are optional.",
        "Balanced": "Calories, protein, carbs and fat, with flexible ranges and weekly averages.",
        "Detailed": "Exact amounts, fibre and sodium, meal times and where every number came from.",
    ]
    static let goals: [(String, String)] = [
        ("Recomposition", "Body recomposition"), ("MuscleGain", "Muscle gain"), ("FatLoss", "Fat loss"),
        ("Maintenance", "Maintain weight"), ("Performance", "Athletic performance"), ("Custom", "Custom"),
    ]
    static let activities: [(String, String)] = [
        ("Low", "Mostly sitting, little training"), ("Light", "Light training 1–3× a week"), ("Training", "Training most days (4–6 sessions)"),
        ("High", "Hard training, 6+ sessions or two a day"), ("VeryHigh", "Very high (physical job and training)"),
    ]
    static func goal(_ raw: String?) -> String? { goals.first { $0.0 == raw }?.1 }
    static func activity(_ raw: String?) -> String? { activities.first { $0.0 == raw }?.1 }
    static let goalSources: [String: String] = ["Setup": "Set up", "Manual": "Changed by you", "Review": "From the goal check"]
    static let reviewStatus: [String: String] = [
        "onTrack": "Your current approach looks like it's working", "considerMore": "Consider eating a little more",
        "considerLess": "Consider a slightly lower target", "review": "Worth a look", "notEnoughData": "Not enough data yet",
    ]
    static let reviewMissing: [String: String] = [
        "weigh_ins": "{have} of {need} weigh-ins over at least {needSpan} days",
        "complete_days": "{have} of {need} fully logged days (needed before any calorie suggestion)",
    ]
    static let insights: [String: String] = [
        "few_complete_days": "{complete} fully logged days this week — averages start at {needed}.",
        "mark_complete_days": "If a partly logged day was actually complete, mark it on that day so it counts.",
        "protein_in_range": "Protein averaged {avg} g on fully logged days — within your range.",
        "protein_below_range": "Protein was below your preferred range on {days} of {of} fully logged days (average {avg} g; range from {min} g).",
        "protein_add_source": "One extra protein source a day (about {gap} g) would close the gap.",
        "calories_in_range": "Calories on fully logged days averaged {avg} kcal — within your range.",
        "fuel_low_training_high": "With {sessions} sessions this week, fully logged days averaged {avg} kcal, under your range (from {min}). Make sure you're eating enough to recover.",
        "fuel_around_training": "Plan a meal or snack around training sessions.",
        "calories_above_range": "Calories averaged {avg} kcal, a bit above your range. One week says little — the trend matters more.",
        "big_training_week": "Big training week: {sessions} sessions, {legDays} leg days.",
        "weight_change": "Average weight {avg} kg ({change} kg vs last week). Weight alone doesn't show fat or muscle.",
        "weigh_in_more": "Two or three weigh-ins a week make the weight trend reliable.",
        "waist_change": "Waist {change} cm since the previous measurement.",
        "low_energy": "Energy averaged {avg}/5. Low energy can come from under-fuelling or short sleep.",
        "check_fuel_and_sleep": "Check you're eating enough on training days, and how you're sleeping.",
        "supplement_recorded": "{name} recorded on {days} of {of} days.",
        "set_up_targets": "Set your targets — FORMA can suggest a starting point.",
        "weight_trend": "Weight trend {perWeek} kg a week ({weighIns} weigh-ins).",
        "waist_trend": "Waist {change} cm over the period.",
        "strength_improving": "Strength is improving.",
        "strength_stable": "Strength is holding steady.",
        "strength_declining": "Strength has dipped.",
        "energy_worsening": "Reported energy has been getting worse.",
        "hunger_high": "Hunger has been high ({avg}/5).",
        "logged_intake": "Fully logged days averaged {avg} kcal ({days} days).",
        "losing_fast": "Weight is dropping faster than about 1% a week — a little more food can protect training and muscle.",
        "not_losing": "Weight and waist haven't moved in four weeks.",
        "recovery_first": "Before eating less, recovery and hunger need attention.",
        "intake_above_range": "Logged intake is above your range — the target itself may be fine.",
        "on_track_loss": "Steady progress — no change needed.",
        "not_gaining": "Weight isn't rising and strength isn't improving.",
        "gaining_fast": "Weight is rising faster than about 0.5% a week.",
        "on_track_gain": "Gaining at a steady pace.",
        "declining_low_energy": "Your weight trend is declining and your reported training energy is worsening. Consider reviewing whether you're eating enough.",
        "declining_eating_below": "Weight is falling and fully logged days are under your range.",
        "weight_declining": "Weight is falling. If that isn't intended, check intake on training days.",
        "weight_and_waist_rising": "Weight and waist are both rising.",
        "stable_stronger_leaner": "Your average weight has remained stable, your strength is improving, and your waist measurement has decreased. Your current approach may be working well.",
        "stable": "Weight is stable and training is holding up.",
        "no_change_needed": "Nothing suggests a change right now.",
    ]
}
