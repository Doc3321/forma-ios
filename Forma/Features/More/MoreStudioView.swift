import SwiftUI

// MARK: - Share model

/// What a Social Studio card can show: real, already-formatted numbers from one session, period or achievement.
struct MoreShareMetric: Identifiable, Hashable {
    let key: String
    let label: String
    let value: String
    var unit: String? = nil
    var detail: String? = nil
    var hero = false
    var primary = false
    var id: String { key }
}

struct MoreSharePoint: Hashable {
    let label: String
    let value: Double
    var display: String? = nil
    var highlight = false
}

struct MoreShareChart: Hashable {
    let key: String
    let label: String
    var line = false
    let points: [MoreSharePoint]
    /// Pace: lower is better, so faster bars draw taller.
    var invert = false
    var maxValue: Double? = nil
}

struct MoreShareRow: Hashable {
    let key: String
    let label: String
    let value: String
    var unit: String? = nil
    var detail: String? = nil
    var ratio: Double? = nil
}

struct MoreShareCompareRow: Hashable {
    let key: String
    let label: String
    let before: String
    let now: String
    let delta: String
    /// 1 better, -1 worse, 0 same.
    let trend: Int
}

struct MoreShareActivity {
    let id: String
    let sport: String              // strength | running | basketball | multi | nutrition
    let title: String
    var subtitle: String? = nil
    let dateLabel: String
    var tags: [String] = []
    var metrics: [MoreShareMetric]
    var charts: [MoreShareChart] = []
    var breakdownTitle: String? = nil
    var breakdown: [MoreShareRow] = []
    var compareAgainst: String? = nil
    var compareRows: [MoreShareCompareRow] = []
    /// (latitude, longitude) of a recorded run.
    var route: [(Double, Double)] = []
    var achievementCaption: String? = nil
    var isAchievement = false
}

/// Where a card's data comes from.
enum MoreShareSource: Hashable {
    case workout(String)
    case run(String)
    case hoops(MoreHoopsRow)
    case meal(date: String, meal: String)
    case foodDay(String)
    case progress(String)          // week | month | multi | consistency | basketball | running | strength
    case achievement(MoreAchievement)
}

enum MoreSport {
    static func tint(_ sport: String) -> Color {
        switch sport {
        case "strength": Theme.strength
        case "running": Theme.run
        case "basketball": Theme.hoops
        case "nutrition": Theme.food
        default: Theme.accent
        }
    }

    static func symbol(_ sport: String) -> String {
        switch sport {
        case "strength": "dumbbell.fill"
        case "running": "figure.run"
        case "basketball": "basketball.fill"
        case "nutrition": "fork.knife"
        default: "figure.mixed.cardio"
        }
    }

    static func name(_ sport: String) -> String {
        switch sport {
        case "strength": String(localized: "Strength")
        case "running": String(localized: "Running")
        case "basketball": String(localized: "Basketball")
        case "nutrition": String(localized: "Nutrition")
        default: String(localized: "Training")
        }
    }
}

// MARK: - Studio home

/// Social Studio home: share a recent session, a progress story or an achievement. Port of web /studio.
struct MoreStudioView: View {
    @State private var achievements: Resource<[MoreAchievement]>
    @State private var workouts = Resource<[MoreWorkoutRow]>("/api/workouts/?page=1&pageSize=10")
    @State private var runs = Resource<[MoreRunRow]>("/api/runs/?page=1&pageSize=20")
    @State private var hoops = Resource<[MoreHoopsRow]>("/api/hoops/sessions?limit=60")
    @State private var diary: Resource<MoreDiaryDay>
    @State private var allRecent = false
    @State private var allAchievements = false

    private let today = DateOnly.today

    init() {
        let tz = TimeZone.current.secondsFromGMT() / 60
        let ws = MoreStudioDates.sundayFirst ? "sun" : "mon"
        _achievements = State(initialValue: Resource<[MoreAchievement]>("/api/social/achievements?today=\(DateOnly.today)&tz=\(tz)&weekStart=\(ws)"))
        _diary = State(initialValue: Resource<MoreDiaryDay>("/api/nutrition/diary?date=\(DateOnly.today)"))
    }

    private struct Recent: Identifiable {
        let id: String
        let sport: String
        let title: String
        let date: String
        let detail: String
        let source: MoreShareSource
    }

    private struct Story: Identifiable { let kind: String; let symbol: String; let sport: String; var id: String { kind } }

    private static let stories: [Story] = [
        Story(kind: "week", symbol: "calendar", sport: "multi"), Story(kind: "month", symbol: "calendar.badge.clock", sport: "multi"),
        Story(kind: "multi", symbol: "figure.mixed.cardio", sport: "multi"), Story(kind: "consistency", symbol: "flame.fill", sport: "running"),
        Story(kind: "basketball", symbol: "basketball.fill", sport: "basketball"), Story(kind: "running", symbol: "figure.run", sport: "running"),
        Story(kind: "strength", symbol: "dumbbell.fill", sport: "strength"),
    ]

    private var recent: [Recent] {
        var list: [Recent] = []
        for w in workouts.value ?? [] where w.completedAt != nil {
            let detail = (w.totalVolumeKg ?? 0) > 0 ? MoreShareFormat.joined(MoreShareFormat.volume(w.totalVolumeKg ?? 0)) : String(localized: "\(Int(w.completedSets ?? 0)) sets")
            list.append(Recent(id: "workout:\(w.id)", sport: "strength", title: w.name, date: MoreStudioDates.day(w.startedAt), detail: detail, source: .workout(w.id)))
        }
        for r in runs.value ?? [] {
            list.append(Recent(id: "run:\(r.id)", sport: "running", title: MoreShareBuilder.runType(r.type), date: MoreStudioDates.day(r.startedAt),
                               detail: "\(MoreShareFormat.joined(MoreShareFormat.distance(r.distanceKm))) · \(Durations.clock(r.durationSeconds))", source: .run(r.id)))
        }
        for h in hoops.value ?? [] where h.status == "Completed" || h.status == "Partial" {
            let detail = (h.attempts ?? 0) > 0 ? "\(Int(h.makes ?? 0))/\(Int(h.attempts ?? 0))" : h.actualMinutes.map { "\(Int($0)) min" } ?? ""
            list.append(Recent(id: "hoops:\(h.id)", sport: "basketball", title: h.title, date: h.localDate, detail: detail, source: .hoops(h)))
        }
        if let d = diary.value, !d.entries.isEmpty {
            for meal in ["Breakfast", "Lunch", "Dinner", "Snack"] {
                let e = d.entries.filter { $0.meal == meal }
                if e.isEmpty { continue }
                let p = Int(e.reduce(0) { $0 + $1.proteinG }.rounded())
                list.append(Recent(id: "meal:\(today):\(meal)", sport: "nutrition", title: MoreShareBuilder.mealName(meal), date: today,
                                   detail: String(localized: "Protein \(p) g"), source: .meal(date: today, meal: meal)))
            }
            list.append(Recent(id: "food:\(today)", sport: "nutrition", title: String(localized: "Today's food"), date: today,
                               detail: String(localized: "Protein \(Int(d.proteinG.rounded())) g"), source: .foodDay(today)))
        }
        return Array(list.sorted { $0.date > $1.date }.prefix(14))
    }

    var body: some View {
        List {
            Section {
                let items = recent
                if items.isEmpty {
                    Text("Finish a workout, run or Hoops session to share it.").foregroundStyle(.secondary)
                }
                ForEach(allRecent ? items : Array(items.prefix(5))) { r in
                    NavigationLink { MoreStudioEditorView(source: r.source) } label: {
                        HStack(spacing: 12) {
                            MoreSportChip(sport: r.sport)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.body.weight(.medium)).lineLimit(1)
                                Text(MoreText.longDate(r.date) + (r.detail.isEmpty ? "" : " · \(r.detail)"))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                if items.count > 5 {
                    Button(allRecent ? "Show fewer" : "Show all \(items.count)") { withAnimation { allRecent.toggle() } }
                }
            } header: {
                Text("Recent")
            }

            Section("Progress stories") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Self.stories) { s in
                        NavigationLink { MoreStudioEditorView(source: .progress(s.kind)) } label: {
                            VStack(alignment: .leading, spacing: 14) {
                                Image(systemName: s.symbol)
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(MoreSport.tint(s.sport))
                                    .frame(width: 32, height: 32)
                                    .background(MoreSport.tint(s.sport).opacity(0.15), in: .circle)
                                Text(MoreShareBuilder.progressTitle(s.kind)).font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                            .background(Color(.tertiarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section("Achievements") {
                if let list = achievements.value {
                    if list.isEmpty {
                        Text("Achievements appear here when your training earns them — new records, bests and streaks.").foregroundStyle(.secondary)
                    }
                    ForEach(allAchievements ? list : Array(list.prefix(6))) { a in
                        NavigationLink { MoreStudioEditorView(source: .achievement(a)) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "medal.fill")
                                    .foregroundStyle(MoreSport.tint(a.sport))
                                    .frame(width: 32, height: 32)
                                    .background(MoreSport.tint(a.sport).opacity(0.15), in: .circle)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(MoreShareBuilder.achievementTitle(a)).font(.body.weight(.medium)).lineLimit(1)
                                    Text("\(MoreShareBuilder.achievement(a).achievementCaption ?? "") · \(MoreText.longDate(a.date))")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                    if list.count > 6 {
                        Button(allAchievements ? "Show fewer" : "Show all \(list.count)") { withAnimation { allAchievements.toggle() } }
                    }
                } else if let e = achievements.error {
                    Text(e).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }

            Section {
                Label("Fastest way: open a session, pick a template, then Share or Copy overlay and paste it on your photo in Instagram Stories.", systemImage: "sparkles")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Social Studio")
        .live(every: 60) {
            await workouts.load()
            await runs.load()
            await hoops.load()
            await diary.load()
            await achievements.load()
        }
    }
}

struct MoreSportChip: View {
    let sport: String
    var body: some View {
        Image(systemName: MoreSport.symbol(sport))
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(MoreSport.tint(sport))
            .frame(width: 32, height: 32)
            .background(MoreSport.tint(sport).opacity(0.15), in: .circle)
    }
}

// MARK: - Dates & ranges

enum MoreStudioDates {
    @MainActor static var sundayFirst: Bool { Session.shared.me?.locale == "he" }

    /// Local calendar day of an ISO timestamp (falls back to its first 10 characters).
    static func day(_ iso: String) -> String {
        if let d = API.parseDate(iso) { return DateOnly.string(d) }
        return String(iso.prefix(10))
    }

    static func add(_ day: String, _ n: Int) -> String {
        guard let d = DateOnly.parse(day), let r = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return DateOnly.string(r)
    }

    static func days(_ from: String, _ to: String) -> Int {
        guard let a = DateOnly.parse(from), let b = DateOnly.parse(to) else { return 0 }
        return Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
    }

    static func monthStart(_ day: String, offset: Int) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return day }
        var y = p[0], m = p[1] + offset
        while m < 1 { m += 12; y -= 1 }
        while m > 12 { m -= 12; y += 1 }
        return String(format: "%04d-%02d-01", y, m)
    }

    struct Range { let from: String; let to: String; let compareFrom: String?; let compareTo: String? }

    /// Same rules as the web Studio: week / lastWeek / month / lastMonth / d30 / d90, compared with the period before.
    static func range(_ key: String, today: String, sundayFirst: Bool, compare: Bool) -> Range {
        var from: String
        var to = today
        switch key {
        case "week", "lastWeek":
            let wd = Calendar(identifier: .gregorian).component(.weekday, from: DateOnly.parse(today) ?? Date()) - 1  // 0 = Sunday
            from = add(today, -(sundayFirst ? wd : (wd + 6) % 7))
            if key == "lastWeek" { from = add(from, -7); to = add(from, 6) }
        case "month", "lastMonth":
            from = monthStart(today, offset: key == "lastMonth" ? -1 : 0)
            if key == "lastMonth" { to = add(monthStart(today, offset: 0), -1) }
        case "d90":
            from = add(today, -89)
        default:
            from = add(today, -29)
        }
        guard compare else { return Range(from: from, to: to, compareFrom: nil, compareTo: nil) }
        if key == "month" || key == "lastMonth" {
            let prevFrom = monthStart(from, offset: -1)
            let prevTo = add(from, -1)
            if key == "month" {
                let sameLength = add(prevFrom, days(from, to))
                return Range(from: from, to: to, compareFrom: prevFrom, compareTo: sameLength < prevTo ? sameLength : prevTo)
            }
            return Range(from: from, to: to, compareFrom: prevFrom, compareTo: prevTo)
        }
        let n = days(from, to) + 1
        return Range(from: from, to: to, compareFrom: add(from, -n), compareTo: add(from, -1))
    }

    static func rangeLabel(_ from: String, _ to: String) -> String {
        from == to ? MoreText.shortDate(from) : "\(MoreText.shortDate(from)) – \(MoreText.shortDate(to))"
    }
}

// MARK: - Formatting in the user's units

@MainActor enum MoreShareFormat {
    static func weight(_ kg: Double) -> (String, String) { (Units.trim(Units.fromKg(kg), 1), Units.weightUnit) }
    static func volume(_ kg: Double) -> (String, String) { (MoreText.number(Units.fromKg(kg).rounded()), Units.weightUnit) }
    static func distance(_ km: Double, _ digits: Int = 2) -> (String, String) {
        (Units.trim(Units.imperial ? km / 1.609344 : km, digits), Units.distanceUnit)
    }
    static func pace(_ secondsPerKm: Double) -> (String, String) {
        let s = Units.pace(secondsPerKm: secondsPerKm)
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : (s, "")
    }
    static func minutes(_ m: Double) -> (String, String) {
        let t = Int(m.rounded())
        return t >= 100 ? ("\(t / 60):\(String(format: "%02d", t % 60))", "h") : ("\(t)", "min")
    }
    static func joined(_ p: (String, String)) -> String { p.1.isEmpty ? p.0 : "\(p.0) \(p.1)" }
    static func signed(_ n: Double, _ digits: Int = 0) -> String {
        let r = (n * pow(10, Double(digits))).rounded() / pow(10, Double(digits))
        let s = String(format: "%.\(digits)f", abs(r))
        return (r > 0 ? "+" : r < 0 ? "−" : "±") + s
    }
}

// MARK: - Builders (real records → card data; nothing invented, empty metrics left out)

@MainActor enum MoreShareBuilder {
    private typealias F = MoreShareFormat

    private static func m(_ key: String, _ label: String, _ v: (String, String), detail: String? = nil, hero: Bool = false, primary: Bool = false) -> MoreShareMetric {
        MoreShareMetric(key: key, label: label, value: v.0, unit: v.1.isEmpty ? nil : v.1, detail: detail, hero: hero, primary: primary)
    }

    static func runType(_ t: String) -> String {
        switch t {
        case "Easy": String(localized: "Easy run")
        case "Tempo": String(localized: "Tempo run")
        case "Threshold": String(localized: "Threshold run")
        case "Interval": String(localized: "Intervals")
        case "Long": String(localized: "Long run")
        case "Race": String(localized: "Race")
        case "Recovery": String(localized: "Recovery run")
        default: t
        }
    }

    static func mealName(_ meal: String) -> String {
        switch meal {
        case "Breakfast": String(localized: "Breakfast")
        case "Lunch": String(localized: "Lunch")
        case "Dinner": String(localized: "Dinner")
        case "Snack": String(localized: "Snacks")
        default: meal
        }
    }

    static func progressTitle(_ kind: String) -> String {
        switch kind {
        case "week": String(localized: "This week in training")
        case "month": String(localized: "This month in training")
        case "basketball": String(localized: "Basketball shooting progress")
        case "running": String(localized: "Running progress")
        case "strength": String(localized: "Strength progress")
        case "consistency": String(localized: "Training consistency")
        default: String(localized: "Multi-sport summary")
        }
    }

    private static func short(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return first.count > 9 ? String(first.prefix(8)) + "…" : first
    }

    private static func prValue(_ kind: String, _ v: Double) -> (String, String) {
        switch kind {
        case "MaxReps": (MoreText.number(v), "")
        case "MaxDuration": (Durations.clock(v), "")
        case "MaxSessionVolume": F.volume(v)
        default: F.weight(v)
        }
    }

    // Strength
    static func workout(_ r: MoreRecap) -> MoreShareActivity {
        var metrics: [MoreShareMetric] = []
        let order = ["OneRepMaxEstimate", "MaxWeight", "MaxDuration", "MaxReps", "MaxSessionVolume"]
        let prs = (r.prs ?? []).sorted { (order.firstIndex(of: $0.kind) ?? 9) < (order.firstIndex(of: $1.kind) ?? 9) }
        var seen = Set<String>()
        for pr in prs where !seen.contains(pr.exerciseId) {
            seen.insert(pr.exerciseId)
            let prev = F.joined(prValue(pr.kind, pr.previousValue ?? 0))
            metrics.append(m("pr:\(pr.exerciseId)", "\(pr.exerciseName) · \(MoreFriendsFormat.prKind(pr.kind))", prValue(pr.kind, pr.value),
                             detail: String(localized: "Previous best \(prev)"), hero: seen.count == 1, primary: seen.count == 1))
        }
        let volume = r.totalVolumeKg ?? 0
        metrics.append(m("duration", String(localized: "Duration"), (Durations.clock(r.durationSeconds ?? 0), ""), hero: prs.isEmpty && volume <= 0, primary: true))
        if volume > 0 { metrics.append(m("volume", String(localized: "Volume"), F.volume(volume), hero: prs.isEmpty, primary: true)) }
        metrics.append(m("sets", String(localized: "Sets"), (MoreText.number(r.completedSets ?? 0), ""), primary: true))
        if (r.totalReps ?? 0) > 0 { metrics.append(m("reps", String(localized: "Reps"), (MoreText.number(r.totalReps ?? 0), ""))) }
        let exercises = r.exercises ?? []
        metrics.append(m("exercises", String(localized: "Exercises"), (MoreText.number(Double(exercises.count)), ""), primary: prs.isEmpty))
        if !seen.isEmpty { metrics.append(m("records", String(localized: "Records"), (MoreText.number(Double(seen.count)), ""), primary: true)) }
        var rows: [MoreShareRow] = []
        for e in exercises {
            guard let best = e.bestSet, (e.completedSets ?? 0) > 0 else { continue }
            let value: (String, String)
            if e.tracking == "Duration", let d = best.durationSeconds, d > 0 { value = (Durations.clock(d), "") }
            else if (best.weightKg ?? 0) > 0 { let w = F.weight(best.weightKg ?? 0); value = ("\(w.0) × \(Int(best.reps ?? 0))", w.1) }
            else { value = ("× \(Int(best.reps ?? 0))", "") }
            metrics.append(m("lift:\(e.exerciseId)", e.exerciseName, value,
                             detail: (e.est1Rm ?? 0) > 0 && e.tracking == "WeightReps" ? String(localized: "Est. 1RM \(F.joined(F.weight(e.est1Rm ?? 0)))") : nil))
            rows.append(MoreShareRow(key: e.exerciseId, label: e.exerciseName, value: value.0, unit: value.1.isEmpty ? nil : value.1,
                                     detail: String(localized: "\(Int(e.completedSets ?? 0)) sets")))
        }
        let withVolume = exercises.filter { ($0.volumeKg ?? 0) > 0 }
        let charts = withVolume.count >= 2
            ? [MoreShareChart(key: "volume", label: String(localized: "Volume by exercise"),
                              points: withVolume.map { MoreSharePoint(label: short($0.exerciseName), value: $0.volumeKg ?? 0, highlight: seen.contains($0.exerciseId)) })]
            : []
        var bySets: [String: Double] = [:]
        for e in exercises { if let g = e.muscleGroup { bySets[g, default: 0] += e.completedSets ?? 0 } }
        let tags = bySets.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(2).map(\.key)
        let day = MoreStudioDates.day(r.startedAt)
        return MoreShareActivity(id: "workout:\(r.workoutId)", sport: "strength", title: r.name, subtitle: MoreSport.name("strength"),
                                 dateLabel: MoreText.longDate(day), tags: Array(tags), metrics: metrics, charts: charts,
                                 breakdownTitle: rows.isEmpty ? nil : String(localized: "Exercises"), breakdown: rows)
    }

    // Running
    static func run(_ r: MoreRunDetail) -> MoreShareActivity {
        var metrics = [
            m("distance", String(localized: "Distance"), F.distance(r.distanceKm), hero: true, primary: true),
            m("time", String(localized: "Time"), (Durations.clock(r.durationSeconds), ""), primary: true),
        ]
        if r.distanceKm > 0 && r.durationSeconds > 0 { metrics.append(m("pace", String(localized: "Avg pace"), F.pace(r.durationSeconds / r.distanceKm), primary: true)) }
        if let e = r.elevationGainM, e > 0 { metrics.append(m("elevation", String(localized: "Elevation"), (MoreText.number(e), "m"), primary: true)) }
        if let hr = r.avgHeartRate, hr > 0 { metrics.append(m("avgHr", String(localized: "Avg HR"), ("\(Int(hr))", "bpm"))) }
        if let hr = r.maxHeartRate, hr > 0 { metrics.append(m("maxHr", String(localized: "Max HR"), ("\(Int(hr))", "bpm"))) }
        if let c = r.cadenceSpm, c > 0 { metrics.append(m("cadence", String(localized: "Cadence"), ("\(Int(c))", "spm"))) }
        let type = runType(r.type)
        metrics.append(m("type", String(localized: "Run type"), (type, "")))
        let splits = (r.splits ?? []).filter { $0.distanceKm >= 0.3 && $0.durationSeconds > 0 }
        let fastest = splits.map { $0.durationSeconds / $0.distanceKm }.min() ?? 0
        let charts = splits.count >= 2
            ? [MoreShareChart(key: "splits", label: String(localized: "Splits"), points: splits.map {
                let p = $0.durationSeconds / $0.distanceKm
                return MoreSharePoint(label: "\(Int($0.index))", value: p, display: F.pace(p).0, highlight: p == fastest)
            }, invert: true)]
            : []
        let rows: [MoreShareRow] = splits.prefix(12).map {
            let p = $0.durationSeconds / $0.distanceKm
            let v = F.pace(p)
            return MoreShareRow(key: "split:\(Int($0.index))", label: String(localized: "Km \(Int($0.index))"), value: v.0, unit: v.1, ratio: p > 0 ? fastest / p : nil)
        }
        var route: [(Double, Double)] = []
        if r.hasTrack == true, let json = r.trackJson, let data = json.data(using: .utf8),
           let raw = try? JSONSerialization.jsonObject(with: data) as? [[Double]] {
            route = raw.compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil }
        }
        let day = MoreStudioDates.day(r.startedAt)
        return MoreShareActivity(id: "run:\(r.id)", sport: "running", title: type, subtitle: MoreSport.name("running"), dateLabel: MoreText.longDate(day),
                                 tags: [type], metrics: metrics, charts: charts,
                                 breakdownTitle: rows.count >= 2 ? String(localized: "Splits") : nil, breakdown: rows.count >= 2 ? rows : [],
                                 route: route.count >= 2 ? route : [])
    }

    // Basketball (from the session summary: shots, minutes, intensity)
    static func hoops(_ h: MoreHoopsRow) -> MoreShareActivity {
        var metrics: [MoreShareMetric] = []
        let makes = h.makes ?? 0, attempts = h.attempts ?? 0
        if attempts > 0 {
            metrics.append(m("pct", String(localized: "Shooting"), ("\(Int((makes / attempts * 100).rounded()))", "%"),
                             detail: "\(Int(makes)) / \(Int(attempts))", hero: true, primary: true))
            metrics.append(m("makes", String(localized: "Makes"), (MoreText.number(makes), ""), primary: true))
            metrics.append(m("attempts", String(localized: "Attempts"), (MoreText.number(attempts), ""), primary: true))
        }
        if let mins = h.actualMinutes, mins > 0 { metrics.append(m("minutes", String(localized: "Minutes"), F.minutes(mins), hero: attempts <= 0, primary: true)) }
        if let rpe = h.rpe, rpe > 0 { metrics.append(m("intensity", String(localized: "Intensity"), ("\(Int(rpe))", "/10"), primary: true)) }
        if metrics.isEmpty { metrics.append(m("session", String(localized: "Session"), (String(localized: "Done"), ""), hero: true, primary: true)) }
        return MoreShareActivity(id: "hoops:\(h.id)", sport: "basketball", title: h.title, subtitle: MoreSport.name("basketball"),
                                 dateLabel: MoreText.longDate(h.localDate), metrics: metrics)
    }

    // Progress over a period
    static func progress(_ kind: String, _ p: MoreProgress) -> MoreShareActivity {
        let c = p.current
        let prev = p.previous
        var metrics: [MoreShareMetric] = []
        var charts: [MoreShareChart] = []
        func vs(_ now: Double, _ before: Double?) -> String? {
            guard let before else { return nil }
            return String(localized: "\(F.signed(now - before)) vs previous")
        }
        func pct(_ mk: Double, _ at: Double) -> Double? { at > 0 ? 100 * mk / at : nil }
        func weeks(_ key: String, _ label: String, line: Bool = false, max: Double? = nil, _ value: (MoreWeekTotals) -> Double?) -> MoreShareChart {
            MoreShareChart(key: key, label: label, line: line,
                           points: p.weeks.compactMap { w in value(w).map { MoreSharePoint(label: MoreText.shortDate(w.weekStart), value: $0) } },
                           maxValue: max)
        }
        let dayChart = MoreShareChart(key: "days", label: String(localized: "Daily minutes"), points: c.days.map { d in
            let label = c.days.count <= 7 ? (DateOnly.parse(d.date)?.formatted(.dateTime.weekday(.narrow)) ?? "") : String(Int(d.date.suffix(2)) ?? 0)
            return MoreSharePoint(label: label, value: d.strengthMinutes + d.runMinutes + d.hoopsMinutes)
        })
        switch kind {
        case "basketball":
            let now = pct(c.hoops.makes, c.hoops.attempts)
            let before = prev.flatMap { pct($0.hoops.makes, $0.hoops.attempts) }
            if let now {
                metrics.append(m("pct", String(localized: "Shooting"), ("\(Int(now.rounded()))", "%"),
                                 detail: before.map { String(localized: "\(F.signed(now - $0)) pts vs previous") } ?? "\(Int(c.hoops.makes)) / \(Int(c.hoops.attempts))",
                                 hero: true, primary: true))
            }
            metrics.append(m("makes", String(localized: "Makes"), (MoreText.number(c.hoops.makes), ""), detail: vs(c.hoops.makes, prev?.hoops.makes), primary: true))
            metrics.append(m("attempts", String(localized: "Attempts"), (MoreText.number(c.hoops.attempts), ""), detail: vs(c.hoops.attempts, prev?.hoops.attempts), primary: true))
            metrics.append(m("sessions", String(localized: "Sessions"), (MoreText.number(c.hoops.sessions), ""), detail: vs(c.hoops.sessions, prev?.hoops.sessions), hero: now == nil, primary: true))
            if (c.hoops.games ?? 0) > 0 { metrics.append(m("games", String(localized: "Games"), (MoreText.number(c.hoops.games ?? 0), ""))) }
            metrics.append(m("minutes", String(localized: "Total time"), F.minutes(c.hoops.minutes)))
            if p.weeks.contains(where: { $0.attempts > 0 }) {
                charts.append(weeks("weeklyShooting", String(localized: "Weekly shooting %"), line: true, max: 100) { pct($0.makes, $0.attempts) })
            }
        case "running":
            let unit = F.distance(0).1
            metrics.append(m("distance", String(localized: "Distance"), F.distance(c.running.distanceKm, 1),
                             detail: prev.map { p0 in
                                 let d = c.running.distanceKm - p0.running.distanceKm
                                 return String(localized: "\(F.signed(Units.imperial ? d / 1.609344 : d, 1)) \(unit) vs previous")
                             },
                             hero: true, primary: true))
            metrics.append(m("runs", String(localized: "Runs"), (MoreText.number(c.running.runs), ""), detail: vs(c.running.runs, prev?.running.runs), primary: true))
            if let pace = c.running.paceSecondsPerKm, pace > 0 { metrics.append(m("pace", String(localized: "Avg pace"), F.pace(pace), primary: true)) }
            metrics.append(m("time", String(localized: "Total time"), F.minutes(c.running.minutes), primary: true))
            if let l = c.running.longestKm, l > 0 { metrics.append(m("longest", String(localized: "Longest run"), F.distance(l, 1))) }
            if let e = c.running.elevationGainM, e > 0 { metrics.append(m("elevation", String(localized: "Elevation"), (MoreText.number(e), "m"))) }
            charts.append(weeks("weeklyDistance", String(localized: "Weekly distance")) { Units.imperial ? $0.distanceKm / 1.609344 : $0.distanceKm })
        case "strength":
            metrics.append(m("workouts", String(localized: "Workouts"), (MoreText.number(c.strength.workouts), ""), detail: vs(c.strength.workouts, prev?.strength.workouts), hero: true, primary: true))
            if c.strength.volumeKg > 0 { metrics.append(m("volume", String(localized: "Volume"), F.volume(c.strength.volumeKg), primary: true)) }
            metrics.append(m("sets", String(localized: "Sets"), (MoreText.number(c.strength.sets), ""), detail: vs(c.strength.sets, prev?.strength.sets), primary: true))
            metrics.append(m("time", String(localized: "Total time"), F.minutes(c.strength.minutes), primary: true))
            if c.strength.reps > 0 { metrics.append(m("reps", String(localized: "Reps"), (MoreText.number(c.strength.reps), ""))) }
            charts.append(weeks("weeklyVolume", String(localized: "Weekly volume")) { Units.fromKg($0.volumeKg) })
        case "consistency":
            metrics.append(m("streak", String(localized: "Week streak"), (String(localized: "\(Int(p.weekStreak)) weeks"), ""), hero: true, primary: true))
            metrics.append(m("activeDays", String(localized: "Active days"), (MoreText.number(c.activeDays), String(localized: "of \(c.days.count)")), primary: true))
            metrics.append(m("sessions", String(localized: "Sessions"), (MoreText.number(c.sessions), ""), detail: vs(c.sessions, prev?.sessions), primary: true))
            metrics.append(m("time", String(localized: "Total time"), F.minutes(c.minutes), primary: true))
            charts.append(weeks("weeklySessions", String(localized: "Sessions per week")) { $0.sessions })
        default:
            metrics.append(m("sessions", String(localized: "Sessions"), (MoreText.number(c.sessions), ""), detail: vs(c.sessions, prev?.sessions), hero: true, primary: true))
            metrics.append(m("time", String(localized: "Total time"), F.minutes(c.minutes),
                             detail: prev.map { String(localized: "\(F.signed(c.minutes - $0.minutes)) min vs previous") }, primary: true))
            metrics.append(m("activeDays", String(localized: "Active days"), (MoreText.number(c.activeDays), String(localized: "of \(c.days.count)")), primary: true))
            if c.strength.workouts > 0 { metrics.append(m("workouts", String(localized: "Workouts"), (MoreText.number(c.strength.workouts), ""), primary: kind == "multi")) }
            if c.running.runs > 0 { metrics.append(m("distance", String(localized: "Distance"), F.distance(c.running.distanceKm, 1), primary: kind == "multi")) }
            if let s = pct(c.hoops.makes, c.hoops.attempts) {
                metrics.append(m("pct", String(localized: "Shooting"), ("\(Int(s.rounded()))", "%"), detail: "\(Int(c.hoops.makes)) / \(Int(c.hoops.attempts))"))
            } else if c.hoops.sessions > 0 {
                metrics.append(m("hoopsSessions", String(localized: "Hoops sessions"), (MoreText.number(c.hoops.sessions), "")))
            }
            if p.weekStreak > 1 { metrics.append(m("streak", String(localized: "Week streak"), (String(localized: "\(Int(p.weekStreak)) weeks"), ""))) }
            charts.append(dayChart)
            charts.append(weeks("weeklySessions", String(localized: "Sessions per week")) { $0.sessions })
        }

        var rows: [MoreShareCompareRow] = []
        var against: String?
        if let prev {
            func row(_ key: String, _ label: String, _ now: Double, _ before: Double, _ show: (Double) -> String, unit: String = "") {
                let d = now - before
                let same = abs(d) < 0.05
                rows.append(MoreShareCompareRow(key: key, label: label, before: show(before), now: show(now),
                                                delta: same ? String(localized: "Same") : F.signed(d, d.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1) + unit,
                                                trend: same ? 0 : d > 0 ? 1 : -1))
            }
            let n: (Double) -> String = { MoreText.number($0) }
            switch kind {
            case "basketball":
                if let a = pct(c.hoops.makes, c.hoops.attempts), let b = pct(prev.hoops.makes, prev.hoops.attempts) {
                    row("pct", String(localized: "Shooting"), a.rounded(), b.rounded(), { "\(Int($0))%" }, unit: " pts")
                }
                row("makes", String(localized: "Makes"), c.hoops.makes, prev.hoops.makes, n)
                row("sessions", String(localized: "Sessions"), c.hoops.sessions, prev.hoops.sessions, n)
            case "running":
                row("distance", String(localized: "Distance"), (c.running.distanceKm * 10).rounded() / 10, (prev.running.distanceKm * 10).rounded() / 10, { F.joined(F.distance($0, 1)) })
                row("runs", String(localized: "Runs"), c.running.runs, prev.running.runs, n)
            case "strength":
                row("workouts", String(localized: "Workouts"), c.strength.workouts, prev.strength.workouts, n)
                row("sets", String(localized: "Sets"), c.strength.sets, prev.strength.sets, n)
                if c.strength.volumeKg > 0 || prev.strength.volumeKg > 0 {
                    row("volume", String(localized: "Volume"), c.strength.volumeKg.rounded(), prev.strength.volumeKg.rounded(), { F.joined(F.volume($0)) })
                }
            default:
                row("sessions", String(localized: "Sessions"), c.sessions, prev.sessions, n)
                row("activeDays", String(localized: "Active days"), c.activeDays, prev.activeDays, n)
            }
            row("time", String(localized: "Total time"), c.minutes, prev.minutes, { F.joined(F.minutes($0)) }, unit: " min")
            against = String(localized: "vs \(MoreStudioDates.rangeLabel(prev.from, prev.to))")
        }
        let sport = kind == "basketball" ? "basketball" : kind == "running" ? "running" : kind == "strength" ? "strength" : "multi"
        let label = MoreStudioDates.rangeLabel(c.from, c.to)
        return MoreShareActivity(id: "progress:\(kind):\(c.from):\(c.to)", sport: sport, title: progressTitle(kind), subtitle: label, dateLabel: label,
                                 metrics: metrics, charts: charts.filter { !$0.points.isEmpty }, compareAgainst: against, compareRows: rows)
    }

    // Achievements
    static func achievementTitle(_ a: MoreAchievement) -> String {
        let s = a.subject ?? ""
        switch a.code {
        case "strength_pr": return String(localized: "New \(s) record")
        case "strength_improved": return String(localized: "\(s) is getting stronger")
        case "run_pb": return String(localized: "New \(s) best")
        case "run_pace_improved": return String(localized: "Faster \(s.lowercased()) runs")
        case "shooting_best": return String(localized: "Best shooting session")
        case "shooting_milestone": return String(localized: "\(Int(a.value)) career makes")
        case "shooting_improved": return String(localized: "Shooting % is up")
        case "hoops_goal": return String(localized: "Goal reached")
        case "consistency": return String(localized: "\(Int(a.value)) weeks in a row")
        case "monthly_goal": return String(localized: "Monthly goal reached")
        case "best_month": return String(localized: "Biggest month yet")
        default: return a.code
        }
    }

    static func achievement(_ a: MoreAchievement) -> MoreShareActivity {
        var value: (String, String) = (MoreText.number(a.value), "")
        var caption = ""
        var label = achievementTitle(a)
        var before: (String, String)?
        let prev = a.previous ?? 0
        switch a.code {
        case "strength_pr":
            value = prValue(a.unit ?? "MaxWeight", a.value)
            before = prValue(a.unit ?? "MaxWeight", prev)
            caption = String(localized: "Previous best \(F.joined(before ?? ("", "")))")
            label = MoreFriendsFormat.prKind(a.unit ?? "MaxWeight")
        case "strength_improved":
            value = F.weight(a.value)
            before = F.weight(prev)
            caption = String(localized: "Best est. 1RM \(F.joined(value)), up from \(F.joined(F.weight(prev))) the 60 days before")
            label = String(localized: "Est. 1RM")
        case "run_pb":
            value = (Durations.clock(a.value), "")
            before = (Durations.clock(prev), "")
            caption = String(localized: "\(Durations.clock(a.value)) for \(a.subject ?? ""), previous best \(Durations.clock(prev))")
            label = a.subject ?? label
        case "run_pace_improved":
            value = F.pace(a.value)
            before = F.pace(prev)
            caption = String(localized: "Avg \(F.joined(value)) over the last 30 days, from \(F.joined(F.pace(prev)))")
            label = String(localized: "Avg pace")
        case "shooting_best":
            value = (MoreText.number(a.value), "%")
            before = (MoreText.number(prev), "%")
            caption = String(localized: "\(Int(a.makes ?? 0))/\(Int(a.attempts ?? 0)) — previous best \(MoreText.number(prev))% on \(Int(a.previousAttempts ?? 0)) shots")
            label = String(localized: "Shooting")
        case "shooting_milestone":
            caption = String(localized: "Lifetime makes logged in FORMA")
            label = String(localized: "Makes")
        case "shooting_improved":
            value = (MoreText.number(a.value), "%")
            before = (MoreText.number(prev), "%")
            caption = String(localized: "\(MoreText.number(a.value))% on \(Int(a.attempts ?? 0)) shots over 4 weeks, from \(MoreText.number(prev))% on \(Int(a.previousAttempts ?? 0))")
            label = String(localized: "Shooting")
        case "consistency":
            value = ("\(Int(a.value))", "")
            caption = String(localized: "Every week with 3+ training sessions")
            label = String(localized: "Week streak")
        case "monthly_goal":
            value = ("\(Int(a.value))", "")
            caption = String(localized: "\(Int(a.value)) workouts — goal \(Int(prev))")
            label = String(localized: "Workouts")
        case "best_month":
            value = ("\(Int(a.value))", "")
            before = ("\(Int(prev))", "")
            caption = String(localized: "\(Int(a.value)) sessions — previous best \(Int(prev))")
            label = String(localized: "Sessions")
        case "hoops_goal":
            value = (a.subject ?? String(localized: "Hoops goal achieved"), "")
            caption = String(localized: "Hoops goal achieved")
            label = caption
        default: break
        }
        var rows: [MoreShareCompareRow] = []
        if let before, prev > 0 {
            let better = a.code == "run_pb" || a.code == "run_pace_improved" ? a.value < prev : a.value > prev
            rows = [MoreShareCompareRow(key: "value", label: label, before: F.joined(before), now: F.joined(value), delta: "", trend: better ? 1 : 0)]
        }
        let title = achievementTitle(a)
        return MoreShareActivity(id: "achievement:\(a.id)", sport: a.sport, title: (a.subject != nil && a.code != "hoops_goal") ? (a.subject ?? title) : title,
                                 subtitle: MoreSport.name(a.sport), dateLabel: MoreText.longDate(a.date),
                                 metrics: [m("value", label, value, detail: caption, hero: true, primary: true)],
                                 compareAgainst: rows.isEmpty ? nil : caption, compareRows: rows, achievementCaption: caption, isAchievement: true)
    }

    // Nutrition
    private static func foodMetrics(kcal: Double, p: Double, c: Double, f: Double, proteinDetail: String? = nil) -> [MoreShareMetric] {
        [
            m("protein", String(localized: "Protein"), (MoreText.number(p.rounded()), "g"), detail: proteinDetail, hero: true, primary: true),
            m("calories", String(localized: "Calories"), (MoreText.number(kcal.rounded()), "kcal"), primary: true),
            m("carbs", String(localized: "Carbs"), (MoreText.number(c.rounded()), "g"), primary: true),
            m("fat", String(localized: "Fat"), (MoreText.number(f.rounded()), "g")),
        ]
    }

    private static func macroChart(p: Double, c: Double, f: Double) -> MoreShareChart {
        MoreShareChart(key: "macros", label: String(localized: "Macros"), points: [
            MoreSharePoint(label: String(localized: "Protein"), value: p.rounded(), display: "\(Int(p.rounded())) g", highlight: true),
            MoreSharePoint(label: String(localized: "Carbs"), value: c.rounded(), display: "\(Int(c.rounded())) g"),
            MoreSharePoint(label: String(localized: "Fat"), value: f.rounded(), display: "\(Int(f.rounded())) g"),
        ])
    }

    static func meal(_ date: String, _ meal: String, _ day: MoreDiaryDay) -> MoreShareActivity? {
        let entries = day.entries.filter { $0.meal == meal }
        guard !entries.isEmpty else { return nil }
        let kcal = entries.reduce(0) { $0 + $1.calories }, p = entries.reduce(0) { $0 + $1.proteinG }
        let c = entries.reduce(0) { $0 + $1.carbsG }, f = entries.reduce(0) { $0 + $1.fatG }
        let rows: [MoreShareRow] = entries.prefix(8).enumerated().map { i, e in
            let qty = (e.quantityUnit ?? "g") == "g" ? "\(MoreText.number((e.quantity ?? 0).rounded())) g" : "\(Units.trim(e.quantity ?? 0, 2)) \(e.quantityUnit ?? "")"
            return MoreShareRow(key: "item:\(i)", label: e.itemName, value: MoreText.number(e.proteinG.rounded()), unit: "g",
                                detail: "\(qty) · \(MoreText.number(e.calories.rounded())) kcal", ratio: p > 0 ? e.proteinG / p : 0)
        }
        let names = entries.map { $0.itemName.components(separatedBy: " · ").first ?? $0.itemName }
        let subtitle = names.count > 3 ? names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)" : names.joined(separator: ", ")
        var metrics = foodMetrics(kcal: kcal, p: p, c: c, f: f)
        metrics.append(m("items", String(localized: "Items"), (MoreText.number(Double(entries.count)), "")))
        return MoreShareActivity(id: "meal:\(date):\(meal)", sport: "nutrition", title: mealName(meal), subtitle: subtitle, dateLabel: MoreText.longDate(date),
                                 metrics: metrics, charts: [macroChart(p: p, c: c, f: f)], breakdownTitle: String(localized: "Foods"), breakdown: rows)
    }

    static func foodDay(_ day: MoreDiaryDay) -> MoreShareActivity? {
        guard !day.entries.isEmpty else { return nil }
        let goal = (day.targets?.proteinG ?? 0) > 0 ? String(localized: "of \(Int((day.targets?.proteinG ?? 0).rounded())) g target") : nil
        let meals = ["Breakfast", "Lunch", "Dinner", "Snack"].map { meal in (meal, day.entries.filter { $0.meal == meal }) }.filter { !$0.1.isEmpty }
        let rows: [MoreShareRow] = meals.map { meal, e in
            let p = e.reduce(0) { $0 + $1.proteinG }, k = e.reduce(0) { $0 + $1.calories }
            return MoreShareRow(key: "meal:\(meal)", label: mealName(meal), value: MoreText.number(p.rounded()), unit: "g",
                                detail: "\(MoreText.number(k.rounded())) kcal", ratio: day.proteinG > 0 ? p / day.proteinG : 0)
        }
        var charts = [macroChart(p: day.proteinG, c: day.carbsG, f: day.fatG)]
        if meals.count >= 2 {
            charts.append(MoreShareChart(key: "mealProtein", label: String(localized: "Protein by meal"), points: meals.map { meal, e in
                let p = e.reduce(0) { $0 + $1.proteinG }.rounded()
                return MoreSharePoint(label: mealName(meal), value: p, display: "\(Int(p)) g")
            }))
        }
        return MoreShareActivity(id: "food:\(day.date)", sport: "nutrition", title: String(localized: "Today's food"), dateLabel: MoreText.longDate(day.date),
                                 metrics: foodMetrics(kcal: day.calories, p: day.proteinG, c: day.carbsG, f: day.fatG, proteinDetail: goal),
                                 charts: charts, breakdownTitle: String(localized: "Meals"), breakdown: rows)
    }
}
