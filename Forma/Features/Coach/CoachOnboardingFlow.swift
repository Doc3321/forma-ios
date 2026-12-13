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
    struct Paces: Decodable, Sendable { var vdot: Double; var source: String; var easy: [Int]; var marathon: [Int]; var threshold: [Int]; var interval: [Int]; var repetition: [Int] }
    struct Zone: Decodable, Sendable, Hashable { var zone: Int; var minBpm: Int; var maxBpm: Int }
    struct Zones: Decodable, Sendable { var maxHeartRate: Int?; var restingHeartRate: Int?; var method: String; var zones: [Zone] }
    struct Load: Decodable, Sendable { var planned: Double; var recent: Double?; var rampPct: Int? }
    struct Volume: Decodable, Sendable { var runKm: Double; var recentRunKm: Double?; var minutes: Int; var sessions: Int }
    struct Why: Decodable, Sendable { var code: String; var params: [String: JSONValue] }
    var week: CoachWeekView
    var phases: [Phase]
    var goal: Goal?
    var paces: Paces?
    var hrZones: Zones?
    var weeklyLoad: Load
    var startingVolume: Volume
    var why: [Why]
}

struct CoachOnboardingCommit: Decodable, Sendable {
    struct Plan: Decodable, Sendable { var proposal: CoachProposalView?; var planError: APIErrorBody? }
    struct APIErrorBody: Decodable, Sendable { var code: String; var message: String }
    var onboarded: Bool
    var plan: Plan?
}

extension CoachAPI {
    struct ProgressBody: Encodable, Sendable { var step: String; var answers: [String: JSONValue] }
    struct PreviewBody: Encodable, Sendable { var values: [String: JSONValue]; var weekStart: String? }
    struct CommitBody: Encodable, Sendable { var values: [String: JSONValue]; var startPlan: Bool; var weekStart: String? }

    static func onboardingState() async throws -> CoachOnboardingState { try await API.shared.get("/api/coach/me/onboarding/state") }
    static func saveOnboardingProgress(step: String, answers: [String: JSONValue]) async throws {
        try await API.shared.put("/api/coach/me/onboarding/progress", ProgressBody(step: step, answers: answers))
    }
    static func onboardingPreview(_ values: [String: JSONValue], weekStart: String? = nil) async throws -> CoachOnboardingPreview {
        try await API.shared.post("/api/coach/me/onboarding/preview", PreviewBody(values: values, weekStart: weekStart), as: CoachOnboardingPreview.self)
    }
    static func commitOnboarding(_ values: [String: JSONValue], weekStart: String?) async throws -> CoachOnboardingCommit {
        try await API.shared.post("/api/coach/me/onboarding", CommitBody(values: values, startPlan: true, weekStart: weekStart), as: CoachOnboardingCommit.self)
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
            "primary_goal": .string("basketball_performance"),
            "goal_stack": .array([]),
            "race_target": .object(["distanceKm": .null, "date": .null, "targetSeconds": .null]),
            "sport_mix": .object(["basketball": mix(3, 1), "strength": mix(2, 2), "run": mix(2, 2), "ride": mix(0, 3), "mobility": mix(2, 3)]),
            "experience": .object(["basketball": .string("intermediate"), "run": .string("intermediate"), "strength": .string("intermediate"), "ride": .string("intermediate")]),
            "current_fitness": .object(["source": .string("garmin"), "raceDistanceKm": .null, "raceSeconds": .null, "weeklyKm": .null, "longestRunKm": .null]),
            "available_days": .object(week),
            "preferred_time": .string("morning"),
            "team_games": .array([]),
            "team_practices": .array([]),
            "long_session_day": .string("sat"),
            "rest_day": .string("auto"),
            "injury_flags": .array([]),
            "training_location": .string("gym"),
            "equipment": .array([.string("full_gym"), .string("hoop")]),
            "strength_focus": .string("athletic_performance"),
            "strength_prefs": .array([.string("free_weights"), .string("plyometrics")]),
            "coach_tone": .string("direct"),
            "intensity_preference": .string("standard"),
            "units": .string("metric"),
            "watch": .string("garmin"),
            "morning_brief": .bool(true),
            "pre_session_reminder": .string("30"),
            "weekly_review_day": .string("sun"),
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
    var fitnessSource: String { v["current_fitness"]?["source"]?.string ?? "garmin" }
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

    /// The body sent on preview/commit: primary_goal follows the first goal; no race unless a race is a goal.
    var settings: [String: JSONValue] {
        var out = v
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
        return out
    }
}

// MARK: - Flow

enum OnboardingStep: String, CaseIterable, Sendable {
    case welcome, found, goals, race, sports, experience, fitness, schedule, hoops, body, gym, style, reveal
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

    var steps: [OnboardingStep] {
        OnboardingStep.allCases.filter { s in
            switch s {
            case .race: a.goalStack.contains("race")
            case .hoops: a.sessions("basketball") > 0 || a.goalStack.contains("basketball_performance")
            case .gym: a.sessions("strength") > 0 || a.goalStack.contains { ["strength", "jump_higher", "body_comp"].contains($0) }
            case .fitness: a.sessions("run") > 0 || a.goalStack.contains("race")
            default: true
            }
        }
    }
    var index: Int { steps.firstIndex(of: step) ?? 0 }

    /// Why Continue is disabled (nil = can continue).
    var blocker: String? {
        switch step {
        case .goals: return a.goalStack.isEmpty ? L("Pick at least one goal", "צריך לבחור לפחות מטרה אחת") : nil
        case .race:
            let r = a.race
            guard let km = r.km else { return L("Pick a distance", "צריך לבחור מרחק") }
            guard let d = r.date, d >= today else { return L("Pick a race date from today on", "צריך לבחור תאריך מהיום והלאה") }
            if let s = r.seconds, !OnboardingAnswers.paceOk(s, km) { return L("That time is off the charts — check it", "הזמן הזה לא הגיוני — כדאי לבדוק") }
            return nil
        case .sports:
            let t = a.totalSessions
            return t == 0 ? L("Add at least one session", "צריך לפחות אימון אחד") : t > 14 ? L("14 sessions a week is the most", "14 אימונים בשבוע זה המקסימום") : nil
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
            a = OnboardingAnswers(layers: [settings.values, draft?.answers])
            prefill(touched: Set((draft?.answers.keys).map(Array.init) ?? []).union(settings.onboarded ? Set(settings.values.keys) : []))
            if let s = draft?.step, let resume = OnboardingStep(rawValue: s), resume != .reveal, steps.contains(resume) {
                step = resume
                resumed = true
            }
        } catch { self.error = error.localizedDescription }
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
        if !touched.contains("sport_mix"), let r = f.runsPerWeek {
            a.setIn("sport_mix", ["run", "sessions"], .number(Double(max(1, min(6, Int((r + 0.4).rounded()))))))
            prefilled.insert("sport_mix")
        }
    }

    func go(_ to: OnboardingStep, forward: Bool) {
        self.forward = forward
        withAnimation(.smooth(duration: 0.35)) { step = to }
        let body = a.draft(today: today)
        Task { try? await CoachAPI.saveOnboardingProgress(step: to.rawValue, answers: body) }
        if to == .reveal { Task { await runPreview() } }
    }
    func next() { if blocker == nil, index + 1 < steps.count { go(steps[index + 1], forward: true) } }
    func back() -> Bool { guard index > 0 else { return false }; go(steps[index - 1], forward: false); return true }

    func runPreview() async {
        previewing = true
        error = nil
        defer { previewing = false }
        do { preview = try await CoachAPI.onboardingPreview(a.settings) }
        catch let e as APIError { error = e.fields.values.first?.first ?? e.message }
        catch { self.error = error.localizedDescription }
    }

    func commit() async -> Bool {
        committing = true
        defer { committing = false }
        do {
            let r = try await CoachAPI.commitOnboarding(a.settings, weekStart: preview?.week.start)
            let applied = r.plan?.proposal?.state == "Accepted"
            Toaster.shared.show(applied || r.plan == nil ? L("Your coach is set up. Week 1 is on your plan.", "המאמן מוגדר. שבוע 1 בתוכנית שלך.")
                                : L("Saved. Week 1 is waiting for your OK.", "נשמר. שבוע 1 מחכה לאישור שלך."))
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
    @AppStorage("coach.onboardingSkipped") private var skipped = false
    @State private var model = CoachOnboardingModel()
    @State private var tweak = false

    var body: some View {
        NavigationStack {
            Group {
                if model.loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.found == nil, let e = model.error {
                    EmptyState(symbol: "exclamationmark.triangle", title: L("Couldn't load your setup", "לא הצלחנו לטעון את ההגדרה"), detail: e)
                } else {
                    ScrollView {
                        screen
                            .id(model.step)
                            .transition(.asymmetric(insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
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
                    ProgressView(value: Double(model.index + 1), total: Double(max(1, model.steps.count)))
                        .tint(CoachStyle.accent)
                        .frame(width: 160)
                        .accessibilityLabel(Text(L("Step \(model.index + 1) of \(model.steps.count)", "שלב \(model.index + 1) מתוך \(model.steps.count)")))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { close() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text(L("Close", "סגירה")))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load(redo: redo) }
            .sheet(isPresented: $tweak) { OnboardingTweakSheet(model: model) }
        }
        .interactiveDismissDisabled(model.committing)
    }

    private func close() {
        if !redo { skipped = true }
        dismiss()
    }

    @ViewBuilder private var screen: some View {
        switch model.step {
        case .welcome: OBWelcome(model: model, redo: redo)
        case .found: OBFound(model: model)
        case .goals: OBGoals(model: model)
        case .race: OBRace(model: model)
        case .sports: OBSports(model: model)
        case .experience: OBExperience(model: model)
        case .fitness: OBFitness(model: model)
        case .schedule: OBSchedule(model: model)
        case .hoops: OBHoops(model: model)
        case .body: OBBody(model: model)
        case .gym: OBGym(model: model)
        case .style: OBStyle(model: model)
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
                                skipped = false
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
                    .disabled(model.preview == nil || model.previewing || model.committing)
                }
            } else {
                if let b = model.blocker { Text(b).font(.footnote).foregroundStyle(.secondary) }
                Button { model.next() } label: {
                    Text(model.step == .welcome ? (model.resumed ? L("Continue setup", "להמשיך בהגדרה") : L("Let's go", "יאללה"))
                         : model.step == .found ? L("Looks right", "נראה נכון") : L("Continue", "המשך"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.large)
                .disabled(model.blocker != nil)
                .sensoryFeedback(.selection, trigger: model.step)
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

private struct OBHeader: View {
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

private struct OBLabel: View {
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
private struct OBCard<Extra: View>: View {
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

private struct OBChip: View {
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
private struct OBDays: View {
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

private func sportColor(_ s: String) -> Color { CoachSport.color(s) }
@MainActor private func sportName(_ s: String) -> String {
    switch s {
    case "basketball": L("Basketball", "כדורסל")
    case "run": L("Running", "ריצה")
    case "strength": L("Strength", "כוח")
    case "ride": L("Cycling", "רכיבה")
    case "mobility": L("Mobility", "מוביליטי")
    default: s
    }
}
private func fmtDuration(_ s: Int) -> String {
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
private func fmtPace(_ secPerKm: Int, imperial: Bool) -> String {
    let s = imperial ? Int((Double(secPerKm) * 1.609344).rounded()) : secPerKm
    return String(format: "%d:%02d", s / 60, s % 60)
}
@MainActor private func distanceName(_ km: Double) -> String {
    switch km {
    case 5: L("5K", "5 ק״מ")
    case 10: L("10K", "10 ק״מ")
    case 21.0975: L("Half", "חצי מרתון")
    case 42.195: L("Marathon", "מרתון")
    default: "\(km.clean) km"
    }
}

/// h:m:s wheels for a race time.
private struct OBTimeWheels: View {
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
            ZStack {
                LinearGradient(colors: [CoachStyle.accent, Color(light: 0x7d5ff0, dark: 0x8e74ff), Theme.hoops], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 28) {
                    Image(systemName: "dumbbell.fill")
                    Image(systemName: "figure.run")
                    Image(systemName: "basketball.fill")
                }
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, options: .nonRepeating)
            }
            .frame(height: 190)
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .shadow(color: CoachStyle.accent.opacity(0.35), radius: 24, y: 14)
            .padding(.bottom, 24)
            .accessibilityHidden(true)

            let name = (Session.shared.me?.displayName ?? "").split(separator: " ").first.map(String.init) ?? ""
            OBHeader(kicker: L("Coach setup · about 4 minutes", "הגדרת מאמן · בערך 4 דקות"),
                     title: redo ? L("Redo your coach setup", "הגדרת המאמן מחדש") : L("Hey \(name), let's build your coach.", "היי \(name), בוא נבנה לך מאמן."),
                     subtitle: redo ? L("Your current answers are filled in. Change what's different and the coach re-plans.", "התשובות הנוכחיות ממולאות. משנים מה שהשתנה, והמאמן מתכנן מחדש.")
                        : L("A few questions, then the coach drafts your first week across basketball, running and strength — around your games.",
                            "כמה שאלות, ואז המאמן משרטט את השבוע הראשון שלך — כדורסל, ריצה וכוח — סביב המשחקים שלך."))
            VStack(spacing: 10) {
                point("sparkles", L("Reads your Garmin so you don't have to type what it already knows", "קורא את ה-Garmin שלך כדי שלא תצטרך להקליד מה שהוא כבר יודע"))
                point("lock.fill", L("Game days are locked — nothing hard the day before", "ימי משחק נעולים — שום דבר קשה יום לפני"))
                point("eye", L("You see the whole plan before anything is saved", "רואים את כל התוכנית לפני שמשהו נשמר"))
            }
            if model.resumed { Text(L("Picked up where you left off", "ממשיכים מאיפה שעצרת")).font(.subheadline.weight(.medium)).foregroundStyle(CoachStyle.accent).padding(.top, 12) }
        }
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
        if let f = model.found, f.garminConnected || f.activities90 > 0 || f.wellnessDays > 0 {
            VStack(alignment: .leading, spacing: 0) {
                OBHeader(kicker: L("\(f.wellnessDays) days of data · \(f.activities90) activities", "\(f.wellnessDays) ימים של נתונים · \(f.activities90) פעילויות"),
                         title: L("Here's what we found", "זה מה שמצאנו"),
                         subtitle: L("From the last 90 days. Confirm it, or fix anything that looks wrong.", "מ-90 הימים האחרונים. אפשר לאשר, או לתקן מה שלא נראה נכון."))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    if let v = f.vo2max { tile("gauge.with.needle", .green, "VO2max", Int(v.value.rounded()).description, nil) }
                    if let r = f.restingHr { tile("heart.fill", CoachStyle.rhr, L("Resting HR", "דופק מנוחה"), "\(r)", L("bpm", "פעימות")) }
                    if let m = f.maxHr { tile("waveform.path.ecg", CoachStyle.load, L("Max HR", "דופק מרבי"), "\(m)", L("bpm", "פעימות")) }
                    if let w = f.weeklyRunKm { tile("figure.run", Theme.run, L("Weekly running", "ריצה בשבוע"), dist(w), unit) }
                    if let h = f.hrvAvg7 { tile("waveform", CoachStyle.hrv, L("HRV (7 nights)", "HRV (7 לילות)"), h.clean, "ms") }
                    if let s = f.sleepAvgHours { tile("bed.double.fill", CoachStyle.sleep, L("Sleep (14 nights)", "שינה (14 לילות)"), s.clean, L("h", "ש׳")) }
                    if let l = f.longestRun30Km { tile("chart.line.uptrend.xyaxis", Theme.run, L("Longest run (30 d)", "ריצה ארוכה (30 יום)"), dist(l), unit) }
                }
                if let v = f.vdot, v.source == "best_run", let km = v.distanceKm, let s = v.seconds {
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
                    OBLabel(text: L("You play basketball on", "אתה משחק כדורסל ב"))
                    FlowRow(f.basketballSlots.map { "\(CoachWeekdays.short($0.weekday)) ~\($0.time) · \($0.count)×" }, symbol: "basketball.fill", tint: Theme.hoops)
                }
                if !f.missing.isEmpty {
                    OBLabel(text: L("Not in your data", "לא נמצא בנתונים"))
                    FlowRow(f.missing.map(missingText), symbol: "exclamationmark.circle", tint: .secondary)
                }
                Text(L("Some of this off? The next screens let you set it yourself.", "משהו לא מדויק? במסכים הבאים אפשר לקבוע בעצמך."))
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 16)
            }
        } else {
            VStack(alignment: .leading) {
                OBHeader(title: L("No Garmin data yet", "עדיין אין נתוני Garmin"),
                         subtitle: L("Connect Garmin and the coach sets your paces, heart-rate zones and starting volume from real data. You can still answer by hand.",
                                     "מחברים Garmin והמאמן קובע קצבים, אזורי דופק ונפח התחלתי מנתונים אמיתיים. אפשר גם לענות ידנית."))
                Image(systemName: "applewatch").font(.system(size: 48)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 30)
            }
        }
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
    private func tile(_ symbol: String, _ tint: Color, _ label: String, _ value: String, _ unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).labelStyle(OBTintedLabel(tint: tint))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title.weight(.bold)).monospacedDigit()
                if let unit { Text(unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct OBTintedLabel: LabelStyle {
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pills }
            VStack(alignment: .leading, spacing: 8) { pills }
        }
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
            OBHeader(title: L("What are you training for?", "לקראת מה אתה מתאמן?"),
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
        case "race": (L("A race", "תחרות ריצה"), L("5K to marathon, with a date and a target time", "מ-5 ק״מ עד מרתון, עם תאריך וזמן יעד"), "medal.fill", Theme.run)
        case "basketball_performance": (L("Basketball season", "עונת כדורסל"), L("Stay sharp and fresh for game days", "חד ורענן לימי המשחק"), "basketball.fill", Theme.hoops)
        case "jump_higher": (L("Jump higher", "לקפוץ גבוה יותר"), L("Power, plyos and strength for your vertical", "כוח מתפרץ, פליומטריקה וכוח לניתור"), "arrow.up.to.line", .purple)
        case "general_fitness": (L("Get fitter", "להיות בכושר"), L("More engine, better recovery", "יותר סיבולת, התאוששות טובה יותר"), "heart.fill", .green)
        case "body_comp": (L("Lose fat", "לרדת בשומן"), L("Steady load with strength to keep muscle", "עומס יציב וכוח כדי לשמור על שריר"), "flame.fill", .pink)
        case "strength": (L("Get stronger", "להתחזק"), L("Progressive lifting, athletic focus", "הרמות בהדרגה, עם דגש אתלטי"), "dumbbell.fill", Theme.strength)
        default: (L("Come back from injury", "לחזור מפציעה"), L("Impact waits until pain allows", "אימפקט מחכה עד שהכאב מאפשר"), "bandage.fill", .teal)
        }
    }
}

private struct OBRace: View {
    @Bindable var model: CoachOnboardingModel
    var body: some View {
        let r = model.a.race
        let imperial = model.a.string("units") == "imperial"
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Tell us about the race", "ספר לנו על התחרות"))
            OBLabel(text: L("Distance", "מרחק"))
            HStack(spacing: 8) {
                ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                    OBChip(title: distanceName(d), selected: r.km == d, tint: Theme.run) { model.a.setIn("race_target", ["distanceKm"], .number(d)) }
                }
            }
            OBLabel(text: L("Race date", "תאריך התחרות"))
            DatePicker(L("Race date", "תאריך התחרות"),
                       selection: Binding(get: { DateOnly.parse(r.date ?? "") ?? Date() }, set: { model.a.setIn("race_target", ["date"], .string(DateOnly.string($0))) }),
                       in: (DateOnly.parse(model.today) ?? Date())..., displayedComponents: .date)
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            if let d = r.date, let from = DateOnly.parse(model.today), let to = DateOnly.parse(d) {
                let weeks = max(0, Int((to.timeIntervalSince(from) / 604_800).rounded(.up)))
                Text(L("\(weeks) weeks away", "בעוד \(weeks) שבועות")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.run).padding(.top, 6)
            }
            OBLabel(text: L("Target time (optional)", "זמן יעד (לא חובה)"))
            VStack(spacing: 6) {
                OBTimeWheels(seconds: Binding(get: { r.seconds }, set: { model.a.setIn("race_target", ["targetSeconds"], $0.map { .number(Double($0)) } ?? .null) }))
                if let s = r.seconds, let km = r.km {
                    let pace = Int((Double(s) / km).rounded())
                    Text(L("That's \(fmtPace(pace, imperial: imperial)) per \(imperial ? "mi" : "km")", "זה \(fmtPace(pace, imperial: imperial)) ל\(imperial ? "מייל" : "ק״מ")"))
                        .font(.headline).foregroundStyle(Theme.run).monospacedDigit()
                } else {
                    Text(L("Just finish strong", "רק לסיים חזק")).font(.headline).foregroundStyle(.secondary)
                }
            }
            .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct OBSports: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How many sessions a week?", "כמה אימונים בשבוע?"), subtitle: L("Per sport. Games and team practice count as basketball.", "לכל ענף. משחקים ואימוני קבוצה נספרים ככדורסל."))
            ForEach(OnboardingAnswers.sports, id: \.self) { s in
                let n = model.a.sessions(s)
                HStack(spacing: 14) {
                    Image(systemName: CoachSport.symbol(s)).font(.title3).foregroundStyle(n > 0 ? .white : .secondary)
                        .frame(width: 46, height: 46).background(n > 0 ? sportColor(s) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
                    Text(sportName(s)).font(.headline)
                    Spacer()
                    Stepper(value: Binding(get: { n }, set: { model.a.setIn("sport_mix", [s, "sessions"], .number(Double($0))) }), in: 0...7) {
                        Text("\(n)").font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(n > 0 ? sportColor(s) : .secondary)
                    }
                    .fixedSize()
                    .accessibilityLabel(Text(sportName(s)))
                }
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            }
            Text(L("\(model.a.totalSessions) sessions a week", "\(model.a.totalSessions) אימונים בשבוע")).font(.headline).padding(.top, 6)
        }
    }
}

private struct OBExperience: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OBHeader(title: L("Where are you at?", "איפה אתה עומד?"), subtitle: L("What's true today, not your best year.", "מה שנכון היום, לא השנה הכי טובה שלך."))
            ForEach(["basketball", "run", "strength"], id: \.self) { s in
                OBLabel(text: sportName(s))
                ForEach(["beginner", "intermediate", "advanced"], id: \.self) { l in
                    OBCard(selected: model.a.v["experience"]?[s]?.string == l, title: levelTitle(s, l).0, detail: levelTitle(s, l).1, tint: sportColor(s)) {
                        model.a.setIn("experience", [s], .string(l))
                    }
                }
            }
        }
    }
    private func levelTitle(_ s: String, _ l: String) -> (String, String) {
        switch (s, l) {
        case ("basketball", "beginner"): (L("Getting into it", "בהתחלה"), L("Pickup games, still learning the moves", "משחקים שכונתיים, עדיין לומד"))
        case ("basketball", "intermediate"): (L("Regular player", "משחק באופן קבוע"), L("League or team games most weeks", "משחקי ליגה או קבוצה רוב השבועות"))
        case ("basketball", _): (L("Competitive", "תחרותי"), L("Organised team, 2+ games a week", "קבוצה מאורגנת, 2+ משחקים בשבוע"))
        case ("run", "beginner"): (L("New to running", "חדש בריצה"), L("Can run 5 km without stopping", "רץ 5 ק״מ בלי לעצור"))
        case ("run", "intermediate"): (L("Runs regularly", "רץ באופן קבוע"), L("5 km+ most weeks, no structured plan", "5 ק״מ ומעלה רוב השבועות"))
        case ("run", _): (L("Trains with structure", "מתאמן עם מבנה"), L("10 km+ comfortably, intervals and tempo", "10 ק״מ בנוחות, אינטרוולים וטמפו"))
        case (_, "beginner"): (L("New to lifting", "חדש בהרמות"), L("Less than 6 months", "פחות מחצי שנה"))
        case (_, "intermediate"): (L("Lifts consistently", "מרים בעקביות"), L("1–3 years, comfortable squatting and hinging", "1–3 שנים, סקוואט ודדליפט בנוחות"))
        default: (L("Experienced lifter", "מרים מנוסה"), L("3+ years, follows programs, knows RIR", "3+ שנים, עובד לפי תוכניות, מכיר RIR"))
        }
    }
}

private struct OBFitness: View {
    var model: CoachOnboardingModel
    var body: some View {
        let f = model.a.v["current_fitness"]
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How fit are you right now?", "כמה אתה בכושר עכשיו?"), subtitle: L("This sets your paces and where running volume starts.", "זה קובע את הקצבים ומאיפה נפח הריצה מתחיל."))
            card("garmin", "applewatch", L("Estimate from my Garmin", "הערכה מה-Garmin שלי"), L("Uses your recent runs and VO2max", "לפי הריצות האחרונות וה-VO2max"))
            card("race", "stopwatch", L("A recent race or time trial", "תחרות או מבחן זמן אחרון"), L("The most accurate way to set paces", "הדרך הכי מדויקת לקבוע קצבים"))
            card("weekly", "point.topleft.down.to.point.bottomright.curvepath", L("Tell you my weekly distance", "להגיד את הנפח השבועי"), L("Sets the starting volume", "קובע את הנפח ההתחלתי"))
            card("none", "figure.walk", L("I'm starting from zero", "מתחיל מאפס"), L("Easy, time-based start", "התחלה קלה לפי זמן"))
            if model.a.fitnessSource == "garmin" {
                if let v = model.found?.vdot {
                    Label("VDOT \(v.value.clean)", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(CoachStyle.accent)
                } else {
                    Text(L("No runs or VO2max in your Garmin data yet, so this can't set paces.", "עדיין אין ריצות או VO2max בנתוני ה-Garmin, אז זה לא יכול לקבוע קצבים."))
                        .font(.footnote).foregroundStyle(.orange)
                }
            }
            if model.a.fitnessSource == "race" {
                HStack(spacing: 8) {
                    ForEach(OnboardingAnswers.raceDistances, id: \.self) { d in
                        OBChip(title: distanceName(d), selected: f?["raceDistanceKm"]?.number == d, tint: Theme.run) { model.a.setIn("current_fitness", ["raceDistanceKm"], .number(d)) }
                    }
                }
                OBTimeWheels(seconds: Binding(get: { f?["raceSeconds"]?.intValue }, set: { model.a.setIn("current_fitness", ["raceSeconds"], $0.map { .number(Double($0)) } ?? .null) }))
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
            }
            if model.a.fitnessSource == "weekly" || model.a.fitnessSource == "garmin" {
                slider(L("Weekly distance", "נפח שבועי"), "weeklyKm", 0...100)
                slider(L("Longest run lately", "הריצה הארוכה לאחרונה"), "longestRunKm", 0...42)
            }
        }
    }
    private func card(_ key: String, _ symbol: String, _ title: String, _ detail: String) -> some View {
        OBCard(selected: model.a.fitnessSource == key, title: title, detail: detail, symbol: symbol) {
            model.a.setIn("current_fitness", ["source"], .string(key))
            if key == "race", model.a.v["current_fitness"]?["raceDistanceKm"]?.number == nil {
                model.a.setIn("current_fitness", ["raceDistanceKm"], .number(5))
                model.a.setIn("current_fitness", ["raceSeconds"], .number(1500))
            }
        }
    }
    private func slider(_ label: String, _ key: String, _ range: ClosedRange<Double>) -> some View {
        let value = model.a.v["current_fitness"]?[key]?.number ?? 0
        return VStack(alignment: .leading) {
            HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text("\(Int(value.rounded())) km").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(.green) }
            Slider(value: Binding(get: { value }, set: { model.a.setIn("current_fitness", [key], .number($0.rounded())) }), in: range, step: 1).tint(.green)
                .accessibilityValue(Text("\(Int(value)) km"))
        }
        .padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }
}

private struct OBSchedule: View {
    var model: CoachOnboardingModel
    var body: some View {
        let games = Set((model.a.v["team_games"]?.array ?? []).compactMap { $0["weekday"]?.string })
        let minutes = OnboardingAnswers.weekdays.compactMap { model.a.v["available_days"]?[$0]?["maxMinutes"]?.number }.max() ?? 60
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("When can you train?", "מתי אפשר להתאמן?"), subtitle: L("Tap the days you're free. The coach only plans on these.", "מסמנים את הימים הפנויים. המאמן מתכנן רק בהם."))
            OBDays(isOn: model.a.dayOn, marks: { games.contains($0) ? [Theme.hoops] : [] }) { d in
                model.a.setIn("available_days", [d, "available"], .bool(!model.a.dayOn(d)))
            }
            OBLabel(text: L("Time per session", "זמן לאימון"))
            VStack(alignment: .leading) {
                Text(L("Up to \(Int(minutes)) min", "עד \(Int(minutes)) דק׳")).font(.title3.weight(.bold)).foregroundStyle(CoachStyle.accent)
                Slider(value: Binding(get: { minutes }, set: { v in for d in OnboardingAnswers.weekdays { model.a.setIn("available_days", [d, "maxMinutes"], .number(v.rounded())) } }), in: 20...150, step: 5)
                    .tint(CoachStyle.accent)
            }
            .padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
            OBLabel(text: L("Best time of day", "השעה הכי טובה"))
            HStack(spacing: 8) {
                ForEach([("morning", "sunrise.fill", L("Morning", "בוקר")), ("midday", "sun.max.fill", L("Midday", "צהריים")), ("evening", "sunset.fill", L("Evening", "ערב"))], id: \.0) { k, symbol, title in
                    let on = model.a.string("preferred_time") == k
                    Button { model.a.set("preferred_time", .string(k)) } label: {
                        VStack(spacing: 6) { Image(systemName: symbol).font(.title2); Text(title).font(.subheadline.weight(.semibold)) }
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .foregroundStyle(on ? CoachStyle.accent : .secondary)
                            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? CoachStyle.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            OBLabel(text: L("Long session day", "יום האימון הארוך"))
            OBDays(tint: Theme.run, isOn: { model.a.string("long_session_day") == $0 }, disabled: { games.contains($0) }) { model.a.set("long_session_day", .string($0)) }
        }
    }
}

private struct OBHoops: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Your basketball week", "שבוע הכדורסל שלך"), subtitle: L("Fixed days stay fixed. The coach plans around them.", "ימים קבועים נשארים קבועים. המאמן מתכנן סביבם."))
            block("team_games", L("Games", "משחקים"), L("Nothing hard in the 24 h before; the day after is recovery.", "שום דבר קשה ב-24 השעות שלפני; היום שאחרי — התאוששות."), Theme.hoops)
            block("team_practices", L("Team practice", "אימוני קבוצה"), L("Counted as basketball sessions; not moved.", "נספרים כאימוני כדורסל; לא זזים."), .orange)
        }
    }
    @ViewBuilder private func block(_ key: String, _ title: String, _ hint: String, _ tint: Color) -> some View {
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
                        Button(role: .destructive) { model.a.set(key, .array(list.enumerated().filter { $0.offset != i }.map(\.element))) } label: { Image(systemName: "trash") }
                            .accessibilityLabel(Text(L("Remove", "הסרה")))
                    }
                    if key == "team_games", model.prefilled.contains("team_games") {
                        Label(L("From your Garmin", "מה-Garmin שלך"), systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(CoachStyle.accent)
                    }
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
    }
}

private struct OBBody: View {
    var model: CoachOnboardingModel
    static let areas = ["shoulder", "lower_back", "hip", "hamstring_l", "hamstring_r", "knee_l", "knee_r", "calf_l", "calf_r", "achilles_l", "achilles_r", "ankle_l", "ankle_r", "foot"]
    var body: some View {
        let flags = (model.a.v["injury_flags"]?.array ?? []).compactMap { j -> (String, String)? in
            guard let a = j["area"]?.string, let s = j["status"]?.string else { return nil }
            return (a, s)
        }
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("Anything hurting, or that used to?", "משהו כואב, או כאב בעבר?"),
                     subtitle: L("Tap an area. Tap again to change: hurts now → getting better → old injury → clear.", "לוחצים על אזור. לחיצה נוספת: כואב ← משתפר ← ישן ← נקי."))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(Self.areas, id: \.self) { area in
                    let status = flags.first { $0.0 == area }?.1
                    Button { cycle(area, status) } label: {
                        HStack {
                            Circle().fill(color(status)).frame(width: 12, height: 12)
                            Text(CoachPainAreas.title(area)).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(status == nil ? .clear : color(status), lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(Text(status.map(statusName) ?? L("Not marked", "לא מסומן")))
                    .sensoryFeedback(.selection, trigger: status)
                }
            }
            ForEach(flags, id: \.0) { area, status in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(CoachPainAreas.title(area)) · \(statusName(status))").font(.headline).foregroundStyle(color(status))
                    Text(effect(status)).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            }
            if flags.contains(where: { $0.1 == "active" }) {
                Label(L("Sharp pain, swelling or numbness? See a physio before training on it.", "כאב חד, נפיחות או נימול? כדאי פיזיותרפיסט לפני שמתאמנים על זה."), systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
    }
    private func cycle(_ area: String, _ status: String?) {
        var list = (model.a.v["injury_flags"]?.array ?? []).filter { $0["area"]?.string != area }
        let next: String? = switch status { case nil: "active"
            case "active": "recovering"
            case "recovering": "history"
            default: nil }
        if let next { list.append(.object(["area": .string(area), "status": .string(next)])) }
        model.a.set("injury_flags", .array(list))
    }
    private func color(_ s: String?) -> Color { switch s { case "active": .red
            case "recovering": .orange
            case "history": .gray
            default: Color(.tertiarySystemFill) } }
    private func statusName(_ s: String) -> String { switch s { case "active": L("Hurts now", "כואב עכשיו")
            case "recovering": L("Getting better", "משתפר")
            default: L("Old injury", "פציעה ישנה") } }
    private func effect(_ s: String) -> String {
        switch s {
        case "active": L("High-impact work (plyos, sprints, long runs) waits until it settles.", "עבודה עם אימפקט מחכה עד שזה נרגע.")
        case "recovering": L("The coach keeps an eye on load for this area.", "המאמן שם עין על העומס באזור הזה.")
        default: L("Noted. Prehab stays in your warm-ups.", "נרשם. תרגילי מניעה נשארים בחימום.")
        }
    }
}

private struct OBGym: View {
    var model: CoachOnboardingModel
    static let equipment = ["full_gym", "barbell", "dumbbells", "kettlebell", "bands", "pullup_bar", "bench", "box", "bike_trainer", "treadmill", "hoop", "track"]
    static let prefs = ["free_weights", "machines", "bodyweight", "unilateral", "plyometrics", "no_barbell_back"]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("Your strength setup", "הסטאפ שלך לכוח"))
            OBLabel(text: L("Where do you lift?", "איפה אתה מרים?"))
            Picker(L("Where do you lift?", "איפה אתה מרים?"), selection: Binding(get: { model.a.string("training_location") }, set: { model.a.set("training_location", .string($0)) })) {
                Text(L("Gym", "חדר כושר")).tag("gym"); Text(L("Home", "בית")).tag("home"); Text(L("Both", "גם וגם")).tag("both"); Text(L("Bodyweight", "משקל גוף")).tag("none")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("What do you have?", "מה יש לך?"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(Self.equipment, id: \.self) { e in
                    OBChip(title: equipmentName(e), selected: model.a.list("equipment").contains(e), tint: Theme.strength) { model.a.toggle("equipment", e) }
                }
            }
            OBLabel(text: L("Preferences", "העדפות"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(Self.prefs, id: \.self) { p in
                    OBChip(title: prefName(p), selected: model.a.list("strength_prefs").contains(p), tint: Theme.strength) { model.a.toggle("strength_prefs", p) }
                }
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
            case "plyometrics": L("Jumps / plyos", "קפיצות")
            default: L("No heavy back loading", "בלי עומס כבד על הגב")
        }
    }
}

private struct OBStyle: View {
    var model: CoachOnboardingModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("How should your coach talk to you?", "איך המאמן ידבר איתך?"))
            ForEach([("supportive", L("Supportive", "תומך"), L("Solid week. Sleep was short Tuesday, so today's lift is a touch lighter.", "שבוע טוב. ישנת מעט בשלישי, אז האימון היום קצת יותר קל.")),
                     ("direct", L("Direct", "ישיר"), L("Lift moved to Thursday: Wednesday's game. 45 min, RIR 2. Go.", "הכוח זז לחמישי: משחק ברביעי. 45 דק׳, RIR 2. קדימה.")),
                     ("data_nerd", L("Data nerd", "חובב נתונים"), L("ACWR 1.18, HRV 6% under baseline. Holding intensity, trimming volume 10%.", "ACWR 1.18, HRV 6% מתחת לבסיס. מורידים נפח ב-10%.")),
                     ("drill_sergeant", L("Drill sergeant (light)", "סמל (קליל)"), L("No excuses today. Shoes on, 35 easy, and I mean easy.", "בלי תירוצים היום. נעליים, 35 קל, ואני מתכוון קל."))], id: \.0) { key, title, sample in
                OBCard(selected: model.a.string("coach_tone") == key, title: title, symbol: "bubble.left.fill", action: { model.a.set("coach_tone", .string(key)) }) {
                    Text(sample).font(.subheadline).foregroundStyle(.secondary).padding(10)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous)).padding(.top, 4)
                }
            }
            OBLabel(text: L("How hard to push", "כמה לדחוף"))
            Picker(L("How hard to push", "כמה לדחוף"), selection: Binding(get: { model.a.string("intensity_preference") }, set: { model.a.set("intensity_preference", .string($0)) })) {
                Text(L("Conservative", "זהיר")).tag("conservative"); Text(L("Standard", "רגיל")).tag("standard"); Text(L("Aggressive", "אגרסיבי")).tag("aggressive")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("Units", "יחידות"))
            Picker(L("Units", "יחידות"), selection: Binding(get: { model.a.string("units") }, set: { model.a.set("units", .string($0)) })) {
                Text(L("km · kg", "ק״מ · ק״ג")).tag("metric"); Text(L("mi · lb", "מייל · ליברה")).tag("imperial")
            }
            .pickerStyle(.segmented)
            OBLabel(text: L("Notifications", "התראות"))
            Toggle(L("Morning brief", "תדריך בוקר"), isOn: Binding(get: { model.a.v["morning_brief"]?.boolValue ?? true }, set: { model.a.set("morning_brief", .bool($0)) }))
                .padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
            Picker(L("Before a session", "לפני אימון"), selection: Binding(get: { model.a.string("pre_session_reminder") }, set: { model.a.set("pre_session_reminder", .string($0)) })) {
                Text(L("Off", "כבוי")).tag("off"); Text("15′").tag("15"); Text("30′").tag("30"); Text("60′").tag("60")
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - Reveal

private struct OBReveal: View {
    var model: CoachOnboardingModel
    private static let phaseColors: [String: Color] = ["base": .green, "build": .orange, "peak": .red, "taper": CoachStyle.accent, "deload": .gray, "in_season": Theme.hoops]
    var body: some View {
        if let p = model.preview {
            content(p).opacity(model.previewing ? 0.6 : 1)
        } else if let e = model.error, !model.previewing {
            VStack(spacing: 12) {
                Text(L("Couldn't build the preview.", "לא הצלחנו לבנות את התצוגה.")).font(.title3.weight(.bold))
                Text(e).font(.footnote).foregroundStyle(.secondary)
                Button(L("Try again", "לנסות שוב")) { Task { await model.runPreview() } }.buttonStyle(.glassProminent).tint(CoachStyle.accent)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 60)
        } else {
            VStack(spacing: 18) {
                ProgressView().controlSize(.large)
                Text(L("Building your plan…", "בונים את התוכנית…")).font(.title2.weight(.bold))
                Text(L("Locking game days · placing recovery · fitting your days · setting paces", "נועלים ימי משחק · מציבים התאוששות · מתאימים לימים · קובעים קצבים"))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 80)
        }
    }

    @ViewBuilder private func content(_ p: CoachOnboardingPreview) -> some View {
        let imperial = model.a.string("units") == "imperial"
        let unit = imperial ? L("mi", "מייל") : L("km", "ק״מ")
        let name = (Session.shared.me?.displayName ?? "").split(separator: " ").first.map(String.init) ?? ""
        VStack(alignment: .leading, spacing: 12) {
            OBHeader(kicker: L("Your plan", "התוכנית שלך"), title: L("Here's your first week, \(name)", "זה השבוע הראשון שלך, \(name)"),
                     subtitle: p.goal.flatMap { g in g.kind == "race" ? g.distanceKm.map { "\(distanceName($0)) · \(CoachStyle.day(g.date ?? ""))" } : nil })
            if let g = p.goal, g.kind == "race" {
                HStack(spacing: 10) {
                    stat(L("Predicted now", "תחזית עכשיו"), g.predictedSeconds.map(fmtDuration) ?? "–", .primary)
                    stat(L("Target", "יעד"), g.targetSeconds.map(fmtDuration) ?? "–", Theme.run)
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
            }
            section(L("Week 1", "שבוע 1"), "calendar", CoachStyle.accent) {
                VStack(spacing: 8) {
                    ForEach(p.week.days) { day in
                        HStack(alignment: .top, spacing: 10) {
                            Text(CoachStyle.day(day.date)).font(.caption.weight(.bold)).frame(width: 62, alignment: .leading).padding(.top, 8)
                            VStack(spacing: 6) {
                                if day.sessions.isEmpty {
                                    Text(L("Rest", "מנוחה")).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                        .padding(.horizontal, 10).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(.secondary.opacity(0.5)))
                                }
                                ForEach(day.sessions) { s in
                                    HStack(spacing: 8) {
                                        Image(systemName: CoachSport.symbol(s.sport)).foregroundStyle(.white).frame(width: 28, height: 28).background(CoachSport.color(s.sport), in: .circle)
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack(spacing: 4) {
                                                Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                                if s.locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                                                if s.hard { Circle().fill(.red).frame(width: 6, height: 6) }
                                            }
                                            Text([s.startTime, s.minutes.map { "\(Int($0))′" }, s.km.map { "\($0.clean) km" }].compactMap { $0 }.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8).background(CoachSport.color(s.sport).opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }
                    if !p.week.dropped.isEmpty {
                        ForEach(p.week.dropped, id: \.self) { d in
                            Text("\(d.title) — \(d.reason)").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            section(L("Weekly load", "עומס שבועי"), "gauge.with.needle", CoachStyle.load) {
                HStack {
                    stat(L("Load", "עומס"), "\(Int(p.weeklyLoad.planned))", .primary)
                    stat(L("Running", "ריצה"), "\((imperial ? p.startingVolume.runKm / 1.609344 : p.startingVolume.runKm).clean) \(unit)", Theme.run)
                    stat(L("Total time", "זמן כולל"), "\(p.startingVolume.minutes)′", .primary)
                }
                if let r = p.weeklyLoad.rampPct { Text(L("\(r > 0 ? "+" : "")\(r)% vs lately", "\(r > 0 ? "+" : "")\(r)% לעומת לאחרונה")).font(.footnote.weight(.semibold)).foregroundStyle(abs(r) > 15 ? .orange : .green) }
            }
            section(L("Your paces", "הקצבים שלך"), "stopwatch", Theme.run) {
                if let pc = p.paces {
                    ForEach([(L("Easy", "קל"), pc.easy), (L("Marathon", "מרתון"), pc.marathon), (L("Threshold", "סף"), pc.threshold), (L("Interval", "אינטרוול"), pc.interval), (L("Repetition", "חזרות"), pc.repetition)], id: \.0) { n, r in
                        HStack { Text(n); Spacer(); Text(r.map { fmtPace($0, imperial: imperial) }.joined(separator: "–") + " /\(unit)").monospacedDigit().fontWeight(.semibold) }.font(.subheadline)
                    }
                    Text("VDOT \(pc.vdot.clean)").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(L("No paces yet — log a run or add a race time and the coach sets them.", "עדיין אין קצבים — מתעדים ריצה או מוסיפים זמן תחרות.")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            section(L("Heart-rate zones", "אזורי דופק"), "heart.fill", CoachStyle.rhr) {
                if let z = p.hrZones, !z.zones.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(z.zones, id: \.self) { zone in
                            VStack(spacing: 0) { Text("Z\(zone.zone)").font(.caption2.weight(.bold)); Text("\(zone.minBpm)–\(zone.maxBpm)").font(.caption2).monospacedDigit() }
                                .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 36)
                                .background([Color.gray, .cyan, .green, .orange, .red][min(4, max(0, zone.zone - 1))], in: .rect(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                } else {
                    Text(L("No max heart rate in your data yet, so no zones.", "עדיין אין דופק מרבי בנתונים, אז אין אזורים.")).font(.subheadline).foregroundStyle(.secondary)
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
        case "recovery_after_game": return L("The day after a game is an easy spin or light shooting.", "היום שאחרי משחק — רכיבה קלה או קליעה קלה.")
        case "long_day": return L("Long run on \(CoachWeekdays.short(p["day"]?.string ?? "")), as you chose (\(km("km")) \(unit)).", "ריצה ארוכה ב\(CoachWeekdays.short(p["day"]?.string ?? "")), כמו שבחרת (\(km("km")) \(unit)).")
        case "ramp": return L("Running starts near what you've been doing (\(km("recentKm")) \(unit)/week) and grows at most \(p["cap"]?.intValue ?? 10)% a week.",
                               "הריצה מתחילה קרוב למה שעשית (\(km("recentKm")) \(unit) בשבוע) ועולה עד \(p["cap"]?.intValue ?? 10)% בשבוע.")
        case "hard_cap": return L("\(p["hardDays"]?.intValue ?? 0) hard days this week; your limit is \(p["max"]?.intValue ?? 0).", "\(p["hardDays"]?.intValue ?? 0) ימים קשים השבוע; המגבלה שלך \(p["max"]?.intValue ?? 0).")
        case "injury": return L("Your \(CoachPainAreas.title(p["area"]?.string ?? "")) is marked as hurting: no plyos or sprints until it settles.", "ה\(CoachPainAreas.title(p["area"]?.string ?? "")) מסומן ככואב: בלי קפיצות וספרינטים עד שזה נרגע.")
        case "deload": return L("Your data shows carried fatigue, so week 1 is a lighter deload week.", "הנתונים מראים עייפות מצטברת, אז שבוע 1 קל.")
        case "paces_from": return L("Paces come from VDOT \(p["vdot"]?.number?.clean ?? "–").", "הקצבים לפי VDOT \(p["vdot"]?.number?.clean ?? "–").")
        case "paces_missing": return L("No pace data yet: runs are by effort and heart rate for now.", "עדיין אין נתוני קצב: בינתיים לפי תחושה ודופק.")
        case "dropped": return L("\(p["count"]?.intValue ?? 0) session(s) didn't fit your days without breaking a rule.", "\(p["count"]?.intValue ?? 0) אימונים לא נכנסו בלי לשבור כלל.")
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
                    Button(L("Update", "עדכון")) { apply() }.disabled(!days.values.contains(true))
                }
            }
            .onAppear { for d in OnboardingAnswers.weekdays { days[d] = model.a.dayOn(d) } }
        }
        .presentationDetents([.medium])
    }

    private func apply() {
        for (d, on) in days { model.a.setIn("available_days", [d, "available"], .bool(on)) }
        if volume != 0 {
            for s in ["run", "strength"] where model.a.sessions(s) > 0 || volume > 0 {
                model.a.setIn("sport_mix", [s, "sessions"], .number(Double(max(0, min(7, model.a.sessions(s) + volume)))))
            }
        }
        let body = model.a.draft(today: model.today)
        Task { try? await CoachAPI.saveOnboardingProgress(step: OnboardingStep.reveal.rawValue, answers: body) }
        Task { await model.runPreview() }
        dismiss()
    }
}
