import SwiftUI

// Coach onboarding v2 (docs/research/onboarding/ONBOARDING-V2.md, docs/coach-api.md §5a): a full-screen, one-question-per-screen
// flow. Reads the athlete's Garmin data ("here's what we found"), autosaves every step on the server (resumes on web or iOS),
// and ends with the planner's real preview of week 1. Nothing is committed until "Looks good — start".

// MARK: - Models

struct CoachOnboardingState: Decodable, Sendable {
    var progress: CoachOnboardingProgress?
    var onboarded: Bool
    var today: String
    var found: CoachFound
}

struct CoachOnboardingProgress: Decodable, Sendable {
    var step: String?
    var answers: [String: JSONValue]
    /// Dated games typed on the basketball step (the server keeps the complete, valid rows).
    var games: [OnboardingGame]?
}

struct CoachFound: Decodable, Sendable {
    struct Vo2: Decodable, Sendable { var value: Double; var date: String; var sport: String }
    struct Slot: Decodable, Sendable, Hashable { var weekday: String; var time: String; var minutes: Int; var count: Int }
    struct Run: Decodable, Sendable, Hashable { var date: String; var km: Double; var minutes: Int; var paceSecPerKm: Int?; var title: String }
    struct Vdot: Decodable, Sendable { var value: Double; var source: String; var distanceKm: Double?; var seconds: Int?; var date: String? }
    var garminConnected: Bool
    var wellnessDays: Int
    var activities90: Int
    var vo2max: Vo2?
    var restingHr: Int?
    var maxHr: Int?
    var hrvNights: Int
    var hrvAvg7: Double?
    var sleepAvgHours: Double?
    var weeklyRunKm: Double?
    var runsPerWeek: Double?
    var longestRun30Km: Double?
    var basketballSlots: [Slot]
    var recentRuns: [Run]
    var vdot: Vdot?
    var missing: [String]
}

struct CoachOnboardingPreview: Decodable, Sendable {
    struct Phase: Decodable, Sendable, Hashable { var key: String; var weeks: Int; var from: String }
    struct Goal: Decodable, Sendable { var kind: String; var distanceKm: Double?; var date: String?; var targetSeconds: Int?; var predictedSeconds: Int?; var weeks: Int? }
    struct Paces: Decodable, Sendable {
        var vdot: Double; var source: String; var easy: [Int]; var marathon: [Int]; var threshold: [Int]; var interval: [Int]; var repetition: [Int]

        // Lenient: `goalPaces` (same shape) may leave out the source; a missing zone is an empty range.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            vdot = try c.decodeIfPresent(Double.self, forKey: .vdot) ?? 0
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? "goal"
            func zone(_ k: CodingKeys) -> [Int] { ((try? c.decodeIfPresent([Double].self, forKey: k)) ?? nil)?.map { Int($0.rounded()) } ?? [] }
            easy = zone(.easy); marathon = zone(.marathon); threshold = zone(.threshold); interval = zone(.interval); repetition = zone(.repetition)
        }
        enum CodingKeys: String, CodingKey { case vdot, source, easy, marathon, threshold, interval, repetition }
    }
    struct Zone: Decodable, Sendable, Hashable { var zone: Int; var minBpm: Int; var maxBpm: Int }
    struct Zones: Decodable, Sendable { var maxHeartRate: Int?; var restingHeartRate: Int?; var method: String; var zones: [Zone] }
    struct Load: Decodable, Sendable { var planned: Double; var recent: Double?; var rampPct: Int? }
    struct Volume: Decodable, Sendable { var runKm: Double; var recentRunKm: Double?; var minutes: Int; var sessions: Int }
    struct Why: Decodable, Sendable { var code: String; var params: [String: JSONValue] }
    /// A race or extra run target with where the athlete is now vs the goal (paces in seconds per km).
    struct Target: Decodable, Sendable, Hashable {
        var kind: String?           // race | target
        var distanceKm: Double?
        var date: String?
        var targetSeconds: Double?
        var currentSeconds: Double?
        var currentPace: Double?
        var goalPace: Double?
    }
    var week: CoachWeekView
    var phases: [Phase]
    var goal: Goal?
    var paces: Paces?
    var hrZones: Zones?
    var weeklyLoad: Load
    var startingVolume: Volume
    var why: [Why]
    /// "pace" | "completion" (planner-performance; absent from older servers).
    var focus: String?
    var targets: [Target]?
    /// The pace zones at the goal fitness (same shape as `paces`).
    var goalPaces: Paces?
}

struct CoachOnboardingCommit: Decodable, Sendable {
    struct Replaced: Decodable, Sendable { var weekStart: String?; var proposalId: String?; var state: String? }
    struct Plan: Decodable, Sendable { var proposal: CoachProposalView?; var planError: APIErrorBody?; var replaced: [Replaced]? }
    struct APIErrorBody: Decodable, Sendable { var code: String; var message: String }
    var onboarded: Bool
    var plan: Plan?
}

/// A dated game added on the basketball step: sent with the preview (not saved) and saved by the commit (duplicates skipped).
struct OnboardingGame: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    var date: String
    var time: String
    var minutes: Int = 90
    var opponent: String?
    enum CodingKeys: String, CodingKey { case date, time, minutes, opponent }
}

extension CoachAPI {
    struct ProgressBody: Encodable, Sendable { var step: String; var answers: [String: JSONValue]; var games: [OnboardingGame]? }
    struct PreviewBody: Encodable, Sendable { var values: [String: JSONValue]; var weekStart: String?; var games: [OnboardingGame]? }
    struct CommitBody: Encodable, Sendable { var values: [String: JSONValue]; var startPlan: Bool; var weekStart: String?; var games: [OnboardingGame]? }

    static func onboardingState() async throws -> CoachOnboardingState { try await API.shared.get("/api/coach/me/onboarding/state") }
    static func saveOnboardingProgress(step: String, answers: [String: JSONValue], games: [OnboardingGame]? = nil) async throws {
        try await API.shared.put("/api/coach/me/onboarding/progress", ProgressBody(step: step, answers: answers, games: games))
    }
    static func onboardingPreview(_ values: [String: JSONValue], weekStart: String? = nil, games: [OnboardingGame]? = nil) async throws -> CoachOnboardingPreview {
        try await API.shared.post("/api/coach/me/onboarding/preview", PreviewBody(values: values, weekStart: weekStart, games: games), as: CoachOnboardingPreview.self)
    }
    static func commitOnboarding(_ values: [String: JSONValue], weekStart: String?, games: [OnboardingGame]? = nil) async throws -> CoachOnboardingCommit {
        try await API.shared.post("/api/coach/me/onboarding", CommitBody(values: values, startPlan: true, weekStart: weekStart, games: games), as: CoachOnboardingCommit.self)
    }
}

// MARK: - Answers

/// The flow's answers as settings values (the same keys and shapes as Settings → Coach), with typed accessors.
struct OnboardingAnswers: Sendable {
    var v: [String: JSONValue]

    static let weekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    static let goals = ["race", "basketball_performance", "jump_higher", "general_fitness", "body_comp", "strength", "return_from_injury"]
    static let sports = ["basketball", "run", "strength", "ride", "mobility"]
    static let raceDistances: [Double] = [5, 10, 21.0975, 42.195]

    static let defaults: [String: JSONValue] = {
        var week: [String: JSONValue] = [:]
        for d in weekdays { week[d] = .object(["available": .bool(true), "earliest": .string("07:00"), "latest": .string("21:00"), "maxMinutes": .number(60)]) }
        func mix(_ s: Double, _ p: Double) -> JSONValue { .object(["sessions": .number(s), "priority": .number(p)]) }
        return [
            "primary_goal": .string("general_fitness"),
            "goal_stack": .array([]),
            "race_target": .object(["distanceKm": .null, "date": .null, "targetSeconds": .null]),
            // New athletes start from nothing chosen (the owner keeps his saved mix); priorities keep the usual order.
            "sport_mix": .object(["basketball": mix(0, 1), "strength": mix(0, 2), "run": mix(0, 2), "ride": mix(0, 3), "mobility": mix(0, 3)]),
            "experience": .object(["basketball": .string("intermediate"), "run": .string("intermediate"), "strength": .string("intermediate"), "ride": .string("intermediate")]),
            "current_fitness": .object(["source": .string("none"), "raceDistanceKm": .null, "raceSeconds": .null, "weeklyKm": .null, "longestRunKm": .null]),
            "available_days": .object(week),
            "preferred_time": .string("morning"),
            "team_games": .array([]),
            "team_practices": .array([]),
            "long_session_day": .string("sat"),
            "rest_day": .string("auto"),
            "injury_flags": .array([]),
            "training_location": .string("gym"),
            "equipment": .array([]),
            "strength_focus": .string("athletic_performance"),
            "strength_prefs": .array([.string("free_weights"), .string("plyometrics")]),
            "hoops_focus": .array([.string("shooting"), .string("athleticism")]),
            "coach_tone": .string("direct"),
            "intensity_preference": .string("standard"),
            "units": .string("metric"),
            "watch": .string("none"),
            "morning_brief": .bool(true),
            "pre_session_reminder": .string("30"),
            "weekly_review_day": .string("sun"),
            "run_goal_mode": .string("auto"),
            "run_targets": .array([]),
            "run_workouts": .array([]),
            "strength_split": .object(["split": .string("auto"), "upper": .number(2), "lower": .number(2), "lowerFlex": .bool(true)]),
        ]
    }()

    /// Defaults ← saved settings ← autosaved draft, each only where the shape matches.
    init(layers: [[String: JSONValue]?]) {
        var out = Self.defaults
        for layer in layers.compactMap({ $0 }) {
            for (k, base) in Self.defaults {
                guard let val = layer[k], val != .null else { continue }
                switch (base, val) {
                case (.object(let b), .object(let o)): out[k] = .object(b.merging(o) { _, new in new })
                case (.array, .array), (.string, .string), (.bool, .bool), (.number, .number): out[k] = val
                default: continue
                }
            }
        }
        if (out["goal_stack"]?.array ?? []).isEmpty, let g = out["primary_goal"]?.string, Self.goals.contains(g),
           layers.contains(where: { $0?["primary_goal"] != nil }) {
            out["goal_stack"] = .array([.string(g)])
        }
        v = out
    }

    var goalStack: [String] { (v["goal_stack"]?.array ?? []).compactMap(\.string) }
    func sessions(_ sport: String) -> Int { v["sport_mix"]?[sport]?["sessions"]?.intValue ?? 0 }
    var totalSessions: Int { Self.sports.reduce(0) { $0 + sessions($1) } }
    func dayOn(_ d: String) -> Bool { v["available_days"]?[d]?["available"]?.boolValue ?? false }
    var race: (km: Double?, date: String?, seconds: Int?) {
        let r = v["race_target"]
        return (r?["distanceKm"]?.number, r?["date"]?.string, r?["targetSeconds"]?.intValue)
    }
    var fitnessSource: String { v["current_fitness"]?["source"]?.string ?? "none" }

    /// The lead sport: the priority-1 sport if it has sessions, else the chosen sport with the most sessions (nil: none chosen).
    var leadSport: String? {
        let chosen = Self.sports.filter { sessions($0) > 0 }
        if let p1 = chosen.first(where: { v["sport_mix"]?[$0]?["priority"]?.intValue == 1 }) { return p1 }
        return chosen.max { sessions($0) < sessions($1) }
    }

    /// Makes `s` the lead (priority 1); mobility and cycling go back to 3, the rest to 2.
    mutating func setLead(_ s: String) {
        for k in Self.sports {
            let p: Double = k == s ? 1 : (k == "mobility" || k == "ride") ? 3 : 2
            setIn("sport_mix", [k, "priority"], .number(p))
        }
    }
    func string(_ k: String) -> String { v[k]?.string ?? "" }
    func list(_ k: String) -> [String] { (v[k]?.array ?? []).compactMap(\.string) }

    mutating func set(_ k: String, _ val: JSONValue) { v[k] = val }
    mutating func setIn(_ k: String, _ path: [String], _ val: JSONValue) {
        func put(_ node: JSONValue?, _ path: ArraySlice<String>) -> JSONValue {
            guard let head = path.first else { return val }
            var o = node?.objectValue ?? [:]
            o[head] = put(o[head], path.dropFirst())
            return .object(o)
        }
        v[k] = put(v[k], path[...])
    }
    mutating func toggle(_ k: String, _ item: String) {
        var l = list(k)
        if let i = l.firstIndex(of: item) { l.remove(at: i) } else { l.append(item) }
        v[k] = .array(l.map { .string($0) })
    }

    static func paceOk(_ seconds: Int, _ km: Double) -> Bool { km > 0 && Double(seconds) / km >= 150 && Double(seconds) / km <= 1200 }

    var runTargets: [[String: JSONValue]] { (v["run_targets"]?.array ?? []).compactMap(\.objectValue) }
    func runTargetsOk(today: String) -> Bool { runTargets.allSatisfy { CoachRunText.targetOk($0, today: today) } }
    var split: String { v["strength_split"]?["split"]?.string ?? "auto" }
    var splitUpper: Int { v["strength_split"]?["upper"]?.intValue ?? 2 }
    var splitLower: Int { v["strength_split"]?["lower"]?.intValue ?? 2 }

    /// Upper/lower split: strength sessions per week = upper + lower, so `sport_mix` follows the split. Automatic: the count
    /// the athlete chose on the sports step is kept as is (the server plans exactly that many).
    mutating func syncStrengthToSplit() {
        guard split == "upper_lower" else { return }
        setIn("sport_mix", ["strength", "sessions"], .number(Double(splitUpper + splitLower)))
    }

    /// Change one field of `strength_split` (split / upper / lower) and keep the sessions count in step.
    mutating func setSplit(_ key: String, _ val: JSONValue) {
        setIn("strength_split", [key], val)
        syncStrengthToSplit()
    }

    /// Strength sessions changed on the sports step: an upper/lower split is re-divided to match (or goes back to automatic at 0).
    mutating func setStrengthSessions(_ n: Int) {
        setIn("sport_mix", ["strength", "sessions"], .number(Double(n)))
        // Automatic: the stepper count is the count (set above).
        guard split == "upper_lower" else { return }
        if n <= 0 { setIn("strength_split", ["split"], .string("auto")); return }
        let upper = min(4, n - n / 2), lower = min(4, n / 2)
        setIn("strength_split", ["upper"], .number(Double(upper)))
        setIn("strength_split", ["lower"], .number(Double(lower)))
        if upper + lower != n { setIn("sport_mix", ["strength", "sessions"], .number(Double(upper + lower))) }
    }

    /// The body sent on preview/commit: primary_goal follows the first goal; no race unless a race is a goal.
    var settings: [String: JSONValue] {
        var copy = self
        copy.syncStrengthToSplit()
        // The lead sport must be one that's in the plan (e.g. a runner with no basketball leads with running).
        if let lead = copy.leadSport, copy.v["sport_mix"]?[lead]?["priority"]?.intValue != 1 { copy.setLead(lead) }
        var out = copy.v
        if !goalStack.contains("race") { out["race_target"] = .object(["distanceKm": .null, "date": .null, "targetSeconds": .null]) }
        if let first = goalStack.first { out["primary_goal"] = .string(first == "jump_higher" ? "jump_higher" : first) }
        return out
    }

    /// The autosave body: half-filled answers stay local until valid, so a draft save never fails mid-screen.
    func draft(today: String) -> [String: JSONValue] {
        var out = settings
        let r = race
        if goalStack.contains("race"), !(r.km != nil && (r.date ?? "") >= today && (r.seconds == nil || Self.paceOk(r.seconds!, r.km!))) { out["race_target"] = nil }
        if fitnessSource == "race" {
            let f = v["current_fitness"]
            if !(f?["raceDistanceKm"]?.number != nil && f?["raceSeconds"]?.intValue != nil && Self.paceOk(f!["raceSeconds"]!.intValue!, f!["raceDistanceKm"]!.number!)) { out["current_fitness"] = nil }
        }
        if goalStack.isEmpty { out["goal_stack"] = nil }
        if !Self.weekdays.contains(where: dayOn) { out["available_days"] = nil }
        if !runTargetsOk(today: today) { out["run_targets"] = nil }
        return out
    }
}

// MARK: - Flow

enum OnboardingStep: String, CaseIterable, Sendable {
    // One question per screen, in the order asked (the raw values are the autosaved step names, shared with the web flow).
    case welcome, found, goals, activities, lead, experience, race, fitness, sports, schedule
    case length = "session_length"
    case hoops
    case longDay = "long_day"
    case body, gym, style, notify, connect, reveal

    /// Every question can be skipped: a step that needs an answer gets a neutral default instead (see `applyDefaults`).
    var skippable: Bool { self != .welcome && self != .reveal }
}

@MainActor @Observable
final class CoachOnboardingModel {
    var a = OnboardingAnswers(layers: [])
    var found: CoachFound?
    var today = DateOnly.today
    var step: OnboardingStep = .welcome
    var forward = true
    var loading = true
    var error: String?
    var preview: CoachOnboardingPreview?
    var previewing = false
    var committing = false
    var resumed = false
    var prefilled: Set<String> = []
    /// Started from "Redo coach setup" (saved answers, no draft).
    var redo = false
    /// Dated games added on the basketball step: autosaved with the draft (resumes after a relaunch or on web), saved as
    /// games only by the commit.
    var games: [OnboardingGame] = []
    private var gamesSave: Task<Void, Never>?
    /// Upcoming games already saved (redo): shown with a link to the games screen.
    var savedGames: [CoachGame] = []
    /// "I play on the same day every week": shows the weekly `team_games` slots.
    var weeklyGames = false
    /// Weekly slots hidden by turning the toggle off, restored if it's turned back on.
    var stashedWeekly: [JSONValue] = []
    /// The athlete (or their saved settings) chose a strength split, so the ≥4-sessions upper/lower default isn't applied.
    var splitTouched = false
    /// The "building your plan" animation has played on the reveal (it holds the first preview back for ~2 s so the athlete
    /// sees what the coach weighs; later previews just update in place).
    var revealReady = false
    /// The activities were picked by the athlete (or a saved/draft answer), so entering the step doesn't seed them from the goals.
    var activitiesTouched = false
    /// The active goal (from "New goal"), used to start a first-time setup from it.
    var goal: CoachActiveGoal?

    /// The games sent with the preview and commit: from today on, one per date+time, only while basketball is in the plan.
    var gamesToSend: [OnboardingGame]? {
        guard steps.contains(.hoops) else { return nil }
        var seen = Set<String>()
        let out = games.filter { $0.date >= today }.sorted { ($0.date, $0.time) < ($1.date, $1.time) }.compactMap { g -> OnboardingGame? in
            guard seen.insert("\(g.date) \(g.time)").inserted else { return nil }
            var c = g
            let o = (g.opponent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            c.opponent = o.isEmpty ? nil : String(o.prefix(60))
            c.minutes = min(240, max(20, g.minutes))
            return c
        }
        return out.isEmpty ? nil : Array(out.prefix(30))
    }

    func updateGame(_ id: UUID, _ change: (inout OnboardingGame) -> Void) {
        guard let i = games.firstIndex(where: { $0.id == id }) else { return }
        change(&games[i])
    }

    /// A new game row: a week after the last one (or tomorrow), at the usual game time.
    func addGame() {
        let base = games.last.flatMap { DateOnly.parse($0.date) }.flatMap { Calendar.current.date(byAdding: .day, value: 7, to: $0) }
            ?? Calendar.current.date(byAdding: .day, value: 1, to: DateOnly.parse(today) ?? Date()) ?? Date()
        let time = games.last?.time ?? a.v["team_games"]?.array?.first?["time"]?.string ?? "20:00"
        games.append(OnboardingGame(date: DateOnly.string(base), time: time))
    }

    func setWeeklyGames(_ on: Bool) {
        weeklyGames = on
        let current = a.v["team_games"]?.array ?? []
        if on {
            if current.isEmpty {
                a.set("team_games", .array(stashedWeekly.isEmpty ? [.object(["weekday": .string("tue"), "time": .string("20:00"), "minutes": .number(90)])] : stashedWeekly))
            }
        } else {
            stashedWeekly = current
            a.set("team_games", .array([]))
            prefilled.remove("team_games")
        }
    }

    var steps: [OnboardingStep] {
        OnboardingStep.allCases.filter { s in
            switch s {
            case .race: a.goalStack.contains("race")
            case .hoops: a.sessions("basketball") > 0 || a.goalStack.contains("basketball_performance")
            case .gym: a.sessions("strength") > 0 || a.goalStack.contains { ["strength", "jump_higher", "body_comp"].contains($0) }
            case .fitness: a.sessions("run") > 0 || a.goalStack.contains("race")
            case .longDay: a.sessions("run") > 0 || a.sessions("ride") > 0 || a.goalStack.contains("race")
            case .experience: ["basketball", "run", "strength", "ride"].contains { a.sessions($0) > 0 }
            // "Here's what we found" only when there's watch data to show (most new athletes have none).
            case .found: hasFoundData
            // The lead activity only matters once there's more than one.
            case .lead: OnboardingAnswers.sports.filter { a.sessions($0) > 0 }.count > 1
            default: true
            }
        }
    }
    var index: Int { steps.firstIndex(of: step) ?? 0 }

    /// The next / previous shown step in flow order, also when the current one just stopped being shown (e.g. the race step after
    /// the race goal was dropped by skipping it).
    private func neighbour(_ forward: Bool) -> OnboardingStep? {
        let order = OnboardingStep.allCases
        guard let at = order.firstIndex(of: step) else { return nil }
        let shown = steps
        return forward ? shown.first { order.firstIndex(of: $0)! > at } : shown.last { order.firstIndex(of: $0)! < at }
    }

    /// Watch data was found (Garmin is owner-only; friends usually have none).
    var hasFoundData: Bool {
        guard let f = found else { return false }
        return f.garminConnected || f.activities90 > 0 || f.wellnessDays > 0 || !f.recentRuns.isEmpty || f.weeklyRunKm != nil || f.vdot != nil
    }
    /// Team games are in the plan (weekly slots or dated games), so game-day wording applies.
    var hasTeamGames: Bool { !(a.v["team_games"]?.array ?? []).isEmpty || !games.isEmpty }
    /// "Start" needs something to start: sessions chosen and at least one in the previewed week.
    var previewHasSessions: Bool {
        guard a.totalSessions > 0, let p = preview else { return false }
        return p.week.days.contains { !$0.sessions.isEmpty }
    }

    /// Why Continue is disabled (nil = can continue).
    var blocker: String? {
        switch step {
        case .goals: return a.goalStack.isEmpty ? L("Pick at least one goal", "צריך לבחור לפחות מטרה אחת") : nil
        case .activities: return a.totalSessions == 0 ? L("Pick at least one — or Skip for a simple home plan", "צריך לבחור לפחות אחת — או לדלג לתוכנית ביתית פשוטה") : nil
        case .race:
            let r = a.race
            guard let km = r.km else { return L("Pick a distance", "צריך לבחור מרחק") }
            guard let d = r.date, d >= today else { return L("Pick a race date from today on", "צריך לבחור תאריך מהיום והלאה") }
            if let s = r.seconds, !OnboardingAnswers.paceOk(s, km) { return L("That time is off the charts — check it", "הזמן הזה לא הגיוני — כדאי לבדוק") }
            return nil
        case .sports:
            let t = a.totalSessions
            if t == 0 { return L("Add at least one session", "צריך לפחות אימון אחד") }
            if t > 14 { return L("14 sessions a week is the most the coach plans", "14 אימונים בשבוע זה המקסימום שהמאמן מתכנן") }
            if a.goalStack.contains("race"), a.sessions("run") == 0 {
                return L("Your goal is a race — add at least one run a week", "המטרה היא תחרות ריצה — צריך להוסיף לפחות ריצה אחת בשבוע")
            }
            return nil
        case .fitness:
            if !a.runTargetsOk(today: today) {
                return L("Check your running targets: each needs a distance and a realistic time", "כדאי לבדוק את יעדי הריצה: לכל יעד צריך מרחק וזמן הגיוני")
            }
            guard a.fitnessSource == "race" else { return nil }
            let f = a.v["current_fitness"]
            if let km = f?["raceDistanceKm"]?.number, let s = f?["raceSeconds"]?.intValue, OnboardingAnswers.paceOk(s, km) { return nil }
            return L("That time is off the charts — check it", "הזמן הזה לא הגיוני — כדאי לבדוק")
        case .schedule: return OnboardingAnswers.weekdays.contains(where: a.dayOn) ? nil : L("Pick at least one day", "צריך לבחור לפחות יום אחד")
        default: return nil
        }
    }

    func load(redo: Bool) async {
        loading = true
        defer { loading = false }
        do {
            async let st = CoachAPI.onboardingState()
            async let se = CoachAPI.settings()
            let state = try await st
            let settings = try await se
            today = state.today
            found = state.found
            let draft = redo ? nil : state.progress
            self.redo = redo
            a = OnboardingAnswers(layers: [settings.values, draft?.answers])
            activitiesTouched = settings.onboarded || draft?.answers["sport_mix"] != nil
            // A first-time setup started after "New goal": the goal leads.
            goal = try? await CoachAPI.goal()
            if !settings.onboarded, draft?.answers["goal_stack"] == nil, let g = goal { seed(from: g) }
            prefill(touched: Set((draft?.answers.keys).map(Array.init) ?? []).union(settings.onboarded ? Set(settings.values.keys) : []))
            splitTouched = (settings.onboarded && settings.values["strength_split"] != nil) || draft?.answers["strength_split"] != nil
            weeklyGames = !(a.v["team_games"]?.array ?? []).isEmpty
            if let typed = draft?.games, !typed.isEmpty { games = typed }
            if let s = draft?.step, let resume = OnboardingStep(rawValue: s), resume != .reveal, steps.contains(resume) {
                step = resume
                resumed = true
            }
        } catch { self.error = error.localizedDescription }
        if redo {
            Task {
                if let list = try? await CoachAPI.games() {
                    self.savedGames = list.games.filter { $0.date >= self.today && !$0.isCancelled }
                }
            }
        }
    }

    /// Automatic already plans upper/lower (your routines + the coach's leg sessions), so the count just follows the split.
    private func recommendSplit() {
        guard !splitTouched, a.split == "auto" else { return }
        a.syncStrengthToSplit()
    }

    /// Garmin pre-fill, only where the athlete hasn't answered: usual basketball slots as games, fitness, runs per week.
    private func prefill(touched: Set<String>) {
        guard let f = found else { return }
        if !touched.contains("team_games"), (a.v["team_games"]?.array ?? []).isEmpty, !f.basketballSlots.isEmpty {
            a.set("team_games", .array(f.basketballSlots.prefix(2).map { .object(["weekday": .string($0.weekday), "time": .string($0.time), "minutes": .number(Double(min(240, max(20, $0.minutes))))]) }))
            prefilled.insert("team_games")
        }
        if !touched.contains("current_fitness") {
            if let km = f.weeklyRunKm { a.setIn("current_fitness", ["weeklyKm"], .number(km)) }
            if let km = f.longestRun30Km { a.setIn("current_fitness", ["longestRunKm"], .number(km)) }
            if f.vdot != nil { a.setIn("current_fitness", ["source"], .string("garmin")); prefilled.insert("current_fitness") }
            else if f.weeklyRunKm != nil { a.setIn("current_fitness", ["source"], .string("weekly")); prefilled.insert("current_fitness") }
        }
        if !touched.contains("watch"), f.garminConnected { a.set("watch", .string("garmin")) }
        if !touched.contains("sport_mix"), let r = f.runsPerWeek {
            a.setIn("sport_mix", ["run", "sessions"], .number(Double(max(1, min(6, Int((r + 0.4).rounded()))))))
            prefilled.insert("sport_mix")
        }
    }

    /// The goal from "New goal" as the setup's first goal (and the race, for a run goal).
    private func seed(from g: CoachActiveGoal) {
        a.set("goal_stack", .array([.string(g.coachGoal)]))
        if g.goal.kind == "run", let km = g.goal.distanceKm {
            a.set("race_target", .object(["distanceKm": .number(km), "date": .string(g.goal.date),
                                         "targetSeconds": g.goal.targetSeconds.map { .number(Double($0)) } ?? .null]))
        }
    }

    /// Entering "What do you do?" with nothing picked: start from what the goals imply (a race → running, basketball season →
    /// basketball, strength/jump/fat loss → the gym). The athlete changes it in one tap.
    private func seedActivities() {
        guard !activitiesTouched, a.totalSessions == 0 else { return }
        let g = a.goalStack
        if g.contains("race") { a.setIn("sport_mix", ["run", "sessions"], .number(3)) }
        if g.contains("basketball_performance") { a.setIn("sport_mix", ["basketball", "sessions"], .number(2)) }
        if g.contains(where: { ["strength", "jump_higher", "body_comp"].contains($0) }) { a.setStrengthSessions(g.contains("jump_higher") ? 2 : 3) }
    }

    /// Picks or drops an activity on the activities step (gym and home workouts are both strength, told apart by where).
    func toggleActivity(_ key: String) {
        activitiesTouched = true
        prefilled.remove("sport_mix")
        let defaults = ["run": 3, "basketball": 2, "ride": 2, "mobility": 2]
        switch key {
        case "gym", "home":
            let loc = a.string("training_location")
            let gymOn = a.sessions("strength") > 0 && (loc == "gym" || loc == "both")
            let homeOn = a.sessions("strength") > 0 && (loc == "home" || loc == "both" || loc == "none")
            var gym = gymOn, home = homeOn
            if key == "gym" { gym.toggle() } else { home.toggle() }
            if !gym && !home { a.setStrengthSessions(0); return }
            if a.sessions("strength") == 0 { a.setStrengthSessions(3) }
            a.set("training_location", .string(gym && home ? "both" : gym ? "gym" : "home"))
            if gym, !a.list("equipment").contains("full_gym") { a.toggle("equipment", "full_gym") }
            if !gym { for e in ["full_gym", "barbell"] where a.list("equipment").contains(e) { a.toggle("equipment", e) } }
        default:
            let on = a.sessions(key) > 0
            a.setIn("sport_mix", [key, "sessions"], .number(on ? 0 : Double(defaults[key] ?? 2)))
        }
    }

    /// Skip on a question that needs an answer: a neutral default, so the plan can still be built (all changeable later).
    func applyDefaults() {
        switch step {
        case .goals:
            if a.goalStack.isEmpty { a.set("goal_stack", .array([.string("general_fitness")])) }
        case .activities, .lead, .sports:
            if a.totalSessions == 0 {
                // General fitness at home with nothing but bodyweight: 2 strength + 1 mobility a week.
                a.setStrengthSessions(2)
                a.setIn("sport_mix", ["mobility", "sessions"], .number(1))
                if a.string("training_location") == "gym", !activitiesTouched { a.set("training_location", .string("none")) }
            }
            if a.goalStack.contains("race"), a.sessions("run") == 0 { a.setIn("sport_mix", ["run", "sessions"], .number(2)) }
            if a.totalSessions > 14 {
                for s in OnboardingAnswers.sports where a.totalSessions > 14 && a.sessions(s) > 1 {
                    a.setIn("sport_mix", [s, "sessions"], .number(Double(max(1, a.sessions(s) - (a.totalSessions - 14)))))
                }
            }
        case .race where blocker != nil:
            // No usable race details: the race goal is dropped (a run goal can be added later from "New goal").
            a.toggle("goal_stack", "race")
            if a.goalStack.isEmpty { a.set("goal_stack", .array([.string("general_fitness")])) }
        case .fitness where blocker != nil:
            a.setIn("current_fitness", ["source"], .string("none"))
            a.set("run_targets", .array(a.runTargets.filter { CoachRunText.targetOk($0, today: today) }.map { .object($0) }))
        case .schedule:
            if !OnboardingAnswers.weekdays.contains(where: a.dayOn) {
                for d in OnboardingAnswers.weekdays { a.setIn("available_days", [d, "available"], .bool(true)) }
            }
        default: break
        }
    }

    /// "Skip" on the current question.
    func skip() {
        applyDefaults()
        if let n = neighbour(true) { go(n, forward: true) }
    }

    /// "Skip setup": remembered for the account (every device), so the setup stops opening by itself; Today offers to finish it.
    func skipSetup() async {
        let body = a.draft(today: today)
        try? await CoachAPI.saveOnboardingProgress(step: step.rawValue, answers: body, games: games)
        try? await CoachAPI.skipOnboarding()
        OnboardingGate.markSkipped()
    }

    func go(_ to: OnboardingStep, forward: Bool) {
        self.forward = forward
        if to == .gym { recommendSplit() }
        if to == .activities { seedActivities() }
        if to == .reveal { revealReady = false }
        withAnimation(.smooth(duration: 0.35)) { step = to }
        let body = a.draft(today: today)
        let typed = games
        gamesSave?.cancel()
        Task { try? await CoachAPI.saveOnboardingProgress(step: to.rawValue, answers: body, games: typed) }
        if to == .reveal { Task { await runPreview() } }
    }
    /// Autosaves the typed games (debounced while typing), with the current step and answers, like every step change.
    func gamesChanged() {
        gamesSave?.cancel()
        let body = a.draft(today: today)
        let typed = games
        let current = step.rawValue
        gamesSave = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            try? await CoachAPI.saveOnboardingProgress(step: current, answers: body, games: typed)
        }
    }
    func next() { if blocker == nil, let n = neighbour(true) { go(n, forward: true) } }
    func back() -> Bool { guard let p = neighbour(false) else { return false }; go(p, forward: false); return true }

    /// The settings sent with the preview and commit; a half-filled run target (e.g. on a step that's no longer shown) is left out.
    private var values: [String: JSONValue] {
        var out = a.settings
        if !a.runTargetsOk(today: today) {
            out["run_targets"] = .array(a.runTargets.filter { CoachRunText.targetOk($0, today: today) }.map { .object($0) })
        }
        return out
    }

    func runPreview() async {
        previewing = true
        error = nil
        defer { previewing = false }
        do { preview = try await CoachAPI.onboardingPreview(values, games: gamesToSend) }
        catch let e as APIError { error = e.fields.values.first?.first ?? e.message }
        catch { self.error = error.localizedDescription }
    }

    func commit() async -> Bool {
        committing = true
        defer { committing = false }
        do {
            let r = try await CoachAPI.commitOnboarding(values, weekStart: preview?.week.start, games: gamesToSend)
            let applied = r.plan?.proposal?.state == "Accepted"
            let replaced = r.plan?.replaced?.count ?? 0
            if let pe = r.plan?.planError {
                // Saved, but the planner couldn't build week 1 (e.g. week_empty): say why instead of "waiting for your OK".
                Toaster.shared.show(L("Your answers are saved, but week 1 couldn't be planned: \(pe.message)",
                                      "התשובות נשמרו, אבל לא הצלחנו לתכנן את שבוע 1: \(pe.message)"), error: true)
            } else if replaced > 0 {
                Toaster.shared.show(L("Saved. \(replaced) upcoming week(s) were re-planned; you can undo each for 10 minutes from the plan.",
                                      "נשמר. \(replaced) שבועות קרובים תוכננו מחדש; אפשר לבטל כל אחד במשך 10 דקות מהתוכנית."))
            } else {
                Toaster.shared.show(applied || r.plan == nil ? L("Your coach is set up. Week 1 is on your plan.", "המאמן מוגדר. שבוע 1 בתוכנית שלך.")
                                    : L("Saved. Week 1 is waiting for your OK.", "נשמר. שבוע 1 מחכה לאישור שלך."))
            }
            return true
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            return false
        }
    }
}

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

/// Full-screen onboarding; presented from Coach (auto, until onboarded) and from Settings → Coach ("Redo coach setup").
struct CoachOnboardingView: View {
    var redo = false
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = CoachOnboardingModel()
    @State private var tweak = false
    @State private var confirmSkip = false
    @State private var skipping = false

    var body: some View {
        NavigationStack {
            Group {
                if model.loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.found == nil, let e = model.error {
                    EmptyState(symbol: "exclamationmark.triangle", title: L("Couldn't load your setup", "לא הצלחנו לטעון את ההגדרה"), detail: e)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            screen
                            if model.step != .welcome && model.step != .reveal {
                                Text(L("You can change this any time in Settings → Coach.", "אפשר לשנות את זה בכל רגע בהגדרות ← מאמן."))
                                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 28)
                            }
                        }
                            .id(model.step)
                            // Reduce Motion: a plain cross-fade instead of the slide.
                            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                            .frame(maxWidth: 640)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom) { footer }
                }
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { if !model.back() { close() } } label: { Image(systemName: "chevron.backward") }
                        .accessibilityLabel(Text(L("Back", "חזרה")))
                }
                ToolbarItem(placement: .principal) {
                    if !model.loading && model.step != .welcome {
                        OBProgressBar(index: model.index, count: model.steps.count)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.step.skippable && !model.loading {
                        Button(L("Skip", "דילוג")) { model.skip() }
                            .accessibilityIdentifier("onboarding.skip")
                            .accessibilityHint(Text(L("Uses a sensible default for this question", "משתמש בברירת מחדל סבירה לשאלה הזאת")))
                    }
                    Button { close() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text(redo ? L("Close", "סגירה") : L("Skip setup", "דילוג על ההגדרה")))
                        .accessibilityIdentifier("onboarding.close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load(redo: redo) }
            .sheet(isPresented: $tweak) { OnboardingTweakSheet(model: model) }
            .confirmationDialog(L("Skip the setup?", "לדלג על ההגדרה?"), isPresented: $confirmSkip, titleVisibility: .visible) {
                Button(L("Skip setup", "דילוג על ההגדרה")) { skipSetup() }
                Button(L("Keep going", "להמשיך"), role: .cancel) {}
            } message: {
                Text(L("You'll land in FORMA with neutral defaults. Your answers so far are kept — finish any time from Today or More.",
                       "תגיעו ל-FORMA עם ברירות מחדל ניטרליות. התשובות עד עכשיו נשמרות — אפשר לסיים בכל רגע מ'היום' או מ'עוד'."))
            }
        }
        .interactiveDismissDisabled(model.committing || skipping || !redo)
    }

    /// The X: a redo just closes (nothing changes); a first-time setup asks, then records "skip setup" for the account.
    private func close() {
        if redo { dismiss() } else { confirmSkip = true }
    }

    private func skipSetup() {
        skipping = true
        Task {
            await model.skipSetup()
            skipping = false
            Refresh.shared.bump()
            dismiss()
        }
    }

    @ViewBuilder private var screen: some View {
        switch model.step {
        case .welcome: OBWelcome(model: model, redo: redo)
        case .found: OBFound(model: model)
        case .goals: OBGoals(model: model)
        case .activities: OBActivities(model: model)
        case .lead: OBLead(model: model)
        case .length: OBSessionLength(model: model)
        case .connect: OBConnect(model: model)
        case .race: OBRace(model: model)
        case .sports: OBSports(model: model)
        case .experience: OBExperience(model: model)
        case .fitness: OBFitness(model: model)
        case .schedule: OBSchedule(model: model)
        case .hoops: OBHoops(model: model)
        case .longDay: OBLongDay(model: model)
        case .body: OBBody(model: model)
        case .gym: OBGym(model: model)
        case .style: OBStyle(model: model)
        case .notify: OBNotify(model: model)
        case .reveal: OBReveal(model: model)
        }
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 8) {
            if model.step == .reveal {
                HStack(spacing: 10) {
                    Button(L("Tweak", "התאמה")) { tweak = true }
                        .buttonStyle(.glass).controlSize(.large).disabled(model.preview == nil)
                    Button {
                        Task {
                            if await model.commit() {
                                OnboardingGate.markDone()
                                Refresh.shared.bump()
                                onDone()
                                dismiss()
                            }
                        }
                    } label: {
                        Group { if model.committing { ProgressView() } else { Text(L("Looks good — start", "נראה טוב — מתחילים")) } }
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.large)
                    .disabled(model.preview == nil || !model.revealReady || model.previewing || model.committing || !model.previewHasSessions)
                    .sensoryFeedback(.success, trigger: model.revealReady) { _, ready in ready }
                }
            } else {
                if let b = model.blocker { Text(b).font(.footnote).foregroundStyle(.secondary) }
                Button { model.next() } label: {
                    Text(model.step == .welcome ? (model.resumed ? L("Continue setup", "להמשיך בהגדרה") : L("Let's go", "יאללה"))
                         : model.step == .found && model.hasFoundData ? L("Looks right", "נראה נכון") : L("Continue", "המשך"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.large)
                .disabled(model.blocker != nil)
                .sensoryFeedback(.impact(weight: .light), trigger: model.step)
                .accessibilityIdentifier("onboarding.continue")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

// MARK: - Shared pieces

struct OBHeader: View {
    var kicker: String? = nil
    var title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let kicker { Text(kicker.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(CoachStyle.accent) }
            Text(title).font(.largeTitle.weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.body).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
    }
}

struct OBLabel: View {
    var text: String
    var hint: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            if let hint { Text(hint).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 20).padding(.bottom, 6)
    }
}

/// Big tappable card: icon tile, title, description, a check or priority number when selected.
struct OBCard<Extra: View>: View {
    var selected: Bool
    var title: String
    var detail: String? = nil
    var symbol: String? = nil
    var tint: Color = CoachStyle.accent
    var badge: String? = nil
    var action: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.title3.weight(.semibold))
                        .foregroundStyle(selected ? .white : tint)
                        .frame(width: 46, height: 46)
                        .background(selected ? tint : tint.opacity(0.14), in: .rect(cornerRadius: 14, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    extra
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle().strokeBorder(selected ? .clear : Color(.separator), lineWidth: 2).background(Circle().fill(selected ? tint : .clear))
                    if selected {
                        if let badge { Text(badge).font(.footnote.weight(.bold)).foregroundStyle(.white) }
                        else { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) }
                    }
                }
                .frame(width: 26, height: 26)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(selected ? tint : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: selected)
        .animation(.snappy, value: selected)
    }
}

extension OBCard where Extra == EmptyView {
    init(selected: Bool, title: String, detail: String? = nil, symbol: String? = nil, tint: Color = CoachStyle.accent, badge: String? = nil, action: @escaping () -> Void) {
        self.init(selected: selected, title: title, detail: detail, symbol: symbol, tint: tint, badge: badge, action: action) { EmptyView() }
    }
}

struct OBChip: View {
    var title: String
    var selected: Bool
    var tint: Color = CoachStyle.accent
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14).frame(minHeight: 40)
            .foregroundStyle(selected ? .white : .primary)
            .background(selected ? tint : Color(.secondarySystemGroupedBackground), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// Seven day toggles, Monday first.
struct OBDays: View {
    var tint: Color = CoachStyle.accent
    var isOn: (String) -> Bool
    var disabled: (String) -> Bool = { _ in false }
    var marks: (String) -> [Color] = { _ in [] }
    var toggle: (String) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingAnswers.weekdays, id: \.self) { d in
                let on = isOn(d)
                Button { toggle(d) } label: {
                    VStack(spacing: 4) {
                        Text(CoachWeekdays.short(d)).font(.subheadline.weight(.semibold))
                        HStack(spacing: 2) { ForEach(Array(marks(d).enumerated()), id: \.offset) { Circle().fill(on ? .white : $0.element).frame(width: 5, height: 5) } }.frame(height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(on ? .white : .primary)
                    .background(on ? tint : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(disabled(d))
                .opacity(disabled(d) ? 0.35 : 1)
                .accessibilityLabel(Text(CoachWeekdays.title(d)))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: OnboardingAnswers.weekdays.map(isOn))
    }
}

func sportColor(_ s: String) -> Color { CoachSport.color(s) }
@MainActor func sportName(_ s: String) -> String {
    switch s {
    case "basketball": L("Basketball", "כדורסל")
    case "run": L("Running", "ריצה")
    case "strength": L("Strength", "כוח")
    case "ride": L("Cycling", "רכיבה")
    case "mobility": L("Mobility", "מוביליטי")
    default: s
    }
}
func fmtDuration(_ s: Int) -> String {
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
func fmtPace(_ secPerKm: Int, imperial: Bool) -> String {
    let s = imperial ? Int((Double(secPerKm) * 1.609344).rounded()) : secPerKm
    return String(format: "%d:%02d", s / 60, s % 60)
}
@MainActor func distanceName(_ km: Double) -> String {
    switch km {
    case 5: L("5K", "5 ק״מ")
    case 10: L("10K", "10 ק״מ")
    case 21.0975: L("Half", "חצי מרתון")
    case 42.195: L("Marathon", "מרתון")
    default: "\(km.clean) km"
    }
}

/// h:m:s wheels for a race time.
struct OBTimeWheels: View {
    @Binding var seconds: Int?
    var body: some View {
        let s = seconds ?? 0
        HStack(spacing: 0) {
            wheel(0...9, s / 3600, L("h", "ש׳")) { seconds = nz($0 * 3600 + (s % 3600)) }
            wheel(0...59, (s % 3600) / 60, L("min", "דק׳")) { seconds = nz((s / 3600) * 3600 + $0 * 60 + s % 60) }
            wheel(0...59, s % 60, L("sec", "שנ׳")) { seconds = nz(s - s % 60 + $0) }
        }
        .frame(height: 150)
        .environment(\.layoutDirection, .leftToRight)
    }
    private func nz(_ n: Int) -> Int? { n == 0 ? nil : n }
    private func wheel(_ range: ClosedRange<Int>, _ value: Int, _ unit: String, _ set: @escaping (Int) -> Void) -> some View {
        Picker(unit, selection: Binding(get: { value }, set: set)) {
            ForEach(range, id: \.self) { Text(String(format: "%02d", $0)).monospacedDigit().tag($0) }
        }
        .pickerStyle(.wheel)
        .overlay(alignment: .trailing) { Text(unit).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.trailing, 6) }
    }
}

// MARK: - Screens

private struct OBWelcome: View {
    var model: CoachOnboardingModel
    var redo: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBBrandIntro(sports: icons)
                .padding(.bottom, 24)

            let name = (Session.shared.me?.displayName ?? "").split(separator: " ").first.map(String.init) ?? ""
            let hello = name.isEmpty ? L("Welcome to FORMA. Let's build your plan.", "ברוכים הבאים ל-FORMA. בואו נבנה לכם תוכנית.")
                : L("Welcome, \(name). Let's build your plan.", "ברוכים הבאים, \(name). בואו נבנה לכם תוכנית.")
            OBHeader(kicker: L("Your plan · about 3 minutes", "התוכנית שלך · בערך 3 דקות"),
                     title: redo ? L("Redo your coach setup", "הגדרת המאמן מחדש") : hello,
                     subtitle: redo ? L("Your current answers are filled in. Change what's different and the coach re-plans.", "התשובות הנוכחיות ממולאות. משנים מה שהשתנה, והמאמן מתכנן מחדש.")
                        : L("A coach that plans your whole week around your life, your sports and how recovered you are. A few questions, then you see your first week.",
                            "מאמן שמתכנן את כל השבוע סביב החיים שלכם, הענפים שלכם ומידת ההתאוששות. כמה שאלות, ואז רואים את השבוע הראשון."))
            VStack(spacing: 10) {
                if model.hasFoundData {
                    point("sparkles", L("Uses your watch data so you don't have to type what it already knows", "משתמש בנתוני השעון שלכם כדי שלא תצטרכו להקליד מה שהוא כבר יודע"))
                } else {
                    point("sparkles", L("Any sports, any level — running, strength, cycling, mobility and more", "כל ענף, כל רמה — ריצה, כוח, רכיבה, מוביליטי ועוד"))
                }
                point("calendar", L("Built around your days — busy days and fixed commitments stay put", "בנוי סביב הימים שלכם — ימים עמוסים והתחייבויות קבועות נשארים במקום"))
                point("eye", L("You see the whole plan before anything is saved", "רואים את כל התוכנית לפני שמשהו נשמר"))
                point("forward.fill", L("Every question can be skipped — sensible defaults fill the gaps", "אפשר לדלג על כל שאלה — ברירות מחדל סבירות ממלאות את החסר"))
            }
            if model.resumed { Text(L("Picked up where you left off", "ממשיכים מאיפה שעצרתם")).font(.subheadline.weight(.medium)).foregroundStyle(CoachStyle.accent).padding(.top, 12) }
        }
    }
    /// The sports already in the plan (a redo / resumed draft), else a generic multisport set.
    private var icons: [String] {
        let chosen = OnboardingAnswers.sports.filter { model.a.sessions($0) > 0 }
        return Array((chosen.isEmpty ? ["run", "strength", "ride", "mobility"] : chosen).prefix(4))
    }
    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(CoachStyle.accent).frame(width: 40, height: 40)
                .background(CoachStyle.accent.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
            Text(text).font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }
}

private struct OBFound: View {
    var model: CoachOnboardingModel
    var body: some View {
        let imperial = model.a.string("units") == "imperial"
        let dist: (Double) -> String = { km in (imperial ? km / 1.609344 : km).clean }
        let unit = imperial ? L("mi", "מייל") : L("km", "ק״מ")
        if let f = model.found, model.hasFoundData {
            VStack(alignment: .leading, spacing: 0) {
                OBHeader(kicker: L("\(f.wellnessDays) days of data · \(f.activities90) activities", "\(f.wellnessDays) ימים של נתונים · \(f.activities90) פעילויות"),
                         title: L("Here's what we found", "זה מה שמצאנו"),
                         subtitle: L("From the last 90 days. Confirm it, or fix anything that looks wrong.", "מ-90 הימים האחרונים. אפשר לאשר, או לתקן מה שלא נראה נכון."))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    if let v = f.vo2max { tile("gauge.with.needle", .green, "VO2max", Int(v.value.rounded()).description, nil, sub: CoachStyle.day(v.date)) }
                    if let r = f.restingHr { tile("heart.fill", CoachStyle.rhr, L("Resting HR", "דופק מנוחה"), "\(r)", L("bpm", "פעימות")) }
                    if let m = f.maxHr { tile("waveform.path.ecg", CoachStyle.load, L("Max HR", "דופק מרבי"), "\(m)", L("bpm", "פעימות")) }
                    if let w = f.weeklyRunKm {
                        tile("figure.run", Theme.run, L("Weekly running", "ריצה בשבוע"), dist(w), unit,
                             sub: f.runsPerWeek.map { L("\($0.clean) runs / week", "\($0.clean) ריצות בשבוע") })
                    }
                    if let h = f.hrvAvg7 { tile("waveform", CoachStyle.hrv, L("HRV (7-night avg)", "HRV (ממוצע 7 לילות)"), h.clean, "ms", sub: L("\(f.hrvNights) nights", "\(f.hrvNights) לילות")) }
                    if let s = f.sleepAvgHours { tile("bed.double.fill", CoachStyle.sleep, L("Sleep (14-night avg)", "שינה (ממוצע 14 לילות)"), s.clean, L("h", "ש׳")) }
                    if let l = f.longestRun30Km { tile("chart.line.uptrend.xyaxis", Theme.run, L("Longest run (30 days)", "הריצה הארוכה (30 יום)"), dist(l), unit) }
                }
                if let v = f.vdot, v.source == "best_run" || v.source == "best_run_vo2max", let km = v.distanceKm, let s = v.seconds {
                    Label(L("Best recent effort: \(dist(km)) \(unit) in \(fmtDuration(s))", "המאמץ הטוב האחרון: \(dist(km)) \(unit) ב-\(fmtDuration(s))"), systemImage: "trophy.fill")
                        .font(.subheadline.weight(.medium)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous)).padding(.top, 10)
                }
                if !f.recentRuns.isEmpty {
                    OBLabel(text: L("Recent runs", "ריצות אחרונות"))
                    VStack(spacing: 0) {
                        ForEach(f.recentRuns.prefix(4), id: \.self) { r in
                            HStack {
                                Image(systemName: "figure.run").foregroundStyle(Theme.run).frame(width: 30)
                                VStack(alignment: .leading) { Text(r.title).font(.subheadline.weight(.medium)).lineLimit(1); Text(CoachStyle.day(r.date)).font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    Text("\(dist(r.km)) \(unit)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                    if let p = r.paceSecPerKm { Text("\(fmtPace(p, imperial: imperial))/\(unit)").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                }
                if !f.basketballSlots.isEmpty {
                    OBLabel(text: L("You play basketball on", "אתם משחקים כדורסל ב"))
                    FlowRow(f.basketballSlots.map { "\(CoachWeekdays.short($0.weekday)) ~\($0.time) · \($0.count)×" }, symbol: "basketball.fill", tint: Theme.hoops)
                }
                let sets = setsLines(f, dist: dist, unit: unit)
                if !sets.isEmpty {
                    OBLabel(text: L("What this sets", "מה זה קובע"))
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(sets, id: \.self) { s in
                            Label { Text(s).font(.subheadline) } icon: { Image(systemName: "checkmark.shield.fill").foregroundStyle(.green) }
                        }
                    }
                }
                // Garmin is owner-only: "Garmin isn't connected" is noise for everyone else.
                let missing = f.missing.filter { $0 != "garmin" || f.garminConnected }
                if !missing.isEmpty {
                    OBLabel(text: L("Not in your data", "לא נמצא בנתונים"))
                    FlowRow(missing.map(missingText), symbol: "exclamationmark.circle", tint: .secondary)
                }
                let offTitle = Text(L("Some of this is off?", "משהו פה לא מדויק?")).fontWeight(.semibold).foregroundStyle(.primary)
                let offHint = Text(L("No problem — the next screens let you set it yourself.", "אין בעיה — במסכים הבאים אפשר לקבוע בעצמך."))
                Text("\(offTitle) \(offHint)")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 16)
            }
        } else {
            // No watch data (most new athletes): nothing to connect here, the next screens ask instead.
            VStack(alignment: .leading) {
                OBHeader(title: L("No watch data yet — that's fine", "עדיין אין נתוני שעון — זה בסדר"),
                         subtitle: L("You'll tell us what we need in a few taps. The coach starts gently and learns from the sessions you log.",
                                     "תספרו לנו מה שצריך בכמה לחיצות. המאמן מתחיל בעדינות ולומד מהאימונים שתתעדו."))
                VStack(spacing: 12) {
                    Image(systemName: "hand.tap.fill").font(.system(size: 36)).foregroundStyle(CoachStyle.accent)
                        .frame(width: 64, height: 64).background(CoachStyle.accent.opacity(0.12), in: .rect(cornerRadius: 20, style: .continuous))
                        .accessibilityHidden(true)
                    Text(L("Sports, days, goals — about 3 minutes", "ענפים, ימים, מטרות — בערך 3 דקות"))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 36)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
            }
        }
    }
    /// "What this sets": the answers the found data fills in (web: found.sets).
    private func setsLines(_ f: CoachFound, dist: (Double) -> String, unit: String) -> [String] {
        var out: [String] = []
        if f.vdot != nil { out.append(L("Your training paces (from the best recent effort)", "קצבי האימון שלך (מהמאמץ הטוב האחרון)")) }
        if let m = f.maxHr {
            let rest = f.restingHr.map(String.init) ?? "—"
            out.append(L("Heart-rate zones (max \(m), rest \(rest))", "אזורי דופק (מרבי \(m), מנוחה \(rest))"))
        }
        if let w = f.weeklyRunKm {
            out.append(L("Starting run volume: \(dist(w)) \(unit)/week, +10% a week at most", "נפח ריצה התחלתי: \(dist(w)) \(unit) בשבוע, עלייה של עד 10% בשבוע"))
        }
        if !f.basketballSlots.isEmpty { out.append(L("Your usual basketball days as locked games", "ימי הכדורסל הקבועים שלך כמשחקים נעולים")) }
        return out
    }
    private func missingText(_ m: String) -> String {
        switch m {
        case "garmin": L("Garmin isn't connected", "Garmin לא מחובר")
        case "vo2max": L("No VO2max reading yet", "אין קריאת VO2max")
        case "resting_hr": L("No resting HR", "אין דופק מנוחה")
        case "max_hr": L("No max HR", "אין דופק מרבי")
        case "hrv": L("No HRV nights", "אין לילות HRV")
        case "sleep": L("No sleep data", "אין נתוני שינה")
        case "runs": L("No runs in 90 days", "אין ריצות ב-90 יום")
        default: m
        }
    }
    private func tile(_ symbol: String, _ tint: Color, _ label: String, _ value: String, _ unit: String?, sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).labelStyle(OBTintedLabel(tint: tint))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title.weight(.bold)).monospacedDigit()
                if let unit { Text(unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
            if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct OBTintedLabel: LabelStyle {
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}

/// Wrapping row of pills.
private struct FlowRow: View {
    var items: [String]
    var symbol: String
    var tint: Color
    init(_ items: [String], symbol: String, tint: Color) { self.items = items; self.symbol = symbol; self.tint = tint }
    var body: some View {
        OBFlow { pills }
    }
    @ViewBuilder private var pills: some View {
        ForEach(items, id: \.self) { s in
            Label(s, systemImage: symbol).font(.subheadline.weight(.semibold)).labelStyle(OBTintedLabel(tint: tint))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        }
    }
}

private struct OBGoals: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(spacing: 10) {
            OBHeader(title: L("What are you training for?", "לקראת מה אתם מתאמנים?"),
                     subtitle: L("Pick one or more, in order of priority — the first leads the plan.", "אפשר לבחור כמה, לפי סדר עדיפות — הראשונה מובילה את התוכנית."))
            ForEach(OnboardingAnswers.goals, id: \.self) { g in
                let at = model.a.goalStack.firstIndex(of: g)
                let i = info(g)
                OBCard(selected: at != nil, title: i.0, detail: i.1, symbol: i.2, tint: i.3, badge: at.map { "\($0 + 1)" }) {
                    let adding = at == nil
                    model.a.toggle("goal_stack", g)
                    if adding, g == "race", model.a.race.date == nil {
                        let d = Calendar.current.date(byAdding: .day, value: 84, to: DateOnly.parse(model.today) ?? Date()) ?? Date()
                        model.a.setIn("race_target", ["date"], .string(DateOnly.string(d)))
                    }
                }
            }
        }
    }
    private func info(_ g: String) -> (String, String, String, Color) {
        switch g {
        case "race": (L("Run a race", "לרוץ תחרות"), L("5K to marathon, with a date and a target time", "מ-5 ק״מ עד מרתון, עם תאריך וזמן יעד"), "medal.fill", Theme.run)
        case "basketball_performance": (L("Play better basketball", "לשחק כדורסל טוב יותר"), L("Stay sharp and fresh for game days", "חדים ורעננים לימי המשחק"), "basketball.fill", Theme.hoops)
        case "jump_higher": (L("Jump higher", "לקפוץ גבוה יותר"), L("Power, plyos and strength for your vertical", "כוח מתפרץ, פליומטריקה וכוח לניתור"), "arrow.up.to.line", .purple)
        case "general_fitness": (L("Get fit & healthy", "להיכנס לכושר ולבריאות"), L("More energy, better recovery, feel good", "יותר אנרגיה, התאוששות טובה יותר, מרגישים טוב"), "heart.fill", .green)
        case "body_comp": (L("Lose weight", "לרדת במשקל"), L("Steady load with strength to keep muscle", "עומס יציב וכוח כדי לשמור על שריר"), "flame.fill", .pink)
        case "strength": (L("Build muscle & strength", "לבנות שריר וכוח"), L("Progressive lifting that adds up", "הרמות בהדרגה שמצטברות"), "dumbbell.fill", Theme.strength)
        default: (L("Come back from injury", "לחזור מפציעה"), L("Impact waits until pain allows", "אימפקט מחכה עד שהכאב מאפשר"), "bandage.fill", .teal)
        }
    }
}

private struct OBRace: View {
    var model: CoachOnboardingModel
    var body: some View {
        let r = model.a.race
        let imperial = model.a.string("units") == "imperial"
        let custom = r.km.map { km in !OnboardingAnswers.raceDistances.contains { abs($0 - km) < 0.001 } } ?? false
        let weeks = r.date.flatMap { OBMath.weeksBetween(model.today, $0) }
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Tell us about the race", "ספרו לנו על התחרות"))
            OBLabel(text: L("Distance", "מרחק"))
            OBFlow {
                ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                    OBChip(title: distanceName(d), selected: r.km.map { abs($0 - d) < 0.001 } ?? false, tint: Theme.run) {
                        model.a.setIn("race_target", ["distanceKm"], .number(d))
                    }
                }
                OBChip(title: L("Other", "אחר"), selected: custom, tint: Theme.run) {
                    model.a.setIn("race_target", ["distanceKm"], .number(custom ? (r.km ?? 15) : 15))
                }
            }
            if custom {
                HStack(spacing: 12) {
                    Text(L("Distance in km", "מרחק בק״מ")).font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    TextField("15", value: Binding<Double?>(get: { r.km }, set: { v in
                        if let v { model.a.setIn("race_target", ["distanceKm"], .number(min(100, max(1, v)))) }
                    }), format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.title3.weight(.bold)).monospacedDigit()
                    .frame(width: 90)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10, style: .continuous))
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel(Text(L("Distance in km", "מרחק בק״מ")))
                }
                .obCard()
                .padding(.top, 10)
            }
            OBLabel(text: L("Race date", "תאריך התחרות"))
            HStack(spacing: 12) {
                Image(systemName: "calendar").font(.title3).foregroundStyle(Theme.run)
                    .frame(width: 44, height: 44).background(Theme.run.opacity(0.14), in: .rect(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                DatePicker(L("Race date", "תאריך התחרות"),
                           selection: Binding(get: { DateOnly.parse(r.date ?? "") ?? (DateOnly.parse(model.today) ?? Date()) },
                                              set: { model.a.setIn("race_target", ["date"], .string(DateOnly.string($0))) }),
                           in: (DateOnly.parse(model.today) ?? Date())..., displayedComponents: .date)
                    .labelsHidden()
                Spacer(minLength: 0)
                if let weeks, weeks > 0 {
                    Text(OBPlural.weeksAway(weeks)).font(.footnote.weight(.bold)).foregroundStyle(Theme.run)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.run.opacity(0.12), in: .capsule)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            if let weeks, weeks < 3 {
                Text(L("Under 3 weeks: the plan will be a short sharpen-and-taper.", "פחות מ-3 שבועות: התוכנית תהיה חידוד קצר והורדת עומס."))
                    .font(.footnote).foregroundStyle(.orange).padding(.top, 8)
            }
            OBLabel(text: L("Target time (optional)", "זמן יעד (לא חובה)"))
            VStack(spacing: 8) {
                OBTimeWheels(seconds: Binding(get: { r.seconds }, set: { model.a.setIn("race_target", ["targetSeconds"], $0.map { .number(Double($0)) } ?? .null) }))
                if let s = r.seconds, let km = r.km, km > 0 {
                    let pace = Int((Double(s) / km).rounded())
                    Text(L("That's \(fmtPace(pace, imperial: imperial)) \(imperial ? "/mi" : "/km")", "זה \(fmtPace(pace, imperial: imperial)) \(imperial ? "למייל" : "לק״מ")"))
                        .font(.headline).foregroundStyle(Theme.run).monospacedDigit()
                } else {
                    Text(L("Just finish strong", "רק לסיים חזק")).font(.headline).foregroundStyle(.secondary)
                }
                if let km = r.km, let v = model.found?.vdot, let vd = v.distanceKm, let vs = v.seconds, vd > 0 {
                    let hint = OBMath.riegel(Double(vs), vd, km)
                    Button {
                        model.a.setIn("race_target", ["targetSeconds"], .number((hint / 5).rounded() * 5))
                    } label: {
                        Label(L("From your recent \(distanceName(vd)), about \(fmtDuration(Int(hint.rounded()))) is realistic now.",
                                "לפי ה-\(distanceName(vd)) האחרון שלכם, בערך \(fmtDuration(Int(hint.rounded()))) ריאלי עכשיו."), systemImage: "sparkles")
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(CoachStyle.accent)
                }
                if r.seconds != nil {
                    Button(L("Just finish strong", "רק לסיים חזק")) { model.a.setIn("race_target", ["targetSeconds"], .null) }
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct OBSports: View {
    var model: CoachOnboardingModel
    var body: some View {
        let lead = model.a.leadSport
        // Any chosen sport can lead (running, cycling, mobility…), not just basketball.
        let leads = OnboardingAnswers.sports.filter { model.a.sessions($0) > 0 }
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How many sessions a week?", "כמה אימונים בשבוע?"),
                     subtitle: model.a.sessions("basketball") > 0 ? L("Per sport. Games and team practice count as basketball.", "לכל ענף. משחקים ואימוני קבוצה נספרים ככדורסל.")
                        : L("Per sport. Pick only what you actually do.", "לכל ענף. בוחרים רק מה שבאמת עושים."))
            ForEach(OnboardingAnswers.sports, id: \.self) { s in
                let n = model.a.sessions(s)
                HStack(spacing: 14) {
                    Image(systemName: CoachSport.symbol(s)).font(.title3).foregroundStyle(n > 0 ? .white : .secondary)
                        .frame(width: 46, height: 46).background(n > 0 ? sportColor(s) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(sportName(s)).font(.headline)
                        HStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { i in
                                Capsule().fill(i < n ? sportColor(s) : Color(.tertiarySystemFill)).frame(width: 12, height: 6)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    Spacer(minLength: 0)
                    Stepper(value: Binding(get: { n }, set: {
                        if s == "strength" { model.a.setStrengthSessions($0) } else { model.a.setIn("sport_mix", [s, "sessions"], .number(Double($0))) }
                        model.prefilled.remove("sport_mix")
                    }), in: 0...7) {
                        Text("\(n)").font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(n > 0 ? sportColor(s) : .secondary)
                    }
                    .fixedSize()
                    .accessibilityLabel(Text(sportName(s)))
                    .accessibilityValue(Text("\(n)"))
                }
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            }
            HStack(alignment: .firstTextBaseline) {
                Text(OBPlural.sessionsAWeek(model.a.totalSessions)).font(.headline)
                Spacer(minLength: 8)
                Text(L("Most people do 3–6 sessions a week. Start lower — you can add later.", "רוב האנשים עושים 3–6 אימונים בשבוע. עדיף להתחיל נמוך — אפשר להוסיף אחר כך."))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
            .padding(.top, 6)
            if leads.count > 1 {
                OBLabel(text: L("Lead sport", "ענף מוביל"), hint: L("When a day is tight, the lead sport keeps its slot.", "כשיום עמוס, הענף המוביל שומר על המקום שלו."))
                OBFlow {
                    ForEach(leads, id: \.self) { s in
                        OBChip(title: sportName(s), selected: lead == s, tint: sportColor(s)) { model.a.setLead(s) }
                    }
                }
            }
        }
    }
}

private struct OBExperience: View {
    var model: CoachOnboardingModel
    var body: some View {
        // Only the sports in the plan (the step is hidden when none of these has sessions).
        let shown = ["basketball", "run", "strength", "ride"].filter { model.a.sessions($0) > 0 }
        VStack(alignment: .leading, spacing: 8) {
            OBHeader(title: L("Where are you at?", "איפה אתם עומדים?"),
                     subtitle: L("Pick what's true today, not your best year. You can change it later.", "מה שנכון היום, לא השנה הכי טובה שלך. אפשר לשנות אחר כך."))
            ForEach(shown, id: \.self) { s in
                OBLabel(text: sportName(s))
                ForEach(["beginner", "intermediate", "advanced"], id: \.self) { l in
                    let t = levelTitle(s, l)
                    OBCard(selected: model.a.v["experience"]?[s]?.string == l, title: t.0, detail: t.1, tint: sportColor(s), action: {
                        model.a.setIn("experience", [s], .string(l))
                    }) {
                        let at = ["beginner", "intermediate", "advanced"].firstIndex(of: l) ?? 0
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { i in Capsule().fill(i <= at ? sportColor(s) : Color(.tertiarySystemFill)).frame(width: 24, height: 6) }
                        }
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }
    private func levelTitle(_ s: String, _ l: String) -> (String, String) {
        switch (s, l) {
        case ("basketball", "beginner"): (L("Getting into it", "בהתחלה"), L("Pickup games, still learning the moves", "משחקים שכונתיים, עדיין לומדים את התנועות"))
        case ("basketball", "intermediate"): (L("Regular player", "משחקים באופן קבוע"), L("League or team games most weeks, solid fundamentals", "משחקי ליגה או קבוצה רוב השבועות, יסודות טובים"))
        case ("basketball", _): (L("Competitive", "תחרותי"), L("Organised team, 2+ games a week, years of play", "קבוצה מאורגנת, 2+ משחקים בשבוע, שנים של משחק"))
        case ("run", "beginner"): (L("New to running", "חדשים בריצה"), L("You can run 5 km without stopping, under an hour", "רצים 5 ק״מ בלי לעצור, בפחות משעה"))
        case ("run", "intermediate"): (L("Runs regularly", "רצים באופן קבוע"), L("5 km+ most weeks, no structured plan", "5 ק״מ ומעלה רוב השבועות, בלי תוכנית מסודרת"))
        case ("run", _): (L("Trains with structure", "מתאמנים עם מבנה"), L("10 km+ comfortably, intervals and tempo runs", "10 ק״מ בנוחות, אינטרוולים וריצות טמפו"))
        case ("ride", "beginner"): (L("New to cycling", "חדשים ברכיבה"), L("Rides up to an hour, mostly easy", "רכיבות של עד שעה, בעיקר קלות"))
        case ("ride", "intermediate"): (L("Rides regularly", "רוכבים באופן קבוע"), L("1–2 hour rides most weeks", "רכיבות של 1–2 שעות רוב השבועות"))
        case ("ride", _): (L("Trains with structure", "מתאמנים עם מבנה"), L("Long rides and intervals, maybe events or races", "רכיבות ארוכות ואינטרוולים, אולי גם אירועים או תחרויות"))
        case (_, "beginner"): (L("New to lifting", "חדשים בהרמות"), L("Less than 6 months, learning the main lifts", "פחות מחצי שנה, לומדים את התרגילים המרכזיים"))
        case (_, "intermediate"): (L("Lifts consistently", "מרימים בעקביות"), L("1–3 years, comfortable squatting and hinging", "1–3 שנים, סקוואט ודדליפט בנוחות"))
        default: (L("Experienced lifter", "מרימים מנוסים"), L("3+ years, follows programs, knows RIR", "3+ שנים, עובדים לפי תוכניות, מכירים RIR"))
        }
    }
}

private struct OBFitness: View {
    var model: CoachOnboardingModel
    var body: some View {
        let f = model.a.v["current_fitness"]
        let source = model.a.fitnessSource
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How fit are you right now?", "כמה אתם בכושר עכשיו?"), subtitle: L("This sets your paces and where your running volume starts.", "זה קובע את הקצבים ומאיפה נפח הריצה מתחיל."))
            // The "from my data" estimate only makes sense with watch data (Garmin is owner-only); kept if it's the saved choice.
            if model.hasFoundData || source == "garmin" {
                card("garmin", "applewatch", CoachStyle.accent,
                     model.found?.garminConnected == true ? L("Estimate from my Garmin", "הערכה מה-Garmin שלי") : L("Estimate from my watch data", "הערכה מנתוני השעון שלי"),
                     L("Uses your recent runs and VO2max", "לפי הריצות האחרונות וה-VO2max"))
            }
            card("race", "stopwatch", Theme.run, L("A recent race or time trial", "תחרות או מבחן זמן אחרון"), L("The most accurate way to set paces", "הדרך הכי מדויקת לקבוע קצבים"))
            card("weekly", "point.topleft.down.to.point.bottomright.curvepath", .green, L("Tell you my weekly distance", "להגיד את הנפח השבועי"), L("No race? This sets the starting volume", "בלי תחרות? זה קובע את הנפח ההתחלתי"))
            card("none", "figure.walk", .gray, L("I'm starting from zero", "מתחילים מאפס"), L("Easy, time-based start; paces come later", "התחלה קלה לפי זמן; הקצבים יגיעו אחר כך"))
            if source == "race" {
                VStack(alignment: .leading, spacing: 0) {
                    OBLabel(text: L("Distance", "מרחק"))
                    OBFlow {
                        ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                            OBChip(title: distanceName(d), selected: f?["raceDistanceKm"]?.number.map { abs($0 - d) < 0.001 } ?? false, tint: Theme.run) {
                                edit(["raceDistanceKm"], .number(d))
                            }
                        }
                    }
                    OBLabel(text: L("Time", "זמן"))
                    OBTimeWheels(seconds: Binding(get: { f?["raceSeconds"]?.intValue }, set: { edit(["raceSeconds"], $0.map { .number(Double($0)) } ?? .null) }))
                    if let s = f?["raceSeconds"]?.intValue, let km = f?["raceDistanceKm"]?.number, km > 0, s > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("That puts you at", "זה שם אותך על")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                                    VStack(spacing: 2) {
                                        Text(distanceName(d)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                                        Text(fmtDuration(Int(OBMath.riegel(Double(s), km, d).rounded()))).font(.subheadline.weight(.bold)).monospacedDigit()
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .environment(\.layoutDirection, .leftToRight)
                        }
                        .padding(12)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 16, style: .continuous))
                        .padding(.top, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
                .obCard(22)
            }
            if source == "weekly" || source == "garmin" {
                VStack(alignment: .leading, spacing: 18) {
                    slider(L("Weekly distance", "נפח שבועי"), "weeklyKm", 0...100)
                    slider(L("Longest run lately", "הריצה הארוכה לאחרונה"), "longestRunKm", 0...42)
                    if model.prefilled.contains("current_fitness") { OBFromGarmin(garmin: model.found?.garminConnected == true) }
                }
                .obCard(22)
            }
            OBRunGoals(model: model)
        }
    }
    private func edit(_ path: [String], _ v: JSONValue) {
        model.a.setIn("current_fitness", path, v)
        model.prefilled.remove("current_fitness")
    }
    private func sourceName(_ s: String) -> String {
        switch s {
        case "best_run": L("best recent run", "הריצה הטובה האחרונה")
        case "best_run_vo2max": L("best recent run weighed with Garmin VO2max", "הריצה הטובה האחרונה בשקלול VO2max של Garmin")
        case "garmin_vo2max": L("Garmin VO2max", "VO2max של Garmin")
        default: L("your race", "התחרות שלך")
        }
    }
    private func card(_ key: String, _ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        let on = model.a.fitnessSource == key
        return OBCard(selected: on, title: title, detail: detail, symbol: symbol, tint: tint, action: {
            edit(["source"], .string(key))
            if key == "race", model.a.v["current_fitness"]?["raceDistanceKm"]?.number == nil {
                model.a.setIn("current_fitness", ["raceDistanceKm"], .number(5))
                let v = model.found?.vdot
                let s = v?.distanceKm == 5 ? (v?.seconds ?? 1500) : 1500
                model.a.setIn("current_fitness", ["raceSeconds"], .number(Double(s)))
            }
        }) {
            if on && key == "garmin" {
                if let v = model.found?.vdot {
                    Label("VDOT \(v.value.clean) · \(sourceName(v.source))", systemImage: "sparkles")
                        .font(.footnote.weight(.semibold)).foregroundStyle(CoachStyle.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(CoachStyle.accent.opacity(0.12), in: .capsule)
                        .padding(.top, 4)
                } else {
                    Text(L("No runs or VO2max in your watch data yet, so this can't set paces. Pick another option or add a race.",
                           "עדיין אין ריצות או VO2max בנתוני השעון, אז זה לא יכול לקבוע קצבים. אפשר לבחור אפשרות אחרת או להוסיף תחרות."))
                        .font(.footnote).foregroundStyle(.orange).padding(.top, 4)
                }
            }
        }
    }
    private func slider(_ label: String, _ key: String, _ range: ClosedRange<Double>) -> some View {
        let km = model.a.v["current_fitness"]?[key]?.number ?? 0
        let imperial = model.a.string("units") == "imperial"
        let shown = "\(Int((imperial ? km / 1.609344 : km).rounded())) \(imperial ? L("mi", "מייל") : L("km", "ק״מ"))"
        return VStack(alignment: .leading) {
            HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(shown).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(.green) }
            Slider(value: Binding(get: { km }, set: { edit([key], .number($0.rounded())) }), in: range, step: 1).tint(.green)
                .accessibilityLabel(Text(label))
                .accessibilityValue(Text(shown))
        }
    }
}

/// Running step additions (planner-performance): pace vs completion, extra run targets, preferred quality workouts.
private struct OBRunGoals: View {
    var model: CoachOnboardingModel
    var body: some View {
        let targets = model.a.runTargets
        VStack(alignment: .leading, spacing: 10) {
            OBLabel(text: L("Your running goal", "מטרת הריצה שלך"))
            Toggle(isOn: Binding(get: { model.a.string("run_goal_mode") == "pace" }, set: { model.a.set("run_goal_mode", .string($0 ? "pace" : "auto")) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("I can already finish this distance; I want a faster time", "כבר מסוגלים לסיים את המרחק; רוצים זמן מהיר יותר")).font(.headline)
                    Text(L("The coach adds quality runs for pace instead of building easy volume first.", "המאמן מוסיף ריצות איכות לקצב במקום לבנות קודם נפח קל."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .tint(Theme.run)
            .obCard(22)
            .accessibilityIdentifier("onboarding.runPace")

            OBLabel(text: L("Extra running targets", "יעדי ריצה נוספים"),
                    hint: L("Optional. The coach aims your paces at them.", "לא חובה. המאמן מכוון אליהם את הקצבים."))
            ForEach(Array(targets.enumerated()), id: \.offset) { i, t in targetCard(i, t) }
            if targets.count < CoachRunText.maxTargets {
                OBFlow {
                    OBChip(title: L("Add a target", "הוספת יעד"), selected: false, tint: Theme.run) {
                        setTargets(targets + [["distanceKm": .number(10), "targetSeconds": .number(3000), "date": .null]])
                    }
                }
            }

            OBLabel(text: L("Preferred workouts", "אימונים מועדפים"), hint: L("None picked = the coach rotates all of them.", "בלי בחירה = המאמן מגוון בין כולם."))
            OBFlow {
                ForEach(CoachRunText.workouts, id: \.self) { w in
                    OBChip(title: CoachRunText.workout(w), selected: model.a.list("run_workouts").contains(w), tint: Theme.run) { model.a.toggle("run_workouts", w) }
                }
            }
        }
    }

    private func targetCard(_ i: Int, _ t: [String: JSONValue]) -> some View {
        let imperial = model.a.string("units") == "imperial"
        let km = t["distanceKm"]?.number
        let seconds = t["targetSeconds"]?.intValue
        let today = DateOnly.parse(model.today) ?? Date()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("Target \(i + 1)", "יעד \(i + 1)")).font(.headline)
                Spacer()
                Button(role: .destructive) { setTargets(model.a.runTargets.enumerated().filter { $0.offset != i }.map(\.element)) } label: { Image(systemName: "trash") }
                    .accessibilityLabel(Text(L("Remove target", "הסרת היעד")))
            }
            OBFlow {
                ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                    OBChip(title: distanceName(d), selected: km.map { abs($0 - d) < 0.001 } ?? false, tint: Theme.run) { update(i, "distanceKm", .number(d)) }
                }
            }
            HStack(spacing: 12) {
                Text(L("Distance in km", "מרחק בק״מ")).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                TextField("5", value: Binding<Double?>(get: { km }, set: { v in
                    if let v { update(i, "distanceKm", .number(min(100, max(1, v)))) }
                }), format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.title3.weight(.bold)).monospacedDigit()
                .frame(width: 90)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10, style: .continuous))
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel(Text(L("Distance in km", "מרחק בק״מ")))
            }
            OBTimeWheels(seconds: Binding(get: { seconds }, set: { update(i, "targetSeconds", $0.map { .number(Double($0)) } ?? .null) }))
            if let s = seconds, let km, km > 0 {
                Text(L("That's \(CoachRunText.pace(Double(s) / km, imperial: imperial)) \(imperial ? "/mi" : "/km")",
                       "זה \(CoachRunText.pace(Double(s) / km, imperial: imperial)) \(imperial ? "למייל" : "לק״מ")"))
                    .font(.headline).foregroundStyle(Theme.run).monospacedDigit()
            }
            Toggle(L("By a date", "עד תאריך"), isOn: Binding(get: { t["date"]?.string != nil }, set: { on in
                let d = Calendar.current.date(byAdding: .day, value: 84, to: today) ?? today
                update(i, "date", on ? .string(DateOnly.string(d)) : .null)
            }))
            .tint(Theme.run)
            if let d = t["date"]?.string {
                DatePicker(L("Date", "תאריך"), selection: Binding(get: { DateOnly.parse(d) ?? today }, set: { update(i, "date", .string(DateOnly.string($0))) }),
                           in: today...(Calendar.current.date(byAdding: .year, value: 2, to: today) ?? today), displayedComponents: .date)
            }
            if !CoachRunText.targetOk(t, today: model.today) {
                Text(L("Needs a distance (1–100 km) and a realistic time (2:30–20:00 per km).", "צריך מרחק (1–100 ק״מ) וזמן הגיוני (2:30–20:00 לק״מ)."))
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
        .obCard(22)
    }

    private func setTargets(_ list: [[String: JSONValue]]) { model.a.set("run_targets", .array(list.map { .object($0) })) }
    private func update(_ i: Int, _ key: String, _ v: JSONValue) {
        var list = model.a.runTargets
        guard list.indices.contains(i) else { return }
        list[i][key] = v
        setTargets(list)
    }
}

/// Strength step addition: how strength days are split, with upper × / lower × counts for the upper/lower split.
private struct OBStrengthSplit: View {
    var model: CoachOnboardingModel
    var body: some View {
        let split = model.a.split
        let up = model.a.splitUpper, lo = model.a.splitLower
        let flex: Bool = { if case .bool(false) = model.a.v["strength_split"]?["lowerFlex"] { return false }; return true }()
        VStack(alignment: .leading, spacing: 10) {
            OBLabel(text: L("How to split strength days", "איך לחלק את ימי הכוח"))
            OBFlow {
                ForEach(CoachRunText.splits, id: \.self) { s in
                    OBChip(title: CoachRunText.split(s), selected: split == s, tint: Theme.strength) {
                        model.splitTouched = true
                        model.a.setSplit("split", .string(s))
                    }
                }
            }
            if split == "upper_lower" {
                VStack(alignment: .leading, spacing: 12) {
                    counter(L("Upper sessions", "אימוני פלג גוף עליון"), up, (lo == 0 ? 1 : 0)...4) { model.a.setSplit("upper", .number(Double($0))) }
                    counter(L("Lower sessions", "אימוני רגליים"), lo, (up == 0 ? 1 : 0)...4) { model.a.setSplit("lower", .number(Double($0))) }
                    Text(flex && lo >= 2 ? L("\(up) upper + \(lo) legs a week (legs may drop to 1)", "\(up) עליון + \(lo) רגליים בשבוע (רגליים יכולות לרדת ל-1)")
                         : L("\(up + lo) strength sessions a week", "\(up + lo) אימוני כוח בשבוע")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.strength)
                }
                .obCard(22)
            }
            if split == "upper_lower" || split == "auto" {
                Toggle(isOn: Binding(get: { flex }, set: { model.splitTouched = true; model.a.setSplit("lowerFlex", .bool($0)) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Legs: 1–2, coach decides", "רגליים: 1–2, המאמן מחליט")).font(.subheadline.weight(.semibold))
                        Text(L("Keeps 1 leg session when your other sports already load your legs. Turn off for a fixed number.",
                               "נשאר אימון רגליים אחד כשהענפים האחרים שלכם כבר מעמיסים על הרגליים. כבו למספר קבוע.")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.strength)
                .obCard(22)
            }
        }
    }
    private func counter(_ title: String, _ value: Int, _ range: ClosedRange<Int>, _ set: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            Stepper(value: Binding(get: { value }, set: { model.splitTouched = true; set($0) }), in: range) {
                Text("\(value)×").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(Theme.strength)
            }
            .fixedSize()
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text("\(value)"))
        }
    }
}

private struct OBSchedule: View {
    var model: CoachOnboardingModel
    var body: some View {
        let games = Set((model.a.v["team_games"]?.array ?? []).compactMap { $0["weekday"]?.string })
        let count = OnboardingAnswers.weekdays.filter(model.a.dayOn).count
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("When can you train?", "מתי אפשר להתאמן?"), subtitle: L("Tap the days you're free. The coach only plans on these.", "מסמנים את הימים הפנויים. המאמן מתכנן רק בהם."))
            OBDays(isOn: model.a.dayOn, marks: { games.contains($0) ? [Theme.hoops] : [] }) { d in
                model.a.setIn("available_days", [d, "available"], .bool(!model.a.dayOn(d)))
            }
            Text(OBPlural.days(count)).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.top, 8)
                .contentTransition(.numericText()).animation(.snappy, value: count)
            OBLabel(text: L("Best time of day", "השעה הכי טובה"))
            HStack(spacing: 8) {
                ForEach([("morning", "sunrise.fill", L("Morning", "בוקר"), "07:00–10:00"), ("midday", "sun.max.fill", L("Midday", "צהריים"), "12:00–14:00"),
                         ("evening", "sunset.fill", L("Evening", "ערב"), "18:00–21:00")], id: \.0) { k, symbol, title, hours in
                    let on = model.a.string("preferred_time") == k
                    Button { model.a.set("preferred_time", .string(k)) } label: {
                        VStack(spacing: 5) {
                            Image(systemName: symbol).font(.title2).foregroundStyle(on ? CoachStyle.accent : .secondary)
                            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(hours).font(.caption2).foregroundStyle(.secondary).monospacedDigit().environment(\.layoutDirection, .leftToRight)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? CoachStyle.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

private struct OBHoops: View {
    var model: CoachOnboardingModel
    static let focus = ["shooting", "handle", "finishing", "defense", "athleticism", "conditioning"]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Your basketball week", "שבוע הכדורסל שלך"), subtitle: L("Fixed days stay fixed. The coach plans around them.", "ימים קבועים נשארים קבועים. המאמן מתכנן סביבם."))
            OBLabel(text: L("Do you have upcoming games? Add dates", "יש משחקים קרובים? הוסיפו תאריכים"),
                    hint: L("Nothing hard or jumpy in the 24 h before. The day after is recovery.", "שום דבר קשה או קפיצות ב-24 השעות שלפני. היום שאחרי — התאוששות."))
            datedGames
            Toggle(isOn: Binding(get: { model.weeklyGames }, set: { model.setWeeklyGames($0) })) {
                Text(L("I play on the same day every week", "משחקים באותו יום כל שבוע")).font(.headline)
            }
            .tint(Theme.hoops)
            .obCard(20)
            .padding(.top, 16)
            .accessibilityIdentifier("onboarding.weeklyGames")
            if model.weeklyGames {
                block("team_games", L("Regular weekly games (optional)", "משחקים שבועיים קבועים (לא חובה)"), L("Locked every week, like dated games.", "נעולים בכל שבוע, כמו משחקים לפי תאריך."), Theme.hoops, "trophy.fill")
            }
            block("team_practices", L("Team practice", "אימוני קבוצה"), L("Counted as basketball sessions; not moved.", "נספרים כאימוני כדורסל; לא זזים."), .orange, "basketball.fill")
            OBLabel(text: L("What to work on in your own sessions", "על מה לעבוד באימונים שלך"))
            OBFlow {
                ForEach(Self.focus, id: \.self) { x in
                    OBChip(title: focusName(x), selected: model.a.list("hoops_focus").contains(x), tint: Theme.hoops) { model.a.toggle("hoops_focus", x) }
                }
            }
        }
    }
    /// Dated games: date + time rows (90 min by default), plus the saved games on a redo.
    @ViewBuilder private var datedGames: some View {
        let today = DateOnly.parse(model.today) ?? Date()
        let latest = Calendar.current.date(byAdding: .year, value: 2, to: today) ?? today
        gamesList(today: today, latest: latest)
            .onChange(of: model.games) { _, _ in model.gamesChanged() }
    }

    @ViewBuilder private func gamesList(today: Date, latest: Date) -> some View {
        VStack(spacing: 10) {
            if model.redo || !model.savedGames.isEmpty {
                NavigationLink { CoachGamesView() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar").foregroundStyle(Theme.hoops).accessibilityHidden(true)
                        Text(model.savedGames.isEmpty ? L("Manage saved games", "ניהול המשחקים השמורים")
                             : L("\(model.savedGames.count) upcoming games already saved · Manage", "\(model.savedGames.count) משחקים קרובים כבר שמורים · ניהול"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("onboarding.manageGames")
            }
            ForEach(model.games) { g in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        DatePicker(L("Date", "תאריך"), selection: Binding(get: { DateOnly.parse(g.date) ?? today }, set: { d in model.updateGame(g.id) { $0.date = DateOnly.string(d) } }),
                                   in: today...latest, displayedComponents: .date)
                            .labelsHidden()
                        DatePicker(L("Start", "התחלה"), selection: Binding(get: { CoachSettingText.date(g.time) }, set: { t in model.updateGame(g.id) { $0.time = CoachSettingText.hhmm(t) } }),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Spacer(minLength: 0)
                        Button(role: .destructive) { model.games.removeAll { $0.id == g.id } } label: { Image(systemName: "trash") }
                            .accessibilityLabel(Text(L("Remove game", "הסרת המשחק")))
                    }
                    HStack(spacing: 8) {
                        TextField(L("Opponent (optional)", "יריבה (לא חובה)"), text: Binding(get: { g.opponent ?? "" }, set: { v in model.updateGame(g.id) { $0.opponent = String(v.prefix(60)) } }))
                            .textFieldStyle(.roundedBorder)
                        Stepper(value: Binding(get: { g.minutes }, set: { m in model.updateGame(g.id) { $0.minutes = m } }), in: 20...240, step: 15) {
                            Text(L("\(g.minutes) min", "\(g.minutes) דק׳")).font(.subheadline).monospacedDigit()
                        }
                        .fixedSize()
                        .accessibilityLabel(Text(L("Length", "אורך")))
                    }
                }
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            }
            if model.games.count < 30 {
                Button { model.addGame() } label: { Label(L("Add a game date", "הוספת תאריך משחק"), systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.bordered).tint(Theme.hoops)
                    .accessibilityIdentifier("onboarding.addGame")
            }
        }
    }

    private func focusName(_ x: String) -> String {
        switch x {
        case "shooting": L("Shooting", "קליעה")
        case "handle": L("Ball handling", "כדרור")
        case "finishing": L("Finishing", "סיומות")
        case "defense": L("Defense", "הגנה")
        case "athleticism": L("Athleticism", "אתלטיות")
        default: L("Conditioning", "סיבולת")
        }
    }
    @ViewBuilder private func block(_ key: String, _ title: String, _ hint: String, _ tint: Color, _ symbol: String) -> some View {
        let list = model.a.v[key]?.array ?? []
        OBLabel(text: title, hint: hint)
        VStack(spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.offset) { i, slot in
                VStack(alignment: .leading, spacing: 10) {
                    OBDays(tint: tint, isOn: { slot["weekday"]?.string == $0 }) { d in update(key, i) { $0["weekday"] = .string(d) } }
                    HStack {
                        DatePicker(L("Start", "התחלה"), selection: Binding(get: { CoachSettingText.date(slot["time"]?.string) }, set: { t in update(key, i) { $0["time"] = .string(CoachSettingText.hhmm(t)) } }),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Stepper(value: Binding(get: { slot["minutes"]?.intValue ?? 90 }, set: { m in update(key, i) { $0["minutes"] = .number(Double(m)) } }), in: 30...240, step: 15) {
                            Text(L("\(slot["minutes"]?.intValue ?? 90) min", "\(slot["minutes"]?.intValue ?? 90) דק׳")).monospacedDigit()
                        }
                        .accessibilityLabel(Text(L("Length", "אורך")))
                        Button(role: .destructive) {
                            model.a.set(key, .array(list.enumerated().filter { $0.offset != i }.map(\.element)))
                            model.prefilled.remove(key)
                        } label: { Image(systemName: "trash") }
                            .accessibilityLabel(Text(L("Remove", "הסרה")))
                    }
                    if key == "team_games", model.prefilled.contains("team_games") { OBFromGarmin(garmin: model.found?.garminConnected == true) }
                }
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            }
            if list.count < 4 {
                Button {
                    model.a.set(key, .array(list + [.object(["weekday": .string(key == "team_games" ? "tue" : "mon"), "time": .string(key == "team_games" ? "20:00" : "19:00"), "minutes": .number(90)])]))
                } label: { Label(L("Add", "הוספה"), systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(.bordered).tint(tint)
            }
        }
    }
    private func update(_ key: String, _ i: Int, _ change: (inout [String: JSONValue]) -> Void) {
        var list = model.a.v[key]?.array ?? []
        guard list.indices.contains(i) else { return }
        var o = list[i].objectValue ?? [:]
        change(&o)
        list[i] = .object(o)
        model.a.set(key, .array(list))
        model.prefilled.remove(key)
    }
}

/// Long day and rest day (web: LongDayStep). Game days can't hold the long session; the rest day can't be a game day or the long day.
private struct OBLongDay: View {
    var model: CoachOnboardingModel
    var body: some View {
        let games = Set((model.a.v["team_games"]?.array ?? []).compactMap { $0["weekday"]?.string })
        let practices = Set((model.a.v["team_practices"]?.array ?? []).compactMap { $0["weekday"]?.string })
        let marks: (String) -> [Color] = { d in (games.contains(d) ? [Theme.hoops] : []) + (practices.contains(d) ? [Color.orange] : []) }
        let long = model.a.string("long_session_day")
        let rest = model.a.string("rest_day")
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Pick your long day and rest day", "יום ארוך ויום מנוחה"))
            OBLabel(text: L("Long session", "האימון הארוך"), hint: L("Long run or the longest session of the week.", "ריצה ארוכה או האימון הארוך בשבוע."))
            OBDays(tint: Theme.run, isOn: { long == $0 }, disabled: { games.contains($0) }, marks: marks) { d in
                model.a.set("long_session_day", .string(d))
                if rest == d { model.a.set("rest_day", .string("auto")) }
            }
            if !games.isEmpty || !practices.isEmpty { legend(games: !games.isEmpty, practices: !practices.isEmpty) }
            OBLabel(text: L("Rest day", "יום מנוחה"), hint: L("Optional mobility only.", "רק מוביליטי, אם בא לך."))
            OBCard(selected: rest == "auto", title: L("Let the coach pick", "שהמאמן יבחר"),
                   detail: model.hasTeamGames ? L("Usually the day after your last game.", "בדרך כלל היום שאחרי המשחק האחרון.")
                       : L("The day that best fits your week.", "היום שהכי מתאים לשבוע שלכם."),
                   symbol: "sparkles") { model.a.set("rest_day", .string("auto")) }
            OBDays(tint: .gray, isOn: { rest == $0 }, disabled: { games.contains($0) || $0 == long }, marks: marks) { d in
                model.a.set("rest_day", .string(rest == d ? "auto" : d))
            }
            .padding(.top, 10)
        }
    }
    private func legend(games: Bool, practices: Bool) -> some View {
        HStack(spacing: 14) {
            if games { Label { Text(L("Game", "משחק")) } icon: { Circle().fill(Theme.hoops).frame(width: 7, height: 7) } }
            if practices { Label { Text(L("Team practice", "אימון קבוצה")) } icon: { Circle().fill(Color.orange).frame(width: 7, height: 7) } }
        }
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.top, 8)
        .accessibilityHidden(true)
    }
}

// MARK: Body map

private enum OBInjury {
    static let order = ["active", "recovering", "history"]
    static func color(_ s: String?) -> Color {
        switch s {
        case "active": Color(red: 1, green: 0.231, blue: 0.188)
        case "recovering": Color(red: 1, green: 0.584, blue: 0)
        case "history": Color(red: 0.557, green: 0.557, blue: 0.576)
        default: Color(.tertiarySystemFill)
        }
    }
    @MainActor static func statusName(_ s: String) -> String {
        switch s {
        case "active": L("Hurts now", "כואב עכשיו")
        case "recovering": L("Getting better", "משתפר")
        default: L("Old injury", "פציעה ישנה")
        }
    }
    @MainActor static func effect(_ s: String) -> String {
        switch s {
        case "active": L("High-impact work (plyos, sprints, long runs) waits until it settles.", "עבודה עם אימפקט (קפיצות, ספרינטים, ריצות ארוכות) מחכה עד שזה נרגע.")
        case "recovering": L("The coach keeps an eye on load for this area.", "המאמן שם עין על העומס באזור הזה.")
        default: L("Noted. Prehab stays in your warm-ups.", "נרשם. תרגילי מניעה נשארים בחימום.")
        }
    }
    /// Tap cycles an area: none → active → recovering → history → none.
    static func cycle(_ list: [JSONValue], _ area: String) -> [JSONValue] {
        guard let i = list.firstIndex(where: { $0["area"]?.string == area }) else {
            return list + [.object(["area": .string(area), "status": .string("active")])]
        }
        let at = order.firstIndex(of: list[i]["status"]?.string ?? "") ?? 0
        var out = list
        if at == order.count - 1 { out.remove(at: i) } else { out[i] = .object(["area": .string(area), "status": .string(order[at + 1])]) }
        return out
    }
}

@MainActor private func painName(_ a: String) -> String {
    let he = ["ankle_l": "קרסול שמאל", "ankle_r": "קרסול ימין", "knee_l": "ברך שמאל", "knee_r": "ברך ימין", "hamstring_l": "המסטרינג שמאל",
              "hamstring_r": "המסטרינג ימין", "calf_l": "שוק שמאל", "calf_r": "שוק ימין", "hip": "ירך", "lower_back": "גב תחתון", "shoulder": "כתף",
              "achilles_l": "אכילס שמאל", "achilles_r": "אכילס ימין", "foot": "כף רגל", "other": "אחר"]
    let en = ["ankle_l": "Left ankle", "ankle_r": "Right ankle", "knee_l": "Left knee", "knee_r": "Right knee", "hamstring_l": "Left hamstring",
              "hamstring_r": "Right hamstring", "calf_l": "Left calf", "calf_r": "Right calf", "hip": "Hip", "lower_back": "Lower back", "shoulder": "Shoulder",
              "achilles_l": "Left Achilles", "achilles_r": "Right Achilles", "foot": "Foot", "other": "Other"]
    return L(en[a] ?? CoachPainAreas.title(a), he[a] ?? "")
}

/// The silhouette behind the hotspots: a 200×420 figure drawn part by part (each part filled on its own, so overlaps never cut holes).
private enum OBBodyShapes {
    static let parts: [Path] = {
        var head = Path(); head.addEllipse(in: CGRect(x: 77, y: 15, width: 46, height: 46))
        let neck = Path(roundedRect: CGRect(x: 91, y: 58, width: 18, height: 18), cornerRadius: 6)
        var torso = Path()
        torso.move(to: CGPoint(x: 58, y: 82))
        torso.addQuadCurve(to: CGPoint(x: 142, y: 82), control: CGPoint(x: 100, y: 70))
        torso.addQuadCurve(to: CGPoint(x: 148, y: 100), control: CGPoint(x: 150, y: 86))
        torso.addLine(to: CGPoint(x: 138, y: 160))
        torso.addQuadCurve(to: CGPoint(x: 132, y: 214), control: CGPoint(x: 134, y: 200))
        torso.addLine(to: CGPoint(x: 68, y: 214))
        torso.addQuadCurve(to: CGPoint(x: 62, y: 160), control: CGPoint(x: 66, y: 200))
        torso.addLine(to: CGPoint(x: 52, y: 100))
        torso.addQuadCurve(to: CGPoint(x: 58, y: 82), control: CGPoint(x: 50, y: 86))
        torso.closeSubpath()
        func arm(_ x: CGFloat, _ degrees: CGFloat, _ cx: CGFloat) -> Path {
            let t = CGAffineTransform(translationX: cx, y: 150).rotated(by: degrees * .pi / 180).translatedBy(x: -cx, y: -150)
            return Path(roundedRect: CGRect(x: x, y: 86, width: 22, height: 128), cornerRadius: 11).applying(t)
        }
        let legL = Path(roundedRect: CGRect(x: 70, y: 206, width: 28, height: 182), cornerRadius: 14)
        let legR = Path(roundedRect: CGRect(x: 102, y: 206, width: 28, height: 182), cornerRadius: 14)
        var footL = Path(); footL.addEllipse(in: CGRect(x: 63, y: 393, width: 34, height: 18))
        var footR = Path(); footR.addEllipse(in: CGRect(x: 103, y: 393, width: 34, height: 18))
        return [arm(30, 8, 41), arm(148, -8, 159), legL, legR, footL, footR, torso, neck, head]
    }()
}

private struct OBBodyFigure: View {

    var body: some View {
        Canvas { ctx, size in
            let scale = CGAffineTransform(scaleX: size.width / 200, y: size.height / 420)
            let shading = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(.systemGray5), Color(.systemGray4)]),
                                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            for part in OBBodyShapes.parts { ctx.fill(part.applying(scale), with: shading) }
        }
        .accessibilityHidden(true)
    }
}

/// One side of the body map: the figure with a real button per pain area (44 pt targets, labelled with the area and status).
private struct OBBodyMap: View {
    var side: String
    var title: String
    var injuries: [String: String]
    var tap: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // viewBox 200×420. "_l" is the athlete's left: on the front view it's on the viewer's right (web: body-map.tsx).
    static let spots: [(area: String, side: String, x: CGFloat, y: CGFloat)] = [
        ("shoulder", "front", 60, 90), ("shoulder", "front", 140, 90), ("hip", "front", 100, 204),
        ("knee_r", "front", 84, 292), ("knee_l", "front", 116, 292), ("ankle_r", "front", 84, 372), ("ankle_l", "front", 116, 372),
        ("foot", "front", 78, 402), ("foot", "front", 122, 402),
        ("lower_back", "back", 100, 178), ("hamstring_l", "back", 84, 250), ("hamstring_r", "back", 116, 250),
        ("calf_l", "back", 84, 328), ("calf_r", "back", 116, 328), ("achilles_l", "back", 84, 376), ("achilles_r", "back", 116, 376),
    ]

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    OBBodyFigure()
                    ForEach(Array(Self.spots.enumerated()).filter { $0.element.side == side }, id: \.offset) { _, s in
                        spot(s.area)
                            .position(x: s.x / 200 * geo.size.width, y: s.y / 420 * geo.size.height)
                    }
                }
            }
            .aspectRatio(200 / 420, contentMode: .fit)
            .frame(maxWidth: 150)
            .environment(\.layoutDirection, .leftToRight)
            Text(title.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func spot(_ area: String) -> some View {
        let status = injuries[area]
        let tint = OBInjury.color(status)
        return Button { tap(area) } label: {
            ZStack {
                if status != nil {
                    if status == "active" && !reduceMotion {
                        Circle().fill(tint).frame(width: 24, height: 24)
                            .phaseAnimator([false, true]) { v, big in v.scaleEffect(big ? 1.8 : 1).opacity(big ? 0 : 0.45) } animation: { big in big ? .easeOut(duration: 1.1) : .linear(duration: 0) }
                    }
                    Circle().fill(tint.opacity(0.25)).frame(width: 36, height: 36)
                    Circle().fill(tint).frame(width: 24, height: 24)
                } else {
                    Circle().fill(Color(.secondarySystemGroupedBackground)).frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.secondary, lineWidth: 2))
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .animation(.snappy, value: status)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: status)
        .accessibilityLabel(Text(status.map { "\(painName(area)): \(OBInjury.statusName($0))" } ?? painName(area)))
        .accessibilityAddTraits(status != nil ? .isSelected : [])
        .accessibilityIdentifier("onboarding.body.\(area)")
    }
}

private struct OBBody: View {
    var model: CoachOnboardingModel
    var body: some View {
        let list = model.a.v["injury_flags"]?.array ?? []
        let flags = list.compactMap { j -> (String, String)? in
            guard let a = j["area"]?.string, let s = j["status"]?.string else { return nil }
            return (a, s)
        }
        let byArea = Dictionary(flags, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("Anything hurting, or that used to?", "משהו כואב, או כאב בעבר?"),
                     subtitle: L("Tap an area to mark it. Tap again to change: active → recovering → history.", "לוחצים על אזור כדי לסמן. לחיצה נוספת משנה: כואב ← משתפר ← עבר."))
            HStack(alignment: .top, spacing: 12) {
                OBBodyMap(side: "front", title: L("Front", "מלפנים"), injuries: byArea, tap: cycle)
                OBBodyMap(side: "back", title: L("Back", "מאחור"), injuries: byArea, tap: cycle)
            }
            .padding(.horizontal, 12).padding(.vertical, 20)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
            HStack(spacing: 14) {
                ForEach(OBInjury.order, id: \.self) { s in
                    Label { Text(OBInjury.statusName(s)) } icon: { Circle().fill(OBInjury.color(s)).frame(width: 10, height: 10) }
                }
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            if flags.isEmpty {
                Text(L("No injuries marked.", "לא סומנו פציעות.")).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 4)
            }
            ForEach(flags, id: \.0) { area, status in
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(OBInjury.color(status)).frame(width: 12, height: 12).padding(.top, 5).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(painName(area)) · \(OBInjury.statusName(status))").font(.headline)
                        Text(OBInjury.effect(status)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    let next = status == "active" ? "recovering" : status == "recovering" ? "history" : "active"
                    Button(OBInjury.statusName(next)) { setStatus(area, next) }
                        .font(.footnote.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.secondary)
                }
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
            }
            if flags.contains(where: { $0.1 == "active" }) {
                Label(L("Sharp pain, swelling or numbness? See a physio before training on it.", "כאב חד, נפיחות או נימול? כדאי פיזיותרפיסט לפני שמתאמנים על זה."), systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if !flags.isEmpty {
                Button(L("Nothing to report", "אין מה לדווח")) { model.a.set("injury_flags", .array([])) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
    }
    private func cycle(_ area: String) {
        model.a.set("injury_flags", .array(OBInjury.cycle(model.a.v["injury_flags"]?.array ?? [], area)))
    }
    private func setStatus(_ area: String, _ status: String) {
        let list = (model.a.v["injury_flags"]?.array ?? []).map { j -> JSONValue in
            j["area"]?.string == area ? .object(["area": .string(area), "status": .string(status)]) : j
        }
        model.a.set("injury_flags", .array(list))
    }
}

private struct OBGym: View {
    var model: CoachOnboardingModel
    static let equipment = ["full_gym", "barbell", "dumbbells", "kettlebell", "bands", "pullup_bar", "bench", "box", "bike_trainer", "treadmill", "hoop", "track"]
    static let prefs = ["free_weights", "machines", "bodyweight", "unilateral", "plyometrics", "no_barbell_back"]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Your strength setup", "הסטאפ שלך לכוח"))
            OBLabel(text: L("Where do you lift?", "איפה אתם מתאמנים בכוח?"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach([("gym", "building.2.fill", L("Gym", "חדר כושר")), ("home", "house.fill", L("Home", "בית")),
                         ("both", "dumbbell.fill", L("Both", "גם וגם")), ("none", "bolt.fill", L("Bodyweight anywhere", "משקל גוף בכל מקום"))], id: \.0) { key, symbol, title in
                    OBCard(selected: model.a.string("training_location") == key, title: title, symbol: symbol, tint: Theme.strength) {
                        model.a.set("training_location", .string(key))
                        if key == "gym", !model.a.list("equipment").contains("full_gym") { model.a.toggle("equipment", "full_gym") }
                        // Home / bodyweight: no gym kit, so the strength plan isn't built around a barbell.
                        if key == "home" || key == "none" {
                            for e in ["full_gym", "barbell"] where model.a.list("equipment").contains(e) { model.a.toggle("equipment", e) }
                        }
                    }
                }
            }
            OBLabel(text: L("What do you have?", "מה יש לך?"))
            OBFlow {
                ForEach(shownEquipment, id: \.self) { e in
                    OBChip(title: equipmentName(e), selected: model.a.list("equipment").contains(e), tint: Theme.strength) { model.a.toggle("equipment", e) }
                }
            }
            OBLabel(text: L("Strength focus", "דגש בכוח"))
            Picker(L("Strength focus", "דגש בכוח"), selection: Binding(get: { model.a.string("strength_focus") }, set: { model.a.set("strength_focus", .string($0)) })) {
                Text(L("Athletic", "אתלטי")).tag("athletic_performance")
                Text(L("Muscle", "מסת שריר")).tag("hypertrophy")
                Text(L("Max strength", "כוח מרבי")).tag("max_strength")
                Text(L("Maintain", "שימור")).tag("maintenance")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("Preferences", "העדפות"))
            OBFlow {
                ForEach(Self.prefs, id: \.self) { p in
                    OBChip(title: prefName(p), selected: model.a.list("strength_prefs").contains(p), tint: Theme.strength) { model.a.toggle("strength_prefs", p) }
                }
            }
            OBStrengthSplit(model: model)
        }
    }
    /// "Full gym" only for gym / both; "Hoop access" only with basketball in the plan.
    private var shownEquipment: [String] {
        let loc = model.a.string("training_location")
        return Self.equipment.filter { e in
            switch e {
            case "full_gym": loc == "gym" || loc == "both"
            case "hoop": model.a.sessions("basketball") > 0
            default: true
            }
        }
    }
    private func equipmentName(_ e: String) -> String {
        switch e {
        case "full_gym": L("Full gym", "חדר כושר מלא")
        case "barbell": L("Barbell + rack", "מוט + מתקן")
        case "dumbbells": L("Dumbbells", "משקולות יד")
        case "kettlebell": L("Kettlebell", "קטלבל")
        case "bands": L("Bands", "גומיות")
        case "pullup_bar": L("Pull-up bar", "מתח")
        case "bench": L("Bench", "ספסל")
        case "box": L("Plyo box", "קופסת קפיצות")
        case "bike_trainer": L("Bike / trainer", "אופניים / טריינר")
        case "treadmill": L("Treadmill", "הליכון")
        case "hoop": L("Hoop access", "גישה לסל")
        default: L("Track", "מסלול")
        }
    }
    private func prefName(_ p: String) -> String {
        switch p {
        case "free_weights": L("Free weights", "משקולות חופשיות")
        case "machines": L("Machines", "מכונות")
        case "bodyweight": L("Bodyweight", "משקל גוף")
        case "unilateral": L("Single-leg work", "עבודה על רגל אחת")
        case "plyometrics": L("Jumps / plyos", "קפיצות / פליומטריקה")
        default: L("No heavy back loading", "בלי עומס כבד על הגב")
        }
    }
}

private struct OBStyle: View {
    var model: CoachOnboardingModel
    var body: some View {
        let push = model.a.string("intensity_preference")
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How should your coach talk to you?", "איך המאמן ידבר איתך?"))
            ForEach([("supportive", L("Supportive", "תומך"), L("Solid week. Sleep was short Tuesday, so today's lift is a touch lighter — you'll feel better for it.", "שבוע טוב. ישנתם מעט ביום שלישי, אז האימון היום קצת יותר קל — תרגישו את ההבדל.")),
                     ("direct", L("Direct", "ישיר"), L("Lift moved to Thursday: Wednesday's game. 45 min, RIR 2. Go.", "הכוח זז לחמישי: משחק ברביעי. 45 דק׳, RIR 2. קדימה.")),
                     ("data_nerd", L("Data nerd", "חובב נתונים"), L("ACWR 1.18, HRV 6% under baseline. Holding intensity, trimming volume 10%.", "ACWR 1.18, HRV 6% מתחת לבסיס. שומרים על עצימות, מורידים נפח ב-10%.")),
                     ("drill_sergeant", L("Drill sergeant (light)", "סמל (קליל)"), L("No excuses today. Shoes on, 35 easy, and I mean easy.", "בלי תירוצים היום. נעליים, 35 קל, ואני מתכוון קל."))], id: \.0) { key, title, sample in
                let on = model.a.string("coach_tone") == key
                OBCard(selected: on, title: title, symbol: "bubble.left.fill", action: { model.a.set("coach_tone", .string(key)) }) {
                    Text(sample).font(.subheadline).foregroundStyle(on ? .primary : .secondary).padding(10)
                        .background(on ? CoachStyle.accent.opacity(0.10) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous)).padding(.top, 4)
                }
            }
            OBLabel(text: L("How hard to push", "כמה לדחוף"), hint: pushHint(push))
            Picker(L("How hard to push", "כמה לדחוף"), selection: Binding(get: { push }, set: { model.a.set("intensity_preference", .string($0)) })) {
                Text(L("Conservative", "זהיר")).tag("conservative"); Text(L("Standard", "רגיל")).tag("standard"); Text(L("Aggressive", "אגרסיבי")).tag("aggressive")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("Units", "יחידות"))
            Picker(L("Units", "יחידות"), selection: Binding(get: { model.a.string("units") }, set: { model.a.set("units", .string($0)) })) {
                Text(L("km · kg", "ק״מ · ק״ג")).tag("metric"); Text(L("mi · lb", "מייל · ליברה")).tag("imperial")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("Your watch", "השעון שלך"))
            OBFlow {
                ForEach([("garmin", "Garmin"), ("apple", "Apple Watch"), ("coros", "COROS"), ("none", L("None", "אין"))], id: \.0) { key, title in
                    OBChip(title: title, selected: model.a.string("watch") == key) { model.a.set("watch", .string(key)) }
                }
            }
        }
    }
    private func pushHint(_ p: String) -> String {
        switch p {
        case "conservative": L("Slower build, more recovery.", "בנייה איטית, יותר התאוששות.")
        case "aggressive": L("Faster build when your body handles it.", "בנייה מהירה כשהגוף עומד בזה.")
        default: L("Steady progress, ~10% a week max.", "התקדמות יציבה, עד ~10% בשבוע.")
        }
    }
}

/// Notifications (web: NotifyStep): morning brief, the pre-session reminder and the weekly review day.
private struct OBNotify: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("Stay in the loop", "להישאר בעניינים"),
                     subtitle: L("A nudge before sessions and a short morning brief. No spam — you choose what comes.", "תזכורת לפני אימון ותדריך בוקר קצר. בלי ספאם — אתם בוחרים מה מגיע."))
            OBNotificationPermission()
            Toggle(isOn: Binding(get: { model.a.v["morning_brief"]?.boolValue ?? true }, set: { model.a.set("morning_brief", .bool($0)) })) {
                HStack(spacing: 14) {
                    Image(systemName: "sun.max.fill").font(.title3).foregroundStyle(.orange)
                        .frame(width: 44, height: 44).background(Color.orange.opacity(0.14), in: .rect(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Morning brief", "תדריך בוקר")).font(.headline)
                        Text(L("Readiness and today's session, when you wake.", "מוכנות והאימון של היום, כשאתם קמים.")).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .tint(CoachStyle.accent)
            .obCard(22)
            VStack(alignment: .leading, spacing: 12) {
                Label { Text(L("Before a session", "לפני אימון")).font(.headline) } icon: { Image(systemName: "bell.fill").foregroundStyle(CoachStyle.accent) }
                Picker(L("Before a session", "לפני אימון"), selection: Binding(get: { model.a.string("pre_session_reminder") }, set: { model.a.set("pre_session_reminder", .string($0)) })) {
                    Text(L("Off", "כבוי")).tag("off"); Text(L("15 min", "15 דק׳")).tag("15"); Text(L("30 min", "30 דק׳")).tag("30"); Text(L("1 h", "שעה")).tag("60")
                }
                .pickerStyle(.segmented)
            }
            .obCard(22)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label { Text(L("Weekly review", "סיכום שבועי")).font(.headline) } icon: { Image(systemName: "target").foregroundStyle(.green) }
                    Text(L("How the week went and what's next.", "איך היה השבוע ומה הלאה.")).font(.subheadline).foregroundStyle(.secondary)
                }
                OBDays(tint: .green, isOn: { model.a.string("weekly_review_day") == $0 }) { model.a.set("weekly_review_day", .string($0)) }
            }
            .obCard(22)
        }
    }
}

// MARK: Small shared pieces for the screens

private struct OBFromGarmin: View {
    /// Garmin is owner-only: everyone else sees the generic "from your watch data".
    var garmin = false
    var body: some View {
        Label(garmin ? L("From your Garmin", "מה-Garmin שלך") : L("From your watch data", "מנתוני השעון שלכם"), systemImage: "sparkles")
            .font(.caption.weight(.semibold)).foregroundStyle(CoachStyle.accent)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(CoachStyle.accent.opacity(0.12), in: .capsule)
    }
}

enum OBMath {
    /// Riegel's T2 = T1·(D2/D1)^1.06 (display only; the server owns VDOT).
    static func riegel(_ seconds: Double, _ fromKm: Double, _ toKm: Double) -> Double {
        fromKm > 0 ? seconds * pow(toKm / fromKm, 1.06) : seconds
    }
    /// Whole weeks from `from` to `to` (YYYY-MM-DD), counting a partial week (web: weeksBetween).
    static func weeksBetween(_ from: String, _ to: String) -> Int? {
        guard let a = DateOnly.parse(from), let b = DateOnly.parse(to) else { return nil }
        let days = (b.timeIntervalSince(a) / 86_400).rounded()
        return max(0, Int(((days + 1) / 7).rounded(.up)))
    }
}

/// Chips that wrap onto new lines.
struct OBFlow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        let layout = OBFlowLayout()
        layout { content() }
    }
}

/// Wrapping row layout (RTL is mirrored by SwiftUI).
struct OBFlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxWidth { y += row + spacing; x = 0; row = 0 }
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            v.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

extension View {
    func obCard(_ radius: CGFloat = 20) -> some View {
        padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Reveal

private struct OBReveal: View {
    var model: CoachOnboardingModel
    /// A week-1 session opened from the preview (content and why only: nothing is saved yet).
    @State private var detail: CoachSessionView?
    private static let phaseColors: [String: Color] = ["base": .green, "build": .orange, "peak": .red, "taper": CoachStyle.accent, "deload": .gray, "in_season": Theme.hoops]
    var body: some View {
        let failed = model.error != nil && !model.previewing && model.preview == nil
        if !failed && !(model.revealReady && model.preview != nil) {
            // The "building your plan" screen plays while the real preview is computed, and at least through its steps.
            OBBuilding(games: model.hasTeamGames, model: model) { model.revealReady = true }
        } else if let p = model.preview {
            content(p).opacity(model.previewing ? 0.6 : 1)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                .sheet(item: $detail) { s in CoachSessionDetailSheet(session: s, preview: true) }
        } else if let e = model.error, !model.previewing {
            VStack(spacing: 12) {
                Text(L("Couldn't build the preview.", "לא הצלחנו לבנות את התצוגה.")).font(.title3.weight(.bold))
                Text(e).font(.footnote).foregroundStyle(.secondary)
                Button(L("Try again", "לנסות שוב")) { Task { await model.runPreview() } }.buttonStyle(.glassProminent).tint(CoachStyle.accent)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 60)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 60)
        }
    }

    @ViewBuilder private func content(_ p: CoachOnboardingPreview) -> some View {
        let imperial = model.a.string("units") == "imperial"
        let unit = imperial ? L("mi", "מייל") : L("km", "ק״מ")
        let name = (Session.shared.me?.displayName ?? "").split(separator: " ").first.map(String.init) ?? ""
        let sessions = p.week.days.reduce(0) { $0 + $1.sessions.count }
        let totalWeeks = max(1, p.phases.reduce(0) { $0 + $1.weeks })
        // Running sections (paces, km) only for runners; zones for running or cycling, and only when there are zones.
        let running = model.a.sessions("run") > 0 || model.a.goalStack.contains("race")
        let hasZones = !(p.hrZones?.zones.isEmpty ?? true)
        let zones: CoachOnboardingPreview.Zones? = (running || model.a.sessions("ride") > 0) && hasZones ? p.hrZones : nil
        VStack(alignment: .leading, spacing: 12) {
            OBRevealBadge()
            OBHeader(kicker: L("Your plan is ready", "התוכנית שלך מוכנה"),
                     title: name.isEmpty ? L("Here's your first week", "זה השבוע הראשון שלך") : L("Here's your first week, \(name)", "זה השבוע הראשון שלך, \(name)"),
                     subtitle: subtitle(p.goal))
            OBPlanSummary(model: model, sessions: sessions)
            if model.previewing {
                Label(L("Updating…", "מעדכן…"), systemImage: "arrow.triangle.2.circlepath").font(.subheadline).foregroundStyle(.secondary)
            }
            if let g = p.goal, g.kind == "race" {
                HStack(spacing: 10) {
                    stat(L("Predicted now", "תחזית עכשיו"), g.predictedSeconds.map(fmtDuration) ?? "–", .primary)
                    stat(L("Target", "יעד"), g.targetSeconds.map(fmtDuration) ?? "–", Theme.run)
                }
            }
            if let f = p.focus {
                Label(f == "pace" ? L("Training for pace: quality runs lead", "אימון לקצב: ריצות האיכות מובילות")
                                  : L("Training to finish: easy volume first", "אימון לסיום: קודם נפח קל"),
                      systemImage: f == "pace" ? "speedometer" : "flag.checkered")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.run)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Theme.run.opacity(0.12), in: .capsule)
            }
            if let ts = p.targets, !ts.isEmpty {
                section(L("Your targets", "היעדים שלך"), "scope", Theme.run) {
                    ForEach(Array(ts.enumerated()), id: \.offset) { _, t in targetRow(t, unit: unit, imperial: imperial) }
                }
            }
            section(L("The road ahead", "הדרך קדימה"), "chart.line.uptrend.xyaxis", .green) {
                GeometryReader { geo in
                    let total = max(1, p.phases.reduce(0) { $0 + $1.weeks })
                    HStack(spacing: 3) {
                        ForEach(p.phases, id: \.self) { ph in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(phaseName(ph.key)).font(.caption.weight(.bold)).lineLimit(1)
                                Text(L("\(ph.weeks) wk", "\(ph.weeks) שב׳")).font(.caption2).lineLimit(1).opacity(0.85)
                            }
                            .foregroundStyle(.white).padding(.horizontal, 6)
                            .frame(width: max(48, geo.size.width * Double(ph.weeks) / Double(total) - 3), height: 46, alignment: .leading)
                            .background(Self.phaseColors[ph.key] ?? CoachStyle.accent, in: .rect(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .frame(height: 46)
                .accessibilityElement(children: .combine)
                HStack {
                    Label { Text(L("You are here", "אתם כאן")) } icon: { Circle().fill(CoachStyle.accent).frame(width: 8, height: 8) }
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if let d = p.goal?.date {
                        Text("\(CoachStyle.day(d)) · \(OBPlural.weeks(totalWeeks))").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
            }
            section(L("Week 1", "שבוע 1"), "calendar", CoachStyle.accent) {
                VStack(spacing: 8) {
                    let hours = ((p.week.totalMinutes ?? 0) / 60 * 10).rounded() / 10
                    Text("\(OBPlural.sessions(sessions)) · \(OBPlural.hardDays(p.week.hardDays ?? 0)) · \(hours.clean)\(L("h", "ש׳"))")
                        .font(.footnote.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(p.week.days) { day in
                        HStack(alignment: .top, spacing: 10) {
                            Text(CoachStyle.day(day.date)).font(.caption.weight(.bold)).frame(width: 62, alignment: .leading).padding(.top, 8)
                            VStack(spacing: 6) {
                                if day.sessions.isEmpty {
                                    Text(L("Rest", "מנוחה")).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                        .padding(.horizontal, 10).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(.secondary.opacity(0.5)))
                                }
                                ForEach(day.sessions) { s in
                                    Button { detail = s } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: CoachSport.symbol(s.sport)).foregroundStyle(.white).frame(width: 28, height: 28).background(CoachSport.color(s.sport), in: .circle)
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack(spacing: 4) {
                                                Text(s.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(2)
                                                if s.locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                                                if s.hard { Circle().fill(.red).frame(width: 6, height: 6) }
                                            }
                                            Text([s.startTime, s.minutes.map { "\(Int($0))′" }, s.km.map { "\($0.clean) km" }].compactMap { $0 }.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                            if s.isOwnerRoutine {
                                                Text(s.isUnlinkedSlot ? L("Your own upper session · create or pick its routine", "אימון עליון משלכם · צרו או בחרו לו שגרה") : L("Your routine · the coach only schedules it", "השגרה שלך · המאמן רק משבץ"))
                                                    .font(.caption2.weight(.semibold)).foregroundStyle(Theme.strength)
                                            }
                                            if let focus = s.legFocus {
                                                Text(L("Focus this week: \(focus)", "הדגש השבוע: \(focus)"))
                                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
                                    }
                                    .padding(8).background(CoachSport.color(s.sport).opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
                                    .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(Text(L("Shows what's in this session and why", "מציג מה יש באימון ולמה")))
                                }
                            }
                        }
                    }
                    if !p.week.dropped.isEmpty {
                        Text(L("Didn't fit", "לא נכנס")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(p.week.dropped, id: \.self) { d in
                            Text("\(d.title) — \(d.reason)").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            section(L("Weekly load", "עומס שבועי"), "gauge.with.needle", CoachStyle.load) {
                HStack {
                    stat(p.weeklyLoad.recent.map { L("vs \(Int($0.rounded())) lately", "מול \(Int($0.rounded())) לאחרונה") } ?? L("Load", "עומס"), "\(Int(p.weeklyLoad.planned.rounded()))", .primary)
                    if running {
                        stat(L("Running", "ריצה"), "\((imperial ? p.startingVolume.runKm / 1.609344 : p.startingVolume.runKm).clean) \(unit)", Theme.run)
                    }
                    stat(L("Total time", "זמן כולל"), "\(p.startingVolume.minutes)′", .primary)
                }
                if let r = p.weeklyLoad.rampPct { Text(L("\(r > 0 ? "+" : "")\(r)% vs lately", "\(r > 0 ? "+" : "")\(r)% לעומת לאחרונה")).font(.footnote.weight(.semibold)).foregroundStyle(abs(r) > 15 ? .orange : .green) }
            }
            if running {
                section(L("Your paces", "הקצבים שלך"), "stopwatch", Theme.run) {
                    if let pc = p.paces {
                        if p.goalPaces != nil { Text(L("Current", "נוכחי")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                        paceRows(pc, unit: unit, imperial: imperial)
                        Text(L("From \(paceSource(pc.source)) · VDOT \(pc.vdot.clean)", "לפי \(paceSource(pc.source)) · VDOT \(pc.vdot.clean)")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L("No paces yet — log a run or add a race time and the coach sets them.", "עדיין אין קצבים — מתעדים ריצה או מוסיפים זמן תחרות.")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let gp = p.goalPaces {
                        Divider()
                        Text(L("At your goal", "ביעד שלך")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.run)
                        paceRows(gp, unit: unit, imperial: imperial)
                        Text(L("VDOT \(gp.vdot.clean) at the goal", "VDOT \(gp.vdot.clean) ביעד")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let z = zones {
                section(L("Heart-rate zones", "אזורי דופק"), "heart.fill", CoachStyle.rhr) {
                    HStack(spacing: 3) {
                        ForEach(z.zones, id: \.self) { zone in
                            VStack(spacing: 0) { Text("Z\(zone.zone)").font(.caption2.weight(.bold)); Text("\(zone.minBpm)–\(zone.maxBpm)").font(.caption2).monospacedDigit() }
                                .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 36)
                                .background([Color.gray, .cyan, .green, .orange, .red][min(4, max(0, zone.zone - 1))], in: .rect(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    let mx = z.maxHeartRate.map(String.init) ?? "—"
                    let rest = z.restingHeartRate.map(String.init) ?? "—"
                    let method = z.method == "reserve" ? L("heart-rate reserve", "רזרבת דופק") : z.method == "max" ? L("% of max", "% מהמרבי") : z.method
                    Text(L("Max \(mx) · rest \(rest) · \(method)", "מרבי \(mx) · מנוחה \(rest) · \(method)")).font(.caption).foregroundStyle(.secondary)
                }
            }
            section(L("Why it looks like this", "למה זה נראה ככה"), "list.bullet", CoachStyle.accent) {
                ForEach(Array(p.why.enumerated()), id: \.offset) { _, w in
                    if let line = whyText(w, unit: unit, imperial: imperial) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { Circle().fill(CoachStyle.accent).frame(width: 6, height: 6); Text(line).font(.subheadline) }
                    }
                }
            }
        }
    }

    private func paceSource(_ s: String) -> String {
        switch s {
        case "best_run": L("best recent run", "הריצה הטובה האחרונה")
        case "best_run_vo2max": L("best recent run weighed with Garmin VO2max", "הריצה הטובה האחרונה בשקלול VO2max של Garmin")
        case "garmin_vo2max": L("Garmin VO2max", "VO2max של Garmin")
        case "race": L("your race", "התחרות שלך")
        default: s
        }
    }

    @ViewBuilder private func paceRows(_ pc: CoachOnboardingPreview.Paces, unit: String, imperial: Bool) -> some View {
        ForEach([(L("Easy", "קל"), pc.easy), (L("Marathon", "מרתון"), pc.marathon), (L("Threshold", "סף"), pc.threshold), (L("Interval", "אינטרוול"), pc.interval), (L("Repetition", "חזרות"), pc.repetition)], id: \.0) { n, r in
            HStack { Text(n); Spacer(); Text(r.map { fmtPace($0, imperial: imperial) }.joined(separator: "–") + " /\(unit)").monospacedDigit().fontWeight(.semibold) }.font(.subheadline)
        }
    }

    /// "10 km · by 12 Mar · 45:00" and "now 4:48/km → goal 4:30/km".
    private func targetRow(_ t: CoachOnboardingPreview.Target, unit: String, imperial: Bool) -> some View {
        let kind = t.kind == "race" ? L("Race", "תחרות") : L("Target", "יעד")
        let head = [t.distanceKm.map(distanceName), t.date.map { L("by \(CoachStyle.day($0))", "עד \(CoachStyle.day($0))") },
                    t.targetSeconds.map { fmtDuration(Int($0.rounded())) }].compactMap { $0 }
        let perUnit = imperial ? "/mi" : "/km"
        let now = t.currentPace.map { CoachRunText.pace($0, imperial: imperial) }
        let goal = t.goalPace.map { CoachRunText.pace($0, imperial: imperial) }
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(kind) · \(head.joined(separator: " · "))").font(.subheadline.weight(.semibold))
            if let now, let goal {
                Text(L("now \(now)\(perUnit) → goal \(goal)\(perUnit)", "עכשיו \(now) \(imperial ? "למייל" : "לק״מ") ← יעד \(goal) \(imperial ? "למייל" : "לק״מ")"))
                    .font(.subheadline).monospacedDigit().foregroundStyle(Theme.run)
            } else if let goal {
                Text(L("goal \(goal)\(perUnit)", "יעד \(goal) \(imperial ? "למייל" : "לק״מ")")).font(.subheadline).monospacedDigit().foregroundStyle(Theme.run)
            }
            if let cs = t.currentSeconds, cs > 0 {
                Text(L("You'd run about \(fmtDuration(Int(cs.rounded()))) today", "היום הייתם רצים בערך \(fmtDuration(Int(cs.rounded())))")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "5K on 12 March" for a race, "Built around get fitter" otherwise (web: raceTitle / noRaceTitle).
    private func subtitle(_ g: CoachOnboardingPreview.Goal?) -> String {
        if let g, g.kind == "race", let d = g.date {
            let dist = g.distanceKm.map(distanceName) ?? ""
            return L("\(dist) on \(CoachStyle.day(d))", "\(dist) ב-\(CoachStyle.day(d))")
        }
        let goal: String = switch g?.kind ?? "general_fitness" {
        case "basketball_performance": L("basketball season", "עונת כדורסל")
        case "jump_higher": L("jump higher", "לקפוץ גבוה יותר")
        case "body_comp": L("lose fat", "לרדת בשומן")
        case "strength": L("get stronger", "להתחזק")
        case "return_from_injury": L("come back from injury", "לחזור מפציעה")
        case "race": L("a race", "תחרות ריצה")
        default: L("get fitter", "להיות בכושר")
        }
        return L("Built around \(goal)", "נבנה סביב \(goal)")
    }

    private func stat(_ label: String, _ value: String, _ tint: Color) -> some View {

        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func section<C: View>(_ title: String, _ symbol: String, _ tint: Color, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.headline).labelStyle(OBTintedLabel(tint: tint))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func phaseName(_ k: String) -> String {
        switch k {
        case "base": L("Base", "בסיס")
            case "build": L("Build", "בנייה")
            case "peak": L("Peak", "שיא")
            case "taper": L("Taper", "הורדת עומס")
        case "deload": L("Deload", "שבוע קל")
            case "in_season": L("In-season", "בעונה")
            default: k
        }
    }

    private func whyText(_ w: CoachOnboardingPreview.Why, unit: String, imperial: Bool) -> String? {
        let p = w.params
        let days = (p["days"]?.array ?? []).compactMap(\.string).map(CoachWeekdays.short).joined(separator: ", ")
        let km: (String) -> String = { k in p[k]?.number.map { (imperial ? $0 / 1.609344 : $0).clean } ?? "–" }
        switch w.code {
        case "game_lock": return L("Games on \(days) are locked; nothing hard the day before.", "המשחקים ב\(days) נעולים; שום דבר קשה יום לפני.")
        case "practice_lock": return L("Team practice on \(days) stays where it is.", "אימון הקבוצה ב\(days) נשאר במקום.")
        case "recovery_after_game": return L("The day after a game is easy recovery (a light spin, walk or shooting).", "היום שאחרי משחק — התאוששות קלה (רכיבה קלה, הליכה או קליעה).")
        case "long_day": return L("Long run on \(CoachWeekdays.short(p["day"]?.string ?? "")), as you chose (\(km("km")) \(unit)).", "ריצה ארוכה ב\(CoachWeekdays.short(p["day"]?.string ?? "")), כמו שבחרתם (\(km("km")) \(unit)).")
        case "ramp": return L("Running starts near what you've been doing (\(km("recentKm")) \(unit)/week) and grows at most \(p["cap"]?.intValue ?? 10)% a week.",
                               "הריצה מתחילה קרוב למה שעשיתם (\(km("recentKm")) \(unit) בשבוע) ועולה עד \(p["cap"]?.intValue ?? 10)% בשבוע.")
        case "hard_cap": return L("\(p["hardDays"]?.intValue ?? 0) hard days this week; your limit is \(p["max"]?.intValue ?? 0).", "\(p["hardDays"]?.intValue ?? 0) ימים קשים השבוע; המגבלה שלך \(p["max"]?.intValue ?? 0).")
        case "injury": return L("Your \(CoachPainAreas.title(p["area"]?.string ?? "")) is marked as hurting: no plyos or sprints until it settles.", "ה\(CoachPainAreas.title(p["area"]?.string ?? "")) מסומן ככואב: בלי קפיצות וספרינטים עד שזה נרגע.")
        case "deload": return L("Your data shows carried fatigue, so week 1 is a lighter deload week.", "הנתונים מראים עייפות מצטברת, אז שבוע 1 קל.")
        case "paces_from":
            let src = paceSource(p["source"]?.string ?? "")
            let v = p["vdot"]?.number?.clean ?? "–"
            return L("Paces come from \(src) (VDOT \(v)).", "הקצבים לפי \(src) (VDOT \(v)).")
        case "paces_missing": return L("No pace data yet: runs are by effort and heart rate for now.", "עדיין אין נתוני קצב: בינתיים לפי תחושה ודופק.")
        case "dropped": return L("\(p["count"]?.intValue ?? 0) session(s) didn't fit your days without breaking a rule.", "\(p["count"]?.intValue ?? 0) אימונים לא נכנסו בלי לשבור כלל.")
        case "pace_focus":
            let q = p["quality"]?.intValue ?? 2
            return L("\(q) quality runs because you're training for pace, not completion", "\(q) ריצות איכות כי אתם מתאמנים על קצב, לא רק על סיום")
        case "completion_focus": return L("Easy volume first: the goal is to finish the distance", "קודם נפח קל: המטרה היא לסיים את המרחק")
        case "quality_types":
            let types = (p["types"]?.array ?? []).compactMap(\.string).map(CoachRunText.workout).joined(separator: ", ")
            return types.isEmpty ? nil : L("This week's quality: \(types)", "האיכות של השבוע: \(types)")
        case "phase":
            let ph = p["phase"]?.string ?? ""
            let base: String = switch ph {
            case "base": L("Base phase: strides, hills and controlled threshold", "שלב בסיס: סטריידים, עליות וסף מבוקר")
            case "build": L("Build phase: threshold and VO2max intervals", "שלב בנייה: סף ואינטרוולים של VO2max")
            case "peak": L("Peak phase: race-specific sessions", "שלב שיא: אימונים ספציפיים לתחרות")
            case "taper": L("Taper: less volume, the sharpness stays", "הורדת עומס: פחות נפח, החדות נשארת")
            default: phaseName(ph)
            }
            guard let w = p["weeksToRace"]?.intValue else { return base }
            return base + L(" · \(w) weeks to the race", " · \(w) שבועות לתחרות")
        case "lower_on_hard_days": return L("Lower body is stacked on hard days (or the day after) to keep easy days easy", "הרגליים צמודות לימים הקשים (או ליום שאחריהם) כדי שהימים הקלים יישארו קלים")
        case "upper_on_easy_days": return L("Upper body goes with easy days", "פלג גוף עליון משובץ בימים הקלים")
        case "strength_split":
            let u = p["upper"]?.intValue ?? 0, l = p["lower"]?.intValue ?? 0
            return L("Strength: \(u) upper and \(l) lower sessions", "כוח: \(u) אימוני פלג גוף עליון ו-\(l) אימוני רגליים")
        case "paces_effort":
            let when = (p["date"]?.string).map(CoachStyle.day) ?? ""
            let time = (p["seconds"]?.intValue).map(CoachRunText.duration) ?? "–"
            let ev = p["effortVdot"]?.number?.clean ?? "–"
            if case .bool(true) = p["blended"] {
                let vo2 = p["vo2max"]?.number?.clean ?? "–"
                return L("Set by your \(km("km")) \(unit) in \(time) on \(when) (VDOT \(ev)), moved toward your Garmin VO2max \(vo2): training runs aren't races",
                         "לפי ה-\(km("km")) \(unit) שרצתם ב-\(time) ב-\(when) (VDOT \(ev)), בשקלול ה-VO2max שלכם ב-Garmin (\(vo2)): ריצות אימון הן לא תחרות")
            }
            return L("Set by your \(km("km")) \(unit) in \(time) on \(when) (VDOT \(ev))", "לפי ה-\(km("km")) \(unit) שרצתם ב-\(time) ב-\(when) (VDOT \(ev))")
        case "volume_baseline":
            return L("You ran \(km("longestKm")) \(unit) recently, so running starts from \(km("baselineKm")) \(unit) a week (not the \(km("recentKm")) average), up to \(km("budgetKm")) this week",
                     "רצתם לאחרונה \(km("longestKm")) \(unit), אז הריצה מתחילה מ-\(km("baselineKm")) \(unit) בשבוע (לא מהממוצע של \(km("recentKm"))), ועד \(km("budgetKm")) השבוע")
        case "load_baseline":
            let declared = p["declaredLoad"]?.number?.clean ?? "–", logged = p["loggedLoad"]?.number?.clean ?? "–"
            return L("Load baseline: your declared training week (\(declared)), because your logged history is incomplete (\(logged) a week logged). The week grows from there",
                     "בסיס העומס: שבוע האימונים שהגדרת (\(declared)), כי ההיסטוריה שנרשמה חלקית (נרשמו \(logged) בשבוע). השבוע נבנה משם")
        case "one_leg_session":
            return L("1 leg session this week: your other sports already load your legs", "אימון רגליים אחד השבוע: הרגליים כבר מקבלות עומס מהענפים האחרים")
        case "upper_owner":
            let n = p["count"]?.intValue ?? 0
            guard n > 0 else { return nil }
            return n == 1
                ? L("Upper body is your own routine: the coach only schedules it and suggests loads", "פלג הגוף העליון הוא השגרה שלך: המאמן רק משבץ ומציע משקלים")
                : L("Upper body is \(n) of your own routines: the coach only schedules them and suggests loads", "פלג הגוף העליון הוא \(n) מהשגרות שלך: המאמן רק משבץ ומציע משקלים")
        case "lower_focus":
            guard let f = p["focus"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !f.isEmpty else { return nil }
            return L("Legs this week: \(f)", "רגליים השבוע: \(f)")
        case "ramp_kept_quality":
            let cap = p["cap"]?.intValue ?? 10
            return L("Running grows at most \(cap)% (\(km("recentKm")) → \(km("plannedKm")) \(unit)): the easy volume was trimmed, not the quality",
                     "הריצה עולה עד \(cap)% (\(km("recentKm")) ← \(km("plannedKm")) \(unit)): קיצצנו מהנפח הקל, לא מהאיכות")
        case "game_dates":
            let dates = (p["dates"]?.array ?? []).compactMap(\.string).map(CoachStyle.day).joined(separator: ", ")
            return dates.isEmpty ? nil : L("Planned around your games on \(dates)", "מתוכנן סביב המשחקים שלך ב-\(dates)")
        case "targets": return L("Paces aim at your targets: current and goal paces below", "הקצבים מכוונים ליעדים שלך: קצב נוכחי וקצב יעד למטה")
        default: return nil
        }
    }
}

/// Change training days and overall volume, then re-run the preview. Nothing is saved until "start".
private struct OnboardingTweakSheet: View {
    var model: CoachOnboardingModel
    @Environment(\.dismiss) private var dismiss
    @State private var days: [String: Bool] = [:]
    @State private var volume = 0

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Training days", "ימי אימון")) {
                    OBDays(isOn: { days[$0] ?? false }) { d in days[d] = !(days[d] ?? false) }
                        .listRowBackground(Color.clear)
                }
                Section(L("Volume", "נפח")) {
                    Picker(L("Volume", "נפח"), selection: $volume) {
                        Text(L("Less", "פחות")).tag(-1); Text(L("As is", "כמו שזה")).tag(0); Text(L("More", "יותר")).tag(1)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(L("Tweak your week", "התאמת השבוע"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "ביטול")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Update preview", "עדכון התצוגה")) { apply() }.disabled(!days.values.contains(true))
                }
            }
            .onAppear { for d in OnboardingAnswers.weekdays { days[d] = model.a.dayOn(d) } }
        }
        .presentationDetents([.medium])
    }

    private func apply() {
        for (d, on) in days { model.a.setIn("available_days", [d, "available"], .bool(on)) }
        if volume != 0 {
            // Only the sports already in the plan change (basketball follows the team); "More" stops at the 14-session cap.
            for s in ["run", "strength", "ride", "mobility"] where model.a.sessions(s) > 0 && (volume < 0 || model.a.totalSessions < 14) {
                let n = max(1, min(7, model.a.sessions(s) + volume))
                if s == "strength" { model.a.setStrengthSessions(n) } else { model.a.setIn("sport_mix", [s, "sessions"], .number(Double(n))) }
            }
        }
        let body = model.a.draft(today: model.today)
        let typed = model.games
        Task { try? await CoachAPI.saveOnboardingProgress(step: OnboardingStep.reveal.rawValue, answers: body, games: typed) }
        Task { await model.runPreview() }
        dismiss()
    }
}

