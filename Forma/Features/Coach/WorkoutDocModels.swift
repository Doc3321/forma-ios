import Foundation

// MARK: - WorkoutDoc v1 (docs/coach-api.md §6, spec §6.1)
//
// One step model for every sport. Keys inside a doc are the spec's snake_case (`time_s`, `restBetween_s`); every
// decoder here is lenient (missing keys get defaults) so a doc from the coach, a template or an older client always
// opens in the builder. Each block and step carries a local id for SwiftUI lists; it is never sent to the server.

/// Exactly one primary dose: time, distance, reps, shots, sets×reps, sets×time, contacts or open (press lap).
struct WorkoutDose: Codable, Sendable, Hashable {
    var timeS: Int?
    var distanceM: Double?
    var reps: Int?
    var shots: Int?
    var sets: Int?
    var contacts: Int?
    var open: Bool?

    enum CodingKeys: String, CodingKey {
        case timeS = "time_s", distanceM = "distance_m", reps, shots, sets, contacts, open
    }

    /// The editor's dose kinds.
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case time, distance, reps, shots, setsReps, setsTime, contacts, open
        var id: String { rawValue }
        var title: String {
            switch self {
            case .time: String(localized: "Time")
            case .distance: String(localized: "Distance")
            case .reps: String(localized: "Reps")
            case .shots: String(localized: "Shots")
            case .setsReps: String(localized: "Sets × reps")
            case .setsTime: String(localized: "Sets × time")
            case .contacts: String(localized: "Contacts")
            case .open: String(localized: "Open (lap to finish)")
            }
        }
    }

    var kind: Kind {
        if let _ = sets, timeS != nil { return .setsTime }
        // "2 sets of 15 contacts" (jumps) and "3 sets of 10 shots" are not sets of reps.
        if let _ = sets, reps == nil, contacts != nil { return .contacts }
        if let _ = sets, reps == nil, shots != nil { return .shots }
        if let _ = sets { return .setsReps }
        if timeS != nil { return .time }
        if distanceM != nil { return .distance }
        if shots != nil { return .shots }
        if contacts != nil { return .contacts }
        if reps != nil { return .reps }
        return .open
    }

    /// A sensible default dose of the given kind, keeping numbers that still fit.
    func converted(to k: Kind) -> WorkoutDose {
        switch k {
        case .time: return WorkoutDose(timeS: timeS ?? 60)
        case .distance: return WorkoutDose(distanceM: distanceM ?? 400)
        case .reps: return WorkoutDose(reps: reps ?? 10)
        case .shots: return WorkoutDose(shots: shots ?? 25)
        case .setsReps: return WorkoutDose(reps: reps ?? 8, sets: sets ?? 3)
        case .setsTime: return WorkoutDose(timeS: timeS ?? 30, sets: sets ?? 3)
        case .contacts: return WorkoutDose(contacts: contacts ?? 20)
        case .open: return WorkoutDose(open: true)
        }
    }

    /// "25 shots", "1:00", "3×5", "400 m", "3×0:30", "40 contacts", "open".
    var label: String {
        switch kind {
        case .setsTime: return "\(sets ?? 1)×\(WorkoutDocFormat.clock(timeS ?? 0))"
        case .setsReps: return "\(sets ?? 1)×\(reps ?? 0)"
        case .time: return WorkoutDocFormat.clock(timeS ?? 0)
        case .distance: return WorkoutDocFormat.meters(distanceM ?? 0)
        case .shots:
            let each = String(localized: "\(shots ?? 0) shots")
            return sets.map { "\($0)×\(each)" } ?? each
        case .contacts:
            let each = String(localized: "\(contacts ?? 0) contacts")
            return sets.map { "\($0)×\(each)" } ?? each
        case .reps: return String(localized: "\(reps ?? 0) reps")
        case .open: return String(localized: "open")
        }
    }

    /// Rough seconds for previews (the server's estimate is the source of truth).
    var roughSeconds: Int {
        switch kind {
        case .time: return timeS ?? 0
        case .setsTime: return (sets ?? 1) * (timeS ?? 0)
        case .distance: return Int((distanceM ?? 0) * 0.33)
        case .setsReps: return (sets ?? 1) * 60
        case .shots: return (sets ?? 1) * (shots ?? 0) * 6
        case .reps: return (reps ?? 0) * 4
        case .contacts: return (sets ?? 1) * (contacts ?? 0) * 2
        case .open: return 60
        }
    }
}

/// Optional targets. Ranges are two-element arrays (`[fast, slow]` for pace, `[lo, hi]` otherwise).
struct WorkoutTarget: Codable, Sendable, Hashable {
    var paceSPerKm: [Double]?
    var hrBpm: [Double]?
    var hrZone: String?
    var powerW: [Double]?
    var ftpPct: [Double]?
    var rpe: Double?
    var rir: Double?
    var loadKg: Double?
    var pct1rm: Double?
    var makes: Double?
    var makePct: Double?
    var timeSMax: Double?
    var cadence: Double?
    var zone: String?

    enum CodingKeys: String, CodingKey {
        case paceSPerKm = "pace_s_per_km", hrBpm = "hr_bpm", hrZone = "hr_zone", powerW = "power_w", ftpPct = "ftp_pct"
        case rpe, rir, loadKg = "load_kg", pct1rm = "pct_1rm", makes, makePct = "make_pct", timeSMax = "time_s_max", cadence, zone
    }

    var isEmpty: Bool { self == WorkoutTarget() }

    /// "RPE 7 · 15 makes · 100 kg".
    var label: String {
        var parts: [String] = []
        if let p = paceSPerKm, p.count == 2 { parts.append("\(WorkoutDocFormat.clock(Int(p[0])))–\(WorkoutDocFormat.clock(Int(p[1])))/km") }
        if let h = hrBpm, h.count == 2 { parts.append("\(Int(h[0]))–\(Int(h[1])) bpm") }
        if let z = hrZone ?? zone { parts.append(z) }
        if let w = powerW, w.count == 2 { parts.append("\(Int(w[0]))–\(Int(w[1])) W") }
        if let f = ftpPct, f.count == 2 { parts.append("\(Int(f[0]))–\(Int(f[1]))% FTP") }
        if let r = rpe { parts.append("RPE \(r.clean)") }
        if let r = rir { parts.append("RIR \(r.clean)") }
        if let l = loadKg { parts.append("\(l.clean) kg") }
        if let p = pct1rm { parts.append("\(p.clean)% 1RM") }
        if let m = makes { parts.append(String(localized: "\(Int(m)) makes")) }
        if let m = makePct { parts.append(String(localized: "\(Int(m))% makes")) }
        if let t = timeSMax { parts.append(String(localized: "under \(WorkoutDocFormat.clock(Int(t)))")) }
        if let c = cadence { parts.append("\(Int(c)) spm") }
        return parts.joined(separator: " · ")
    }
}

struct WorkoutDocRecovery: Codable, Sendable, Hashable {
    var dose: WorkoutDose
    var target: WorkoutTarget?

    init(dose: WorkoutDose, target: WorkoutTarget? = nil) { self.dose = dose; self.target = target }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dose = try c.decodeIfPresent(WorkoutDose.self, forKey: .dose) ?? WorkoutDose(open: true)
        target = try c.decodeIfPresent(WorkoutTarget.self, forKey: .target)
    }
}

struct WorkoutDocStep: Codable, Sendable, Hashable, Identifiable {
    var localId = UUID().uuidString
    var ref: String?
    var kind: String?
    var name: String?
    var dose: WorkoutDose
    var target: WorkoutTarget?
    var repeats: Int?
    var recovery: WorkoutDocRecovery?
    var note: String?

    var id: String { localId }

    enum CodingKeys: String, CodingKey { case ref, kind, name, dose, target, repeats = "repeat", recovery, note }

    init(ref: String? = nil, kind: String? = nil, name: String? = nil, dose: WorkoutDose, target: WorkoutTarget? = nil,
         repeats: Int? = nil, recovery: WorkoutDocRecovery? = nil, note: String? = nil) {
        self.ref = ref; self.kind = kind; self.name = name; self.dose = dose; self.target = target
        self.repeats = repeats; self.recovery = recovery; self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decodeIfPresent(String.self, forKey: .ref)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        dose = try c.decodeIfPresent(WorkoutDose.self, forKey: .dose) ?? WorkoutDose(open: true)
        target = try c.decodeIfPresent(WorkoutTarget.self, forKey: .target)
        repeats = try c.decodeIfPresent(Int.self, forKey: .repeats)
        recovery = try c.decodeIfPresent(WorkoutDocRecovery.self, forKey: .recovery)
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(ref, forKey: .ref)
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(dose, forKey: .dose)
        if let target, !target.isEmpty { try c.encode(target, forKey: .target) }
        if let repeats, repeats > 1 { try c.encode(repeats, forKey: .repeats) }
        try c.encodeIfPresent(recovery, forKey: .recovery)
        if let note, !note.trimmed.isEmpty { try c.encode(note, forKey: .note) }
    }

    /// The step's display name: its label, else the library name taken from the ref.
    var title: String {
        if let n = name?.trimmed, !n.isEmpty { return n }
        return WorkoutDocFormat.refName(ref) ?? String(localized: "Step")
    }

    /// "5-spot 3s · 25 shots": what the watch shows for the step.
    var watchName: String { "\(title) · \(dose.label)" }

    /// A copy with fresh local ids (duplicate step).
    func duplicated() -> WorkoutDocStep { var s = self; s.localId = UUID().uuidString; return s }
}

struct WorkoutDocBlock: Codable, Sendable, Hashable, Identifiable {
    var localId = UUID().uuidString
    var kind: String
    var name: String?
    var repeats: Int?
    var restBetweenS: Int?
    var steps: [WorkoutDocStep]

    var id: String { localId }

    enum CodingKeys: String, CodingKey { case kind, name, repeats = "repeat", restBetweenS = "restBetween_s", steps }

    static let kinds = ["warmup", "main", "skill", "strength", "conditioning", "run", "ride", "cooldown"]

    init(kind: String, repeats: Int? = nil, restBetweenS: Int? = nil, steps: [WorkoutDocStep] = []) {
        self.kind = kind; self.repeats = repeats; self.restBetweenS = restBetweenS; self.steps = steps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "main"
        name = try c.decodeIfPresent(String.self, forKey: .name)
        repeats = try c.decodeIfPresent(Int.self, forKey: .repeats)
        restBetweenS = try c.decodeIfPresent(Int.self, forKey: .restBetweenS)
        steps = try c.decodeIfPresent([WorkoutDocStep].self, forKey: .steps) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(name, forKey: .name)
        if let repeats, repeats > 1 { try c.encode(repeats, forKey: .repeats) }
        if let restBetweenS, restBetweenS > 0 { try c.encode(restBetweenS, forKey: .restBetweenS) }
        try c.encode(steps, forKey: .steps)
    }

    static func kindTitle(_ k: String) -> String {
        switch k {
        case "warmup": String(localized: "Warm-up")
        case "main": String(localized: "Main")
        case "skill": String(localized: "Skill")
        case "strength": String(localized: "Strength")
        case "conditioning": String(localized: "Conditioning")
        case "run": String(localized: "Run")
        case "ride": String(localized: "Ride")
        case "cooldown": String(localized: "Cool-down")
        default: k.capitalized
        }
    }
}

struct WorkoutDoc: Codable, Sendable, Hashable {
    var id: String?
    var name: String
    var sport: String
    var tags: [String]
    var estMinutes: Int?
    var rpeTarget: Double?
    var notes: String?
    var visibility: String?
    var blocks: [WorkoutDocBlock]

    static let sports = ["basketball", "strength", "run", "ride", "hybrid", "mobility"]

    init(id: String? = nil, name: String, sport: String, tags: [String] = [], estMinutes: Int? = nil, rpeTarget: Double? = nil,
         notes: String? = nil, visibility: String? = "private", blocks: [WorkoutDocBlock]) {
        self.id = id; self.name = name; self.sport = sport; self.tags = tags; self.estMinutes = estMinutes
        self.rpeTarget = rpeTarget; self.notes = notes; self.visibility = visibility; self.blocks = blocks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        sport = try c.decodeIfPresent(String.self, forKey: .sport) ?? "hybrid"
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        estMinutes = try? c.decodeIfPresent(Int.self, forKey: .estMinutes)
        if estMinutes == nil, let d = try? c.decodeIfPresent(Double.self, forKey: .estMinutes) { estMinutes = Int(d.rounded()) }
        rpeTarget = try c.decodeIfPresent(Double.self, forKey: .rpeTarget)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility)
        blocks = try c.decodeIfPresent([WorkoutDocBlock].self, forKey: .blocks) ?? []
    }

    /// A new, empty doc with warm-up, main and cool-down blocks.
    static func blank(sport: String = "basketball") -> WorkoutDoc {
        WorkoutDoc(name: "", sport: sport, blocks: [WorkoutDocBlock(kind: "warmup"), WorkoutDocBlock(kind: "main"), WorkoutDocBlock(kind: "cooldown")])
    }

    /// Stable JSON for change detection and the offline draft (local ids are not part of it).
    var fingerprint: String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    var stepCount: Int { blocks.reduce(0) { $0 + $1.steps.count } }

    static func sportTitle(_ s: String) -> String {
        switch s {
        case "basketball": String(localized: "Basketball")
        case "strength": String(localized: "Strength")
        case "run": String(localized: "Run")
        case "ride": String(localized: "Ride")
        case "hybrid": String(localized: "Hybrid")
        case "mobility": String(localized: "Mobility")
        default: s.capitalized
        }
    }

    static func sportSymbol(_ s: String) -> String {
        switch s {
        case "basketball": "basketball.fill"
        case "strength": "dumbbell.fill"
        case "run": "figure.run"
        case "ride": "figure.outdoor.cycle"
        case "mobility": "figure.flexibility"
        default: "figure.mixed.cardio"
        }
    }
}

struct WorkoutEstimate: Codable, Sendable, Hashable {
    var minutes: Double?
    var load: Double?
    /// Impact load points (the server sends a number, not a level).
    var impact: Double?
    var contacts: Int?
}

struct WorkoutIssue: Codable, Sendable, Hashable {
    var path: String?
    var code: String?
    var message: String
    var severity: String?
    var isError: Bool { severity != "warning" }
}

/// POST /api/workouts/custom/validate and /scale, /api/coach/hoops/compose.
struct WorkoutValidation: Decodable, Sendable {
    var valid: Bool?
    var doc: WorkoutDoc?
    var estimate: WorkoutEstimate?
    var issues: [WorkoutIssue]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        valid = try c.decodeIfPresent(Bool.self, forKey: .valid)
        doc = try c.decodeIfPresent(WorkoutDoc.self, forKey: .doc)
        estimate = try c.decodeIfPresent(WorkoutEstimate.self, forKey: .estimate)
        issues = try c.decodeIfPresent([WorkoutIssue].self, forKey: .issues) ?? []
    }
    enum CodingKeys: String, CodingKey { case valid, doc, estimate, issues }
}

/// A saved builder workout (CustomWorkoutView).
struct CustomWorkoutView: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String?
    var sport: String?
    var doc: WorkoutDoc
    var estimate: WorkoutEstimate?
    var visibility: String?
    var shareUrl: String?
    var version: Int
    var createdAt: Date?
    var updatedAt: Date?
}

struct CustomWorkoutSummary: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var sport: String
    var estMinutes: Double?
    var visibility: String?
    var updatedAt: Date?
    var version: Int?
}

struct CustomWorkoutList: Decodable, Sendable { var workouts: [CustomWorkoutSummary] }

struct CustomWorkoutTemplate: Decodable, Sendable, Hashable, Identifiable {
    var key: String
    var name: String
    var sport: String
    var minutes: Double?
    var doc: WorkoutDoc
    var id: String { key }
}

struct CustomWorkoutTemplates: Decodable, Sendable { var templates: [CustomWorkoutTemplate] }

struct CustomWorkoutCompileResult: Decodable, Sendable {
    struct Routine: Decodable, Sendable, Hashable { var target: String; var id: String; var name: String }
    var routines: [Routine]
    var scheduled: Bool?
}

/// GET /api/coach/library item (drill, exercise or template).
struct CoachLibraryItem: Decodable, Sendable, Hashable, Identifiable {
    var key: String
    var ref: String?
    var name: String
    var kind: String?
    var category: String?
    var measure: String?
    var defaultDose: WorkoutDose?
    var impact: String?
    var rpe: Double?
    var level: Int?
    var equipment: [String]?
    var space: String?
    var cue: String?
    var progression: String?
    var regression: String?
    var sport: String?
    var minutes: Double?
    var id: String { key }

    /// The step this item adds to a block.
    func step() -> WorkoutDocStep {
        let fallback: () -> WorkoutDose = {
            switch measure {
            case "shots": return WorkoutDose(shots: 25)
            case "time": return WorkoutDose(timeS: 60)
            case "contacts": return WorkoutDose(contacts: 20)
            case "load": return WorkoutDose(reps: 5, sets: 3)
            default: return WorkoutDose(reps: 10)
            }
        }
        let dose = defaultDose ?? fallback()
        let r = ref ?? "\(kind == "exercise" ? "exercise" : "drill"):\(kind == "exercise" ? name : key)"
        return WorkoutDocStep(ref: r, name: name, dose: dose)
    }
}

struct CoachLibrary: Decodable, Sendable { var items: [CoachLibraryItem] }

// MARK: - Formatting

enum WorkoutDocFormat {
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func meters(_ m: Double) -> String {
        m >= 1000 ? "\(Units.trim(m / 1000, 2)) km" : "\(Int(m.rounded())) m"
    }

    /// "drill:five-spot-cs-three" → "Five spot cs three"; "exercise:Trap Bar Deadlift" → "Trap Bar Deadlift".
    static func refName(_ ref: String?) -> String? {
        guard let ref, let colon = ref.firstIndex(of: ":") else { return nil }
        let kind = ref[..<colon]
        let rest = String(ref[ref.index(after: colon)...])
        guard !rest.isEmpty else { return nil }
        if kind == "exercise" { return rest }
        let words = rest.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// "m:ss" → seconds.
    static func parseClock(_ s: String) -> Int? {
        let parts = s.trimmed.split(separator: ":").map { Int($0) }
        if parts.contains(where: { $0 == nil }) || parts.isEmpty { return nil }
        let v = parts.compactMap { $0 }
        switch v.count {
        case 1: return v[0]
        case 2: return v[0] * 60 + v[1]
        case 3: return v[0] * 3600 + v[1] * 60 + v[2]
        default: return nil
        }
    }
}
