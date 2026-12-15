import Foundation

// MARK: - Top-level coach: chat, proposals, plan, memory, settings (docs/coach-api.md §1–5, §7)
//
// Decoders are lenient on purpose: optional fields default, and a block whose payload doesn't parse becomes
// `.unknown` instead of failing the whole message.

// MARK: Chat

struct CoachChatModels: Decodable, Sendable, Hashable {
    var chat: String?
    var planner: String?
    var summary: String?
}

/// GET /api/coach/chat/status.
struct CoachChatStatus: Decodable, Sendable, Hashable {
    var enabled: Bool
    var reason: String              // ok | no_key | disabled | hard_cap
    var message: String?
    var spendMonthUsd: Double?
    var softCapUsd: Double?
    var hardCapUsd: Double?
    var budget: String?             // normal | soft | hard
    var models: CoachChatModels?
    /// False for everyone but the server's owner: their AI runs only on their own Anthropic key.
    var isOwner: Bool?
    /// The owner's display name, sent to everyone else ("don't know what a key is? Message …").
    var ownerName: String?

    /// The banner copy from the contract (nil when the AI is on).
    @MainActor var bannerText: String? {
        guard !enabled else { return nil }
        switch reason {
        case "no_key":
            if isOwner == false {
                let who = ownerName?.trimmingCharacters(in: .whitespaces).isEmpty == false ? ownerName! : nil
                return CoachL10n.pick(
                    "The AI coach chat runs on your own Anthropic API key. Add it to turn the chat on. " + (who.map { "Don't know what that is? Message \($0)." } ?? "Don't know what that is? Message me."),
                    "הצ'אט עם המאמן החכם עובד עם מפתח API אישי של Anthropic. הוסיפו אותו כדי להפעיל את הצ'אט. " + (who.map { "לא יודעים מה זה? שלחו הודעה ל\($0)." } ?? "לא יודעים מה זה? שלחו לי הודעה."))
            }
            return CoachL10n.pick("AI coach off: add your Anthropic key in Coach settings", "המאמן החכם כבוי: הוסיפו מפתח Anthropic בהגדרות המאמן")
        case "disabled": return CoachL10n.pick("AI coach is turned off", "המאמן החכם כבוי")
        case "hard_cap": return CoachL10n.pick("Monthly AI budget reached. The coach's cards keep working.", "תקציב ה-AI החודשי נוצל. הכרטיסים של המאמן ממשיכים לעבוד.")
        default: return message ?? CoachL10n.pick("AI coach is turned off", "המאמן החכם כבוי")
        }
    }

    /// "AI budget nearly used: $24 of $40 this month" while the AI is on but past the soft cap (nil otherwise).
    @MainActor var softCapText: String? {
        guard enabled, budget == "soft", let spend = spendMonthUsd, let cap = hardCapUsd else { return nil }
        let f: (Double) -> String = { $0.formatted(.currency(code: "USD").precision(.fractionLength(2))) }
        return CoachL10n.pick("AI budget nearly used: \(f(spend)) of \(f(cap)) this month", "תקציב ה-AI כמעט נוצל: \(f(spend)) מתוך \(f(cap)) החודש")
    }

}

struct CoachThread: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var title: String?
    var createdAt: Date?
    var updatedAt: Date?
    var lastMessagePreview: String?
}

struct CoachThreadList: Decodable, Sendable { var threads: [CoachThread] }

struct CoachThreadDetail: Decodable, Sendable {
    var thread: CoachThread
    var messages: [CoachMessage]
}

struct CoachMessage: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var role: String                // user | assistant
    var state: String               // streaming | complete | interrupted | failed
    var createdAt: Date?
    var blocks: [CoachBlock]
    var quickReplies: [String]
    var costUsd: Double?

    var isUser: Bool { role == "user" }

    init(id: String, role: String, state: String, createdAt: Date? = Date(), blocks: [CoachBlock], quickReplies: [String] = [], costUsd: Double? = nil) {
        self.id = id; self.role = role; self.state = state; self.createdAt = createdAt
        self.blocks = blocks; self.quickReplies = quickReplies; self.costUsd = costUsd
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? "assistant"
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "complete"
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        blocks = try c.decodeIfPresent([CoachBlock].self, forKey: .blocks) ?? []
        quickReplies = try c.decodeIfPresent([String].self, forKey: .quickReplies) ?? []
        costUsd = try c.decodeIfPresent(Double.self, forKey: .costUsd)
    }
    enum CodingKeys: String, CodingKey { case id, role, state, createdAt, blocks, quickReplies, costUsd }

    /// All text blocks joined (for the plain-text fallback and VoiceOver).
    var plainText: String {
        blocks.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined(separator: "\n\n")
    }
}

/// Context passed with a message when chat opens from a screen ("Ask about this session").
struct CoachChatContext: Codable, Sendable, Hashable {
    var sessionId: String?
    var coachSessionId: String?
    var activityId: String?
    var label: String?
}

struct CoachSendBody: Encodable, Sendable {
    var text: String
    var clientMessageId: String
    var context: CoachChatContext?
    var locale: String
}

struct CoachNewThreadBody: Encodable, Sendable { var title: String? }

// MARK: Blocks

enum CoachBlock: Decodable, Sendable, Hashable {
    case text(String)
    case session(CoachSessionView)
    case proposal(CoachProposalView)
    case week(proposal: CoachProposalView?, week: CoachWeekView)
    case workout(CoachWorkoutCard)
    case metric(CoachMetricCard)
    case readiness(CoachReadinessCard)
    case safety(CoachSafetyCard)
    case memory(CoachMemory)
    case checkin(date: String)
    case rpe(CoachRpeActivity)
    case unknown(type: String)

    private enum Keys: String, CodingKey { case type, text, session, proposal, week, memory, date, activity }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let type = (try? c.decode(String.self, forKey: .type)) ?? ""
        self = Self.decode(type: type, c, decoder) ?? .unknown(type: type)
    }

    private static func decode(type: String, _ c: KeyedDecodingContainer<Keys>, _ decoder: Decoder) -> CoachBlock? {
        switch type {
        case "text": return (try? c.decode(String.self, forKey: .text)).map { .text($0) }
        case "card.session": return (try? c.decode(CoachSessionView.self, forKey: .session)).map { .session($0) }
        case "card.proposal": return (try? c.decode(CoachProposalView.self, forKey: .proposal)).map { .proposal($0) }
        case "card.week":
            guard let w = try? c.decode(CoachWeekView.self, forKey: .week) else { return nil }
            return .week(proposal: try? c.decodeIfPresent(CoachProposalView.self, forKey: .proposal), week: w)
        case "card.workout": return (try? CoachWorkoutCard(from: decoder)).map { .workout($0) }
        case "card.metric": return (try? CoachMetricCard(from: decoder)).map { .metric($0) }
        case "card.readiness": return (try? CoachReadinessCard(from: decoder)).map { .readiness($0) }
        case "card.safety": return (try? CoachSafetyCard(from: decoder)).map { .safety($0) }
        case "chip.memory": return (try? c.decode(CoachMemory.self, forKey: .memory)).map { .memory($0) }
        case "checkin": return .checkin(date: (try? c.decode(String.self, forKey: .date)) ?? DateOnly.today)
        case "rpe_prompt": return (try? c.decode(CoachRpeActivity.self, forKey: .activity)).map { .rpe($0) }
        default: return nil
        }
    }
}

struct CoachCheck: Codable, Sendable, Hashable {
    var ruleId: String?
    var ok: Bool
    var severity: String            // block | warn | info
    var message: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ruleId = try c.decodeIfPresent(String.self, forKey: .ruleId)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        severity = try c.decodeIfPresent(String.self, forKey: .severity) ?? "info"
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
    }
    enum CodingKeys: String, CodingKey { case ruleId, ok, severity, message }
}

struct CoachSessionSnapshot: Codable, Sendable, Hashable {
    var date: String?
    var sport: String?
    var title: String?
    var minutes: Double?
    var km: Double?
    var hard: Bool?
    var intent: String?
    var status: String?

    /// "Thu 15 Dec · 60 min · 8 km · hard".
    var summary: String {
        var parts: [String] = []
        if let d = date { parts.append(CoachStyle.day(d)) }
        if let m = minutes { parts.append(String(localized: "\(Int(m.rounded())) min")) }
        if let k = km, k > 0 { parts.append("\(k.clean) km") }
        if hard == true { parts.append(String(localized: "hard")) }
        return parts.joined(separator: " · ")
    }
}

/// ProposalView: superset of the dashboard's proposals (state machine + before/after + rule checks).
struct CoachProposalView: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var kind: String
    var reason: String?
    var source: String?
    var sessionId: String?
    var coachSessionId: String?
    var sessionTitle: String?
    var sessionType: String?
    var sessionDate: String?
    var toDate: String?
    var factor: Double?
    var evidence: String?
    var readiness: Double?
    var state: String
    var createdAt: Date?
    var decidedAt: Date?
    var undoUntil: Date?
    var before: CoachSessionSnapshot?
    var after: CoachSessionSnapshot?
    var checks: [CoachCheck]
    var blocked: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "move"
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId)
        coachSessionId = try c.decodeIfPresent(String.self, forKey: .coachSessionId)
        sessionTitle = try c.decodeIfPresent(String.self, forKey: .sessionTitle)
        sessionType = try c.decodeIfPresent(String.self, forKey: .sessionType)
        sessionDate = try c.decodeIfPresent(String.self, forKey: .sessionDate)
        toDate = try c.decodeIfPresent(String.self, forKey: .toDate)
        factor = try c.decodeIfPresent(Double.self, forKey: .factor)
        evidence = try c.decodeIfPresent(String.self, forKey: .evidence)
        readiness = try c.decodeIfPresent(Double.self, forKey: .readiness)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "Pending"
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        decidedAt = try? c.decodeIfPresent(Date.self, forKey: .decidedAt)
        undoUntil = try? c.decodeIfPresent(Date.self, forKey: .undoUntil)
        before = try c.decodeIfPresent(CoachSessionSnapshot.self, forKey: .before)
        after = try c.decodeIfPresent(CoachSessionSnapshot.self, forKey: .after)
        checks = try c.decodeIfPresent([CoachCheck].self, forKey: .checks) ?? []
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
    }
    enum CodingKeys: String, CodingKey {
        case id, kind, reason, source, sessionId, coachSessionId, sessionTitle, sessionType, sessionDate, toDate, factor, evidence
        case readiness, state, createdAt, decidedAt, undoUntil, before, after, checks, blocked
    }

    var isPending: Bool { state == "Pending" }

    /// Undo stays available for 10 minutes after Accept.
    func canUndo(at now: Date) -> Bool { state == "Accepted" && (undoUntil.map { $0 > now } ?? false) }

    var title: String {
        switch kind {
        case "rest": return String(localized: "Rest instead")
        case "swap_easy": return String(localized: "Make it easy")
        case "shorten": return String(localized: "Shorten to \(Int(((factor ?? 1) * 100).rounded()))%")
        case "move": return String(localized: "Move to \(CoachStyle.day(toDate ?? ""))")
        case "skip": return String(localized: "Skip this session")
        case "swap_sport": return String(localized: "Swap the sport")
        case "make_harder": return String(localized: "Make it harder")
        case "restore": return String(localized: "Put it back in the plan")
        case "new_session": return String(localized: "Add a session")
        case "week": return String(localized: "Plan for the week")
        case "pace_update", "pace_adjust": return String(localized: "Update your paces")
        default: return kind.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

struct CoachProposalList: Decodable, Sendable { var proposals: [CoachProposalView] }

struct CoachDeclineBody: Encodable, Sendable { var reason: String? }

struct CoachProposalEditBody: Encodable, Sendable {
    var toDate: String?
    var factor: Double?
    var doc: WorkoutDoc?
}

/// CoachSessionView: one multisport session (coach, run plan or team game).
struct CoachSessionView: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var source: String?
    var date: String
    var startTime: String?
    var sport: String
    var intent: String?
    var title: String
    var minutes: Double?
    var km: Double?
    var hard: Bool
    var locked: Bool
    var status: String?
    var plyoContacts: Int?
    var customWorkoutId: String?
    var workout: WorkoutDoc?
    var adjustment: String?
    /// The owner's own routine this (upper-body strength) slot runs; the coach only schedules it.
    var templateId: String?
    /// "upper" | "lower" | "full" for strength sessions.
    var region: String?
    /// The weekly focus line of a coach-designed leg session.
    var focus: String?
    /// Upper-body sessions: the owner's routine slot (1 or 2) this session fills.
    var slot: Int?
    /// Whether that slot has a routine (created or picked by the owner); an unlinked slot is a placeholder.
    var linked: Bool?
    /// Unlinked slots: the web routine builder for the slot (the app opens its own editor instead).
    var createRoutineUrl: String?
    /// Why the coach put it there (planner reason; the API's text).
    var reason: String?
    /// False when the server sent no id (team games, previews) and `id` is a local placeholder.
    var hasServerId: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Plan sessions and team games may have no id yet.
        let serverId = try? c.decodeIfPresent(String.self, forKey: .id)
        hasServerId = serverId != nil
        id = serverId ?? UUID().uuidString
        source = try c.decodeIfPresent(String.self, forKey: .source)
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? DateOnly.today
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        sport = try c.decodeIfPresent(String.self, forKey: .sport) ?? "hybrid"
        intent = try c.decodeIfPresent(String.self, forKey: .intent)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        minutes = try c.decodeIfPresent(Double.self, forKey: .minutes)
        km = try c.decodeIfPresent(Double.self, forKey: .km)
        hard = try c.decodeIfPresent(Bool.self, forKey: .hard) ?? false
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        status = try c.decodeIfPresent(String.self, forKey: .status)
        plyoContacts = try c.decodeIfPresent(Int.self, forKey: .plyoContacts)
        customWorkoutId = try c.decodeIfPresent(String.self, forKey: .customWorkoutId)
        workout = try? c.decodeIfPresent(WorkoutDoc.self, forKey: .workout)
        adjustment = try c.decodeIfPresent(String.self, forKey: .adjustment)
        templateId = try? c.decodeIfPresent(String.self, forKey: .templateId)
        region = try? c.decodeIfPresent(String.self, forKey: .region)
        focus = try? c.decodeIfPresent(String.self, forKey: .focus)
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        slot = try? c.decodeIfPresent(Int.self, forKey: .slot)
        linked = try? c.decodeIfPresent(Bool.self, forKey: .linked)
        createRoutineUrl = try? c.decodeIfPresent(String.self, forKey: .createRoutineUrl)
    }
    enum CodingKeys: String, CodingKey {
        case id, source, date, startTime, sport, intent, title, minutes, km, hard, locked, status, plyoContacts, customWorkoutId, workout, adjustment
        case templateId, region, focus, slot, linked, createRoutineUrl, reason
    }

    /// An upper-body session that runs one of the owner's routines, or an upper slot still waiting for one (the coach only
    /// schedules them).
    var isOwnerRoutine: Bool { templateId != nil || slot != nil }
    /// An upper slot with no routine yet: "Create this routine" / "Pick a routine".
    var isUnlinkedSlot: Bool { slot != nil && linked != true && templateId == nil }
    /// The title to show: an unlinked slot's placeholder in the user's language ("Upper 1" / "עליון 1"), else the title.
    @MainActor var displayTitle: String {
        guard isUnlinkedSlot, let n = slot else { return title }
        return CoachL10n.pick("Upper \(n)", "עליון \(n)")
    }
    /// The focus line of a coach-designed leg session, when there is one.
    var legFocus: String? {
        guard region == "lower", let f = focus?.trimmingCharacters(in: .whitespacesAndNewlines), !f.isEmpty else { return nil }
        return f
    }
}

struct CoachPlan: Decodable, Sendable { var sessions: [CoachSessionView] }

struct CoachWeekDay: Decodable, Sendable, Hashable, Identifiable {
    var date: String
    var sessions: [CoachSessionView]
    var id: String { date }
}

struct CoachDropped: Decodable, Sendable, Hashable {
    var title: String
    var reason: String
}

struct CoachWeekView: Decodable, Sendable, Hashable {
    var start: String
    var days: [CoachWeekDay]
    var dropped: [CoachDropped]
    var checks: [CoachCheck]
    var hardDays: Int?
    var totalMinutes: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = try c.decodeIfPresent(String.self, forKey: .start) ?? DateOnly.today
        days = try c.decodeIfPresent([CoachWeekDay].self, forKey: .days) ?? []
        dropped = try c.decodeIfPresent([CoachDropped].self, forKey: .dropped) ?? []
        checks = try c.decodeIfPresent([CoachCheck].self, forKey: .checks) ?? []
        hardDays = try c.decodeIfPresent(Int.self, forKey: .hardDays)
        totalMinutes = try c.decodeIfPresent(Double.self, forKey: .totalMinutes)
    }
    enum CodingKeys: String, CodingKey { case start, days, dropped, checks, hardDays, totalMinutes }
}

struct CoachWorkoutCard: Decodable, Sendable, Hashable {
    var workout: WorkoutDoc
    var estimate: WorkoutEstimate?
    var issues: [WorkoutIssue]
    var customWorkoutId: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workout = try c.decode(WorkoutDoc.self, forKey: .workout)
        estimate = try c.decodeIfPresent(WorkoutEstimate.self, forKey: .estimate)
        issues = try c.decodeIfPresent([WorkoutIssue].self, forKey: .issues) ?? []
        customWorkoutId = try c.decodeIfPresent(String.self, forKey: .customWorkoutId)
    }
    enum CodingKeys: String, CodingKey { case workout, estimate, issues, customWorkoutId }
}

struct CoachMetricPoint: Decodable, Sendable, Hashable, Identifiable {
    var date: String
    var value: Double?
    var id: String { date }
    var day: Date { API.parseDate(date) ?? .distantPast }
}

struct CoachMetricCard: Decodable, Sendable, Hashable {
    var metric: String
    var label: String
    var unit: String?
    var value: Double?
    var delta: Double?
    var baseline: Double?
    var low: Double?
    var high: Double?
    var series: [CoachMetricPoint]
    var missing: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        metric = try c.decodeIfPresent(String.self, forKey: .metric) ?? ""
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? metric.uppercased()
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        value = try c.decodeIfPresent(Double.self, forKey: .value)
        delta = try c.decodeIfPresent(Double.self, forKey: .delta)
        baseline = try c.decodeIfPresent(Double.self, forKey: .baseline)
        low = try c.decodeIfPresent(Double.self, forKey: .low)
        high = try c.decodeIfPresent(Double.self, forKey: .high)
        series = try c.decodeIfPresent([CoachMetricPoint].self, forKey: .series) ?? []
        missing = try c.decodeIfPresent(String.self, forKey: .missing)
    }
    enum CodingKeys: String, CodingKey { case metric, label, unit, value, delta, baseline, low, high, series, missing }
}

struct CoachDriver: Decodable, Sendable, Hashable {
    var code: String
    var text: String
}

struct CoachReadinessCard: Decodable, Sendable, Hashable {
    var score: Double?
    var band: String
    var drivers: [CoachDriver]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        score = try c.decodeIfPresent(Double.self, forKey: .score)
        band = try c.decodeIfPresent(String.self, forKey: .band) ?? CoachStyle.band(score: score.map { Int($0.rounded()) })
        drivers = try c.decodeIfPresent([CoachDriver].self, forKey: .drivers) ?? []
    }
    enum CodingKeys: String, CodingKey { case score, band, drivers }
}

struct CoachSafetyCard: Decodable, Sendable, Hashable {
    var kind: String                // red_flag | medication
    var title: String
    var text: String
    var until: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "red_flag"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? c.decodeIfPresent(String.self, forKey: .body) ?? ""
        until = try? c.decodeIfPresent(Date.self, forKey: .until)
    }
    enum CodingKeys: String, CodingKey { case kind, title, text, body, until }
}

/// MemoryView: one thing the coach remembers.
struct CoachMemory: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var key: String
    var label: String?
    var value: JSONValue?
    var evidence: String?
    var source: String?             // chat | settings | inferred
    var confidence: Double?
    var createdAt: Date?
    var lastUsedAt: Date?

    var title: String { label ?? key.replacingOccurrences(of: "_", with: " ").capitalized }
    var valueText: String { value?.displayText ?? "" }
}

struct CoachMemoryList: Decodable, Sendable { var memories: [CoachMemory] }
struct CoachMemoryUpdate: Encodable, Sendable { var value: JSONValue }

struct CoachRpeActivity: Codable, Sendable, Hashable {
    var kind: String
    var id: String
    var title: String?
    var date: String?
}

struct CoachRpeBody: Encodable, Sendable {
    var kind: String
    var id: String
    var rpe: Int
    var note: String?
}

struct CoachRpeResult: Decodable, Sendable {
    var ok: Bool?
    var load: Double?
}

struct CoachPainEntry: Codable, Sendable, Hashable {
    var area: String
    var score: Int
}

struct CoachCheckinBody: Encodable, Sendable {
    var sleep: Int?
    var soreness: Int?
    var stress: Int?
    var mood: Int?
    var pain: [CoachPainEntry]?
    var note: String?
}

struct CoachCheckinResult: Decodable, Sendable {
    var gates: [CoachCheck]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gates = try c.decodeIfPresent([CoachCheck].self, forKey: .gates) ?? []
    }
    enum CodingKeys: String, CodingKey { case gates }
}

enum CoachPainAreas {
    static let all = ["ankle_l", "ankle_r", "knee_l", "knee_r", "hamstring_l", "hamstring_r", "calf_l", "calf_r", "hip",
                      "lower_back", "shoulder", "achilles_l", "achilles_r", "foot", "other"]

    static func title(_ a: String) -> String {
        let side = a.hasSuffix("_l") ? String(localized: " (left)") : a.hasSuffix("_r") ? String(localized: " (right)") : ""
        let base = a.hasSuffix("_l") || a.hasSuffix("_r") ? String(a.dropLast(2)) : a
        let name: String = switch base {
        case "ankle": String(localized: "Ankle")
        case "knee": String(localized: "Knee")
        case "hamstring": String(localized: "Hamstring")
        case "calf": String(localized: "Calf")
        case "hip": String(localized: "Hip")
        case "lower_back": String(localized: "Lower back")
        case "shoulder": String(localized: "Shoulder")
        case "achilles": String(localized: "Achilles")
        case "foot": String(localized: "Foot")
        default: String(localized: "Other")
        }
        return name + side
    }
}

// MARK: Usage

struct CoachUsageModel: Decodable, Sendable, Hashable, Identifiable {
    var model: String
    var calls: Int
    var costUsd: Double
    var id: String { model }
}

struct CoachUsageDay: Decodable, Sendable, Hashable, Identifiable {
    var date: String
    var costUsd: Double
    var id: String { date }
    var day: Date { API.parseDate(date) ?? .distantPast }
}

struct CoachUsage: Decodable, Sendable, Hashable {
    var month: String?
    var spendUsd: Double
    var softCapUsd: Double?
    var hardCapUsd: Double?
    var byModel: [CoachUsageModel]
    var days: [CoachUsageDay]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = try c.decodeIfPresent(String.self, forKey: .month)
        spendUsd = try c.decodeIfPresent(Double.self, forKey: .spendUsd) ?? 0
        softCapUsd = try c.decodeIfPresent(Double.self, forKey: .softCapUsd)
        hardCapUsd = try c.decodeIfPresent(Double.self, forKey: .hardCapUsd)
        byModel = try c.decodeIfPresent([CoachUsageModel].self, forKey: .byModel) ?? []
        days = try c.decodeIfPresent([CoachUsageDay].self, forKey: .days) ?? []
    }
    enum CodingKeys: String, CodingKey { case month, spendUsd, softCapUsd, hardCapUsd, byModel, days }
}

// MARK: Settings

struct CoachSettingOption: Decodable, Sendable, Hashable, Identifiable {
    var value: String
    var label: String
    var labelHe: String?
    var id: String { value }
    @MainActor var title: String { CoachL10n.pick(label, labelHe) }
}

struct CoachSettingDef: Decodable, Sendable, Hashable, Identifiable {
    var key: String
    var label: String
    var labelHe: String?
    var type: String                // enum|multi|int|bool|text|time|weekday|sportMix|availability|teamGames|injuries|order
    var options: [CoachSettingOption]
    var min: Double?
    var max: Double?
    var defaultValue: JSONValue?
    var onboarding: Bool
    var help: String?
    var helpHe: String?
    var id: String { key }

    @MainActor var title: String { CoachL10n.pick(label, labelHe) }
    @MainActor var helpText: String? { help.map { CoachL10n.pick($0, helpHe) } }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? key
        labelHe = try c.decodeIfPresent(String.self, forKey: .labelHe)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "text"
        options = try c.decodeIfPresent([CoachSettingOption].self, forKey: .options) ?? []
        min = try c.decodeIfPresent(Double.self, forKey: .min)
        max = try c.decodeIfPresent(Double.self, forKey: .max)
        defaultValue = try c.decodeIfPresent(JSONValue.self, forKey: .defaultValue)
        onboarding = try c.decodeIfPresent(Bool.self, forKey: .onboarding) ?? false
        help = try c.decodeIfPresent(String.self, forKey: .help)
        helpHe = try c.decodeIfPresent(String.self, forKey: .helpHe)
    }
    enum CodingKeys: String, CodingKey {
        case key, label, labelHe, type, options, min, max, defaultValue = "default", onboarding, help, helpHe
    }
}

struct CoachSettingGroup: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var title: String
    var titleHe: String?
    var settings: [CoachSettingDef]
    @MainActor var localizedTitle: String { CoachL10n.pick(title, titleHe) }
}

struct CoachSettingsSchema: Decodable, Sendable, Hashable { var groups: [CoachSettingGroup] }

/// GET/PUT /api/coach/me/settings.
struct CoachSettingsValues: Decodable, Sendable, Hashable {
    var values: [String: JSONValue]
    var onboarded: Bool
    var onboardedAt: Date?
    /// The account skipped the first-run setup (nil: an older server that doesn't say).
    var onboardingSkipped: Bool?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        values = try c.decodeIfPresent([String: JSONValue].self, forKey: .values) ?? [:]
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        onboardedAt = try? c.decodeIfPresent(Date.self, forKey: .onboardedAt)
        onboardingSkipped = try? c.decodeIfPresent(Bool.self, forKey: .onboardingSkipped)
    }
    enum CodingKeys: String, CodingKey { case values, onboarded, onboardedAt, onboardingSkipped }
}

struct CoachSettingsBody: Encodable, Sendable { var values: [String: JSONValue] }

enum CoachOnboarding {
    /// The 8 ★ keys, in the order the questions are asked.
    static let keys = ["primary_goal", "sport_mix", "available_days", "experience", "intensity_preference", "coach_tone", "units", "watch"]
}

// MARK: - Localisation + JSON helpers

/// FORMA is bilingual: server-provided Hebrew labels are used when the profile (or the device) is Hebrew.
enum CoachL10n {
    @MainActor static var isHebrew: Bool {
        if let l = Session.shared.me?.locale { return l == "he" }
        return Locale.current.language.languageCode?.identifier == "he"
    }
    @MainActor static var locale: String { isHebrew ? "he" : "en" }
    @MainActor static func pick(_ en: String, _ he: String?) -> String {
        if isHebrew, let he, !he.isEmpty { return he }
        return en
    }
}

extension JSONValue {
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var intValue: Int? { number.map { Int($0.rounded()) } }

    /// A short human-readable rendering (memory values, unknown settings).
    var displayText: String {
        switch self {
        case .string(let s): return s
        case .number(let n): return n.clean
        case .bool(let b): return b ? String(localized: "Yes") : String(localized: "No")
        case .null: return "–"
        case .array(let a): return a.map(\.displayText).joined(separator: ", ")
        case .object(let o): return o.keys.sorted().map { "\($0): \(o[$0]?.displayText ?? "")" }.joined(separator: ", ")
        }
    }
}
