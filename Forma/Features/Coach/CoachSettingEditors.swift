import SwiftUI

/// Generic editors for the coach settings schema (`GET /api/coach/settings/schema`). Each setting type maps to one
/// control; values are JSON (`JSONValue`) exactly as the API stores them.
enum CoachWeekdays {
    static let all = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    static func title(_ d: String) -> String {
        switch d {
        case "mon": String(localized: "Monday")
        case "tue": String(localized: "Tuesday")
        case "wed": String(localized: "Wednesday")
        case "thu": String(localized: "Thursday")
        case "fri": String(localized: "Friday")
        case "sat": String(localized: "Saturday")
        case "sun": String(localized: "Sunday")
        default: d
        }
    }

    /// Short day label for day strips ("Mon" / "ב׳").
    @MainActor static func short(_ d: String) -> String {
        let he = ["mon": "ב׳", "tue": "ג׳", "wed": "ד׳", "thu": "ה׳", "fri": "ו׳", "sat": "ש׳", "sun": "א׳"]
        return CoachL10n.pick(String(d.prefix(1)).uppercased() + d.dropFirst(), he[d])
    }
}

enum CoachSettingText {
    static let sports = ["basketball", "run", "strength", "ride", "mobility"]
    static let levels = ["beginner", "intermediate", "advanced"]
    static let injuryStatuses = ["active", "recovering", "history"]

    static func level(_ l: String) -> String {
        switch l {
        case "beginner": String(localized: "Beginner")
        case "advanced": String(localized: "Advanced")
        default: String(localized: "Intermediate")
        }
    }

    static func injuryStatus(_ s: String) -> String {
        switch s {
        case "active": String(localized: "Active")
        case "recovering": String(localized: "Recovering")
        default: String(localized: "History")
        }
    }

    /// "HH:mm" ⇄ Date for time pickers.
    static func date(_ hhmm: String?) -> Date {
        let p = (hhmm ?? "07:00").split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 7, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// One setting, rendered from its schema definition.
struct CoachSettingRow: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?
    var error: String? = nil

    private var current: JSONValue? { value ?? def.defaultValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            control
            if let h = def.helpText { Text(h).font(.caption).foregroundStyle(.secondary) }
            if let error { Text(error).font(.caption).foregroundStyle(Theme.urgent) }
        }
    }

    @ViewBuilder private var control: some View {
        switch def.type {
        case "enum" where current?.objectValue != nil:
            // Per-sport choice, e.g. experience = { basketball: "advanced", run: "beginner", ... }.
            NavigationLink { CoachPerSportEnumEditor(def: def, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "enum", "weekday":
            Picker(def.title, selection: Binding(get: { current?.string ?? "" }, set: { value = .string($0) })) {
                if def.type == "weekday" && def.options.isEmpty {
                    ForEach(CoachWeekdays.all, id: \.self) { Text(CoachWeekdays.title($0)).tag($0) }
                } else {
                    ForEach(def.options) { Text($0.title).tag($0.value) }
                }
            }
        case "bool":
            Toggle(def.title, isOn: Binding(get: { current?.boolValue ?? false }, set: { value = .bool($0) }))
        case "int":
            let lo = Int(def.min ?? 0)
            let hi = Int(def.max ?? 100)
            Stepper(value: Binding(get: { current?.intValue ?? lo }, set: { value = .number(Double($0)) }), in: lo...max(lo, hi)) {
                LabeledContent(def.title) { Text(intText(current?.intValue ?? lo)).monospacedDigit() }
            }
        case "text":
            LabeledContent(def.title) {
                TextField(def.title, text: Binding(get: { current?.string ?? "" }, set: { value = .string($0) }))
                    .multilineTextAlignment(.trailing)
            }
        case "time":
            DatePicker(def.title, selection: Binding(get: { CoachSettingText.date(current?.string) }, set: { value = .string(CoachSettingText.hhmm($0)) }),
                       displayedComponents: .hourAndMinute)
        case "multi":
            NavigationLink { CoachMultiEditor(def: def, value: $value) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "order":
            NavigationLink { CoachOrderEditor(def: def, value: $value) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "sportMix":
            NavigationLink { CoachSportMixEditor(title: def.title, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "availability":
            NavigationLink { CoachAvailabilityEditor(title: def.title, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "teamGames":
            NavigationLink { CoachTeamGamesEditor(title: def.title, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "injuries":
            NavigationLink { CoachInjuriesEditor(title: def.title, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "runTargets":
            NavigationLink { CoachRunTargetsEditor(title: def.title, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "strengthSplit":
            NavigationLink { CoachStrengthSplitEditor(def: def, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(summary).lineLimit(1) }
            }
        case "raceTarget", "fitness":
            NavigationLink { CoachObjectFieldsEditor(def: def, value: Binding(get: { current }, set: { value = $0 })) } label: {
                LabeledContent(def.title) { Text(objectSummary).lineLimit(1) }
            }
        default:
            // A setting type this app version doesn't know: show it, read-only.
            LabeledContent(def.title) { Text(current?.displayText ?? "–").lineLimit(2) }
        }
    }

    /// An int setting's value, with its unit where the key has one ("45 min" for the leg session length).
    private func intText(_ n: Int) -> String {
        def.key.hasSuffix("_minutes") ? CoachL10n.pick("\(n) min", "\(n) דק׳") : "\(n)"
    }

    /// "21.1 km · 12 Mar · 1:45:00" for a race; the source for fitness.
    private var objectSummary: String {
        let o = current?.objectValue ?? [:]
        if def.type == "raceTarget" {
            let parts = [o["distanceKm"]?.number.map { "\($0.clean) km" }, o["date"]?.string.map(CoachStyle.day),
                         o["targetSeconds"]?.intValue.map(CoachObjectFieldsEditor.hms)].compactMap { $0 }
            return parts.isEmpty ? CoachL10n.pick("No race", "אין תחרות") : parts.joined(separator: " · ")
        }
        return CoachObjectFieldsEditor.sourceTitle(o["source"]?.string ?? "garmin")
    }

    /// One-line summary for settings edited on their own screen.
    private var summary: String {
        guard let v = current else { return String(localized: "Not set") }
        switch def.type {
        case "multi", "order":
            let items = (v.array ?? []).compactMap(\.string)
            // Empty leg focus means a balanced session, not "nothing".
            if items.isEmpty && def.key == "lower_focus" { return CoachL10n.pick("Balanced", "מאוזן") }
            if items.isEmpty { return String(localized: "None") }
            return items.map { s in def.options.first { $0.value == s }?.title ?? s }.joined(separator: ", ")
        case "sportMix":
            let o = v.objectValue ?? [:]
            let n = o.values.compactMap { $0["sessions"]?.intValue }.reduce(0, +)
            return String(localized: "\(n) sessions a week")
        case "availability":
            let o = v.objectValue ?? [:]
            let days = CoachWeekdays.all.filter { o[$0]?["available"]?.boolValue ?? false }.count
            return String(localized: "\(days) days")
        case "teamGames":
            let n = v.array?.count ?? 0
            return n == 0 ? String(localized: "None") : String(localized: "\(n) a week")
        case "injuries":
            let n = v.array?.count ?? 0
            return n == 0 ? String(localized: "None") : String(localized: "\(n) flagged")
        case "runTargets":
            let list = (v.array ?? []).compactMap(\.objectValue)
            return list.isEmpty ? CoachL10n.pick("None", "אין") : list.map(CoachRunText.targetTitle).joined(separator: ", ")
        case "strengthSplit":
            return CoachRunText.splitSummary(v, options: def.options)
        default:
            return v.displayText
        }
    }
}

// MARK: - Multi + order

struct CoachMultiEditor: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?

    private var selected: [String] { ((value ?? def.defaultValue)?.array ?? []).compactMap(\.string) }

    var body: some View {
        Form {
            ForEach(def.options) { o in
                Button {
                    var s = selected
                    if let i = s.firstIndex(of: o.value) { s.remove(at: i) } else { s.append(o.value) }
                    value = .array(s.map { .string($0) })
                } label: {
                    HStack {
                        Text(o.title).foregroundStyle(.primary)
                        Spacer()
                        if selected.contains(o.value) { Image(systemName: "checkmark").foregroundStyle(CoachStyle.accent) }
                    }
                }
                .accessibilityAddTraits(selected.contains(o.value) ? .isSelected : [])
            }
        }
        .navigationTitle(def.title)
    }
}

/// An ordered subset (e.g. Today cards): reorder the chosen ones, toggle the rest in.
struct CoachOrderEditor: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?

    private var order: [String] { ((value ?? def.defaultValue)?.array ?? []).compactMap(\.string) }

    var body: some View {
        List {
            Section("Shown, in order") {
                ForEach(order, id: \.self) { k in Text(title(k)) }
                    .onMove { from, to in
                        var o = order
                        o.move(fromOffsets: from, toOffset: to)
                        set(o)
                    }
                    .onDelete { offsets in
                        var o = order
                        o.remove(atOffsets: offsets)
                        set(o)
                    }
            }
            let hidden = def.options.filter { !order.contains($0.value) }
            if !hidden.isEmpty {
                Section("Hidden") {
                    ForEach(hidden) { o in
                        Button { set(order + [o.value]) } label: { Label(o.title, systemImage: "plus.circle") }
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(def.title)
    }

    private func title(_ k: String) -> String { def.options.first { $0.value == k }?.title ?? k }
    private func set(_ o: [String]) { value = .array(o.map { .string($0) }) }
}

// MARK: - Sport mix

/// Per sport: sessions a week (0–7) and priority (1–3).
struct CoachSportMixEditor: View {
    let title: String
    @Binding var value: JSONValue?

    var body: some View {
        Form {
            ForEach(CoachSettingText.sports, id: \.self) { sport in
                Section(WorkoutDoc.sportTitle(sport)) {
                    Stepper(value: field(sport, "sessions", default: 0), in: 0...7) {
                        LabeledContent(String(localized: "Sessions a week")) { Text("\(int(sport, "sessions", 0))").monospacedDigit() }
                    }
                    Picker(String(localized: "Priority"), selection: field(sport, "priority", default: 2)) {
                        Text("High").tag(1)
                        Text("Medium").tag(2)
                        Text("Low").tag(3)
                    }
                }
            }
        }
        .navigationTitle(title)
    }

    private func int(_ sport: String, _ key: String, _ d: Int) -> Int { value?[sport]?[key]?.intValue ?? d }

    private func field(_ sport: String, _ key: String, default d: Int) -> Binding<Int> {
        Binding(get: { int(sport, key, d) }, set: { n in
            var o = value?.objectValue ?? [:]
            var s = o[sport]?.objectValue ?? [:]
            s[key] = .number(Double(n))
            if s["sessions"] == nil { s["sessions"] = .number(0) }
            if s["priority"] == nil { s["priority"] = .number(2) }
            o[sport] = .object(s)
            value = .object(o)
        })
    }
}

// MARK: - Availability

/// Per weekday: available, earliest / latest start, max minutes.
struct CoachAvailabilityEditor: View {
    let title: String
    @Binding var value: JSONValue?

    var body: some View {
        Form {
            ForEach(CoachWeekdays.all, id: \.self) { day in
                Section(CoachWeekdays.title(day)) {
                    Toggle(String(localized: "Available"), isOn: Binding(get: { dayValue(day)["available"]?.boolValue ?? false }, set: { set(day, "available", .bool($0)) }))
                    if dayValue(day)["available"]?.boolValue ?? false {
                        DatePicker(String(localized: "Earliest"), selection: Binding(get: { CoachSettingText.date(dayValue(day)["earliest"]?.string ?? "07:00") },
                                                                             set: { set(day, "earliest", .string(CoachSettingText.hhmm($0))) }), displayedComponents: .hourAndMinute)
                        DatePicker(String(localized: "Latest"), selection: Binding(get: { CoachSettingText.date(dayValue(day)["latest"]?.string ?? "21:00") },
                                                                           set: { set(day, "latest", .string(CoachSettingText.hhmm($0))) }), displayedComponents: .hourAndMinute)
                        Stepper(value: Binding(get: { dayValue(day)["maxMinutes"]?.intValue ?? 60 }, set: { set(day, "maxMinutes", .number(Double($0))) }), in: 15...240, step: 15) {
                            LabeledContent(String(localized: "Up to")) { Text(Durations.short(minutes: Double(dayValue(day)["maxMinutes"]?.intValue ?? 60))) }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
    }

    private func dayValue(_ day: String) -> [String: JSONValue] { value?[day]?.objectValue ?? [:] }

    private func set(_ day: String, _ key: String, _ v: JSONValue) {
        var o = value?.objectValue ?? [:]
        var d = o[day]?.objectValue ?? ["available": .bool(false), "earliest": .string("07:00"), "latest": .string("21:00"), "maxMinutes": .number(60)]
        d[key] = v
        o[day] = .object(d)
        value = .object(o)
    }
}

// MARK: - Team games

/// Recurring games: weekday + time + minutes. The planner locks them and keeps the day before easy.
struct CoachTeamGamesEditor: View {
    let title: String
    @Binding var value: JSONValue?

    private var games: [[String: JSONValue]] { (value?.array ?? []).compactMap(\.objectValue) }

    var body: some View {
        Form {
            ForEach(Array(games.enumerated()), id: \.offset) { i, g in
                Section(String(localized: "Game \(i + 1)")) {
                    Picker(String(localized: "Day"), selection: Binding(get: { g["weekday"]?.string ?? "tue" }, set: { update(i, "weekday", .string($0)) })) {
                        ForEach(CoachWeekdays.all, id: \.self) { Text(CoachWeekdays.title($0)).tag($0) }
                    }
                    DatePicker(String(localized: "Start"), selection: Binding(get: { CoachSettingText.date(g["time"]?.string ?? "20:00") }, set: { update(i, "time", .string(CoachSettingText.hhmm($0))) }),
                               displayedComponents: .hourAndMinute)
                    Stepper(value: Binding(get: { g["minutes"]?.intValue ?? 90 }, set: { update(i, "minutes", .number(Double($0))) }), in: 30...180, step: 15) {
                        LabeledContent(String(localized: "Length")) { Text(Durations.short(minutes: Double(g["minutes"]?.intValue ?? 90))) }
                    }
                    Button(role: .destructive) { remove(i) } label: { Label("Remove game", systemImage: "trash") }
                }
            }
            Button { add() } label: { Label("Add a weekly game", systemImage: "plus") }
        }
        .navigationTitle(title)
    }

    private func set(_ list: [[String: JSONValue]]) { value = .array(list.map { .object($0) }) }
    private func update(_ i: Int, _ key: String, _ v: JSONValue) {
        var list = games
        guard list.indices.contains(i) else { return }
        list[i][key] = v
        set(list)
    }
    private func remove(_ i: Int) { var list = games; if list.indices.contains(i) { list.remove(at: i) }; set(list) }
    private func add() { set(games + [["weekday": .string("tue"), "time": .string("20:00"), "minutes": .number(90)]]) }
}

// MARK: - Injuries

struct CoachInjuriesEditor: View {
    let title: String
    @Binding var value: JSONValue?

    private var flags: [[String: JSONValue]] { (value?.array ?? []).compactMap(\.objectValue) }

    var body: some View {
        Form {
            ForEach(Array(flags.enumerated()), id: \.offset) { i, f in
                Section(CoachPainAreas.title(f["area"]?.string ?? "other")) {
                    Picker(String(localized: "Status"), selection: Binding(get: { f["status"]?.string ?? "active" }, set: { update(i, "status", .string($0)) })) {
                        ForEach(CoachSettingText.injuryStatuses, id: \.self) { Text(CoachSettingText.injuryStatus($0)).tag($0) }
                    }
                    Button(role: .destructive) { remove(i) } label: { Label("Remove", systemImage: "trash") }
                }
            }
            Menu {
                ForEach(CoachPainAreas.all.filter { a in !flags.contains { $0["area"]?.string == a } }, id: \.self) { a in
                    Button(CoachPainAreas.title(a)) { set(flags + [["area": .string(a), "status": .string("active")]]) }
                }
            } label: { Label("Add an area", systemImage: "plus") }
        }
        .navigationTitle(title)
    }

    private func set(_ list: [[String: JSONValue]]) { value = .array(list.map { .object($0) }) }
    private func update(_ i: Int, _ key: String, _ v: JSONValue) {
        var list = flags
        guard list.indices.contains(i) else { return }
        list[i][key] = v
        set(list)
    }
    private func remove(_ i: Int) { var list = flags; if list.indices.contains(i) { list.remove(at: i) }; set(list) }
}

// MARK: - Per-sport choice

/// An enum chosen per sport (experience: basketball / run / strength / ride).
struct CoachPerSportEnumEditor: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?

    private var keys: [String] {
        let present = (value?.objectValue ?? def.defaultValue?.objectValue ?? [:]).keys
        let ordered = CoachSettingText.sports.filter { present.contains($0) }
        return ordered + present.filter { !ordered.contains($0) }.sorted()
    }

    var body: some View {
        Form {
            ForEach(keys, id: \.self) { sport in
                Picker(WorkoutDoc.sportTitle(sport), selection: Binding(get: { value?[sport]?.string ?? def.defaultValue?[sport]?.string ?? "intermediate" }, set: { v in
                    var o = value?.objectValue ?? def.defaultValue?.objectValue ?? [:]
                    o[sport] = .string(v)
                    value = .object(o)
                })) {
                    if def.options.isEmpty {
                        ForEach(CoachSettingText.levels, id: \.self) { Text(CoachSettingText.level($0)).tag($0) }
                    } else {
                        ForEach(def.options) { Text($0.title).tag($0.value) }
                    }
                }
            }
        }
        .navigationTitle(def.title)
    }
}

/// Editor for the onboarding v2 object settings: race_target { distanceKm, date, targetSeconds } and
/// current_fitness { source, raceDistanceKm, raceSeconds, weeklyKm, longestRunKm }. The server validates the whole object.
struct CoachObjectFieldsEditor: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?

    private var o: [String: JSONValue] { value?.objectValue ?? [:] }

    var body: some View {
        Form {
            if def.type == "raceTarget" {
                Section {
                    number(CoachL10n.pick("Distance (km)", "מרחק (ק״מ)"), "distanceKm")
                    Toggle(CoachL10n.pick("Race date", "תאריך תחרות"), isOn: Binding(get: { o["date"]?.string != nil }, set: { set("date", $0 ? .string(DateOnly.string(Date().addingTimeInterval(84 * 86_400))) : .null) }))
                    if let d = o["date"]?.string {
                        DatePicker(CoachL10n.pick("Date", "תאריך"), selection: Binding(get: { DateOnly.parse(d) ?? Date() }, set: { set("date", .string(DateOnly.string($0))) }), in: Date()..., displayedComponents: .date)
                    }
                    LabeledContent(CoachL10n.pick("Target time", "זמן יעד")) {
                        TextField("0:45:00", text: $targetText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .environment(\.layoutDirection, .leftToRight)
                            .onSubmit { commitTarget() }
                            .onChange(of: targetText) { _, _ in commitTarget() }
                    }
                }
                Section { Button(CoachL10n.pick("Clear race", "ניקוי התחרות"), role: .destructive) { value = .object(["distanceKm": .null, "date": .null, "targetSeconds": .null]) } }
            } else {
                Section {
                    Picker(CoachL10n.pick("Based on", "לפי"), selection: Binding(get: { o["source"]?.string ?? "garmin" }, set: { set("source", .string($0)) })) {
                        ForEach(["garmin", "race", "weekly", "none"], id: \.self) { Text(Self.sourceTitle($0)).tag($0) }
                    }
                    if o["source"]?.string == "race" {
                        number(CoachL10n.pick("Race distance (km)", "מרחק תחרות (ק״מ)"), "raceDistanceKm")
                        number(CoachL10n.pick("Race time (seconds)", "זמן תחרות (שניות)"), "raceSeconds")
                        if let s = o["raceSeconds"]?.intValue, s > 0 {
                            LabeledContent(CoachL10n.pick("Time", "זמן"), value: Self.hms(s)).monospacedDigit()
                        }
                    }
                    number(CoachL10n.pick("Weekly km", "ק״מ בשבוע"), "weeklyKm")
                    number(CoachL10n.pick("Longest run (km)", "ריצה ארוכה (ק״מ)"), "longestRunKm")
                }
            }
        }
        .navigationTitle(def.title)
        .onAppear { targetText = o["targetSeconds"]?.intValue.map(Self.hms) ?? "" }
    }

    @State private var targetText = ""

    /// "1:45:00" / "45:00" → seconds; empty clears the target. Anything unparseable is left alone until it parses.
    private func commitTarget() {
        let raw = targetText.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { if o["targetSeconds"]?.intValue != nil { set("targetSeconds", .null) }; return }
        let parts = raw.split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return }
        let secs = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        if secs > 0, secs != o["targetSeconds"]?.intValue { set("targetSeconds", .number(Double(secs))) }
    }

    static func hms(_ s: Int) -> String { String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }

    @MainActor static func sourceTitle(_ s: String) -> String {
        switch s {
        case "race": CoachL10n.pick("A recent race or time trial", "תחרות או מבחן זמן אחרון")
        case "weekly": CoachL10n.pick("Tell you my weekly distance", "להגיד את הנפח השבועי")
        case "none": CoachL10n.pick("I'm starting from zero", "מתחיל מאפס")
        default: CoachL10n.pick("Estimate from my Garmin", "הערכה מה-Garmin שלי")
        }
    }

    private func set(_ key: String, _ v: JSONValue) {

        var next = o
        next[key] = v
        value = .object(next)
    }

    private func number(_ label: String, _ key: String) -> some View {
        LabeledContent(label) {
            TextField(label, value: Binding(get: { o[key]?.number ?? 0 }, set: { set(key, $0 == 0 ? .null : .number($0)) }), format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Running targets + strength split (planner-performance settings)

/// Copy and formatting shared by the run-target / strength-split editors, onboarding and the plan preview.
enum CoachRunText {
    /// The workouts an athlete can prefer (`run_workouts` options).
    static let workouts = ["norwegian_4x4", "threshold", "tempo", "vo2_intervals", "hills"]
    /// `strength_split.split` values.
    static let splits = ["auto", "upper_lower", "full_body", "ppl"]
    static let maxTargets = 5

    /// The quick-add target: 5 km in 19:59.
    static let fiveKSub20: JSONValue = .object(["distanceKm": .number(5), "targetSeconds": .number(1199), "date": .null])

    /// "19:59" / "1:45:00".
    static func duration(_ s: Int) -> String {
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Seconds per km → "4:00" (per mile when imperial).
    static func pace(_ secPerKm: Double, imperial: Bool = false) -> String {
        let s = Int((imperial ? secPerKm * 1.609344 : secPerKm).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 2:30–20:00 per km, the server's sanity range for a target.
    static func paceOk(seconds: Int, km: Double) -> Bool {
        km > 0 && Double(seconds) / km >= 150 && Double(seconds) / km <= 1200
    }

    /// A target the server will accept: distance 1–100 km, a realistic time, no date in the past.
    static func targetOk(_ t: [String: JSONValue], today: String) -> Bool {
        guard let km = t["distanceKm"]?.number, km >= 1, km <= 100,
              let s = t["targetSeconds"]?.intValue, s > 0, paceOk(seconds: s, km: km) else { return false }
        if let d = t["date"]?.string, d < today { return false }
        return true
    }

    /// "5 km · 19:59" (plus the date when there is one).
    @MainActor static func targetTitle(_ t: [String: JSONValue]) -> String {
        let parts = [t["distanceKm"]?.number.map { CoachL10n.pick("\($0.clean) km", "\($0.clean) ק״מ") },
                     t["targetSeconds"]?.intValue.map(duration),
                     t["date"]?.string.map(CoachStyle.day)].compactMap { $0 }
        return parts.isEmpty ? CoachL10n.pick("Target", "יעד") : parts.joined(separator: " · ")
    }

    @MainActor static func workout(_ k: String) -> String {
        switch k {
        case "norwegian_4x4": CoachL10n.pick("Norwegian 4x4", "נורווגי 4x4")
        case "threshold": CoachL10n.pick("Threshold intervals", "אינטרוולים בסף")
        case "sub_threshold": CoachL10n.pick("Sub-threshold", "מתחת לסף")
        case "tempo": CoachL10n.pick("Tempo run", "ריצת טמפו")
        case "vo2_intervals": CoachL10n.pick("VO2max intervals", "אינטרוולים VO2max")
        case "hills": CoachL10n.pick("Hills", "עליות")
        case "strides": CoachL10n.pick("Strides", "סטריידים")
        case "5k_specific": CoachL10n.pick("5K-specific", "ספציפי ל-5 ק״מ")
        case "hm_specific": CoachL10n.pick("Half-marathon-specific", "ספציפי לחצי מרתון")
        case "progression": CoachL10n.pick("Progression run", "ריצה מתגברת")
        default: k.replacingOccurrences(of: "_", with: " ")
        }
    }

    @MainActor static func split(_ k: String) -> String {
        switch k {
        case "upper_lower": CoachL10n.pick("Upper / lower", "עליון-תחתון")
        case "full_body": CoachL10n.pick("Full body", "כל הגוף")
        case "ppl": CoachL10n.pick("Push / pull / legs", "דחיפה-משיכה-רגליים")
        default: CoachL10n.pick("Automatic", "אוטומטי")
        }
    }

    /// "Upper / lower · 2 + 2" or the split's name.
    @MainActor static func splitSummary(_ v: JSONValue, options: [CoachSettingOption]) -> String {
        let split = v["split"]?.string ?? "auto"
        let name = options.first { $0.value == split }?.title ?? Self.split(split)
        guard split == "upper_lower" else { return name }
        let lower = v["lower"]?.intValue ?? 0
        let flex: Bool = { if case .bool(false) = v["lowerFlex"] { return false }; return true }()
        return "\(name) · \(v["upper"]?.intValue ?? 0) + \(flex && lower >= 2 ? "1–\(lower)" : "\(lower)")"
    }
}

/// h:m:s wheels for a target time (nil = no time).
struct CoachTimeWheels: View {
    @Binding var seconds: Int?
    var body: some View {
        let s = seconds ?? 0
        HStack(spacing: 0) {
            wheel(0...9, s / 3600, CoachL10n.pick("h", "ש׳")) { seconds = nz($0 * 3600 + (s % 3600)) }
            wheel(0...59, (s % 3600) / 60, CoachL10n.pick("min", "דק׳")) { seconds = nz((s / 3600) * 3600 + $0 * 60 + s % 60) }
            wheel(0...59, s % 60, CoachL10n.pick("sec", "שנ׳")) { seconds = nz(s - s % 60 + $0) }
        }
        .frame(height: 130)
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

/// `run_targets`: up to 5 extra goals, each { distanceKm, targetSeconds, date | null }. The server validates the list.
struct CoachRunTargetsEditor: View {
    let title: String
    @Binding var value: JSONValue?

    private var targets: [[String: JSONValue]] { (value?.array ?? []).compactMap(\.objectValue) }
    private var today: Date { DateOnly.parse(DateOnly.today) ?? Date() }
    private var latest: Date { Calendar.current.date(byAdding: .year, value: 2, to: today) ?? today }

    var body: some View {
        Form {
            if targets.isEmpty {
                Section {
                    Text(CoachL10n.pick("No extra targets. Add one, e.g. 5 km under 20 minutes, and the coach aims your paces at it.",
                                        "אין יעדים נוספים. אפשר להוסיף, למשל 5 ק״מ מתחת ל-20 דקות, והמאמן יכוון אליו את הקצבים."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(Array(targets.enumerated()), id: \.offset) { i, t in
                Section(CoachL10n.pick("Target \(i + 1)", "יעד \(i + 1)")) {
                    LabeledContent(CoachL10n.pick("Distance (km)", "מרחק (ק״מ)")) {
                        TextField("5", value: Binding<Double?>(get: { t["distanceKm"]?.number }, set: { v in
                            update(i, "distanceKm", v.map { .number(min(100, max(1, $0))) } ?? .null)
                        }), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    CoachTimeWheels(seconds: Binding(get: { t["targetSeconds"]?.intValue }, set: { update(i, "targetSeconds", $0.map { .number(Double($0)) } ?? .null) }))
                    if let s = t["targetSeconds"]?.intValue, let km = t["distanceKm"]?.number, km > 0 {
                        LabeledContent(CoachL10n.pick("Pace", "קצב")) {
                            Text("\(CoachRunText.pace(Double(s) / km)) \(CoachL10n.pick("/km", "לק״מ"))").monospacedDigit()
                        }
                    }
                    Toggle(CoachL10n.pick("By a date", "עד תאריך"), isOn: Binding(get: { t["date"]?.string != nil }, set: { on in
                        let d = Calendar.current.date(byAdding: .day, value: 84, to: today) ?? today
                        update(i, "date", on ? .string(DateOnly.string(d)) : .null)
                    }))
                    if let d = t["date"]?.string {
                        DatePicker(CoachL10n.pick("Date", "תאריך"), selection: Binding(get: { DateOnly.parse(d) ?? today }, set: { update(i, "date", .string(DateOnly.string($0))) }),
                                   in: today...latest, displayedComponents: .date)
                    }
                    if !CoachRunText.targetOk(t, today: DateOnly.today) {
                        Text(CoachL10n.pick("Needs a distance (1–100 km) and a realistic time (2:30–20:00 per km).", "צריך מרחק (1–100 ק״מ) וזמן הגיוני (2:30–20:00 לק״מ)."))
                            .font(.caption).foregroundStyle(Theme.urgent)
                    }
                    Button(role: .destructive) { remove(i) } label: { Label(CoachL10n.pick("Remove target", "הסרת היעד"), systemImage: "trash") }
                }
            }
            if targets.count < CoachRunText.maxTargets {
                Section {
                    Button { set(targets + [["distanceKm": .number(10), "targetSeconds": .number(3000), "date": .null]]) } label: {
                        Label(CoachL10n.pick("Add a target", "הוספת יעד"), systemImage: "plus")
                    }
                    Button { if let o = CoachRunText.fiveKSub20.objectValue { set(targets + [o]) } } label: {
                        Label(CoachL10n.pick("5 km sub-20", "5 ק״מ מתחת ל-20 דק׳"), systemImage: "bolt.fill")
                    }
                }
            }
        }
        .navigationTitle(title)
    }

    private func set(_ list: [[String: JSONValue]]) { value = .array(list.map { .object($0) }) }
    private func update(_ i: Int, _ key: String, _ v: JSONValue) {
        var list = targets
        guard list.indices.contains(i) else { return }
        list[i][key] = v
        set(list)
    }
    private func remove(_ i: Int) { var list = targets; if list.indices.contains(i) { list.remove(at: i) }; set(list) }
}

/// `strength_split`: { split, upper, lower }. Upper/lower counts apply to the upper/lower split only; then strength sessions
/// per week = upper + lower (Settings → Coach keeps `sport_mix.strength.sessions` in step when this is saved).
struct CoachStrengthSplitEditor: View {
    let def: CoachSettingDef
    @Binding var value: JSONValue?

    private var o: [String: JSONValue] {
        let base = def.defaultValue?.objectValue ?? ["split": .string("auto"), "upper": .number(2), "lower": .number(2)]
        return base.merging(value?.objectValue ?? [:]) { _, new in new }
    }
    private var split: String { o["split"]?.string ?? "auto" }
    private var upper: Int { o["upper"]?.intValue ?? 2 }
    private var lower: Int { o["lower"]?.intValue ?? 2 }
    /// Legs "1–2, coach decides" (default): the coach keeps 1 leg session when running and basketball already load the legs.
    private var lowerFlex: Bool { if case .bool(false) = o["lowerFlex"] { return false }; return true }
    private var choices: [(value: String, title: String)] {
        def.options.isEmpty ? CoachRunText.splits.map { (value: $0, title: CoachRunText.split($0)) } : def.options.map { (value: $0.value, title: $0.title) }
    }

    var body: some View {
        Form {
            Section {
                Picker(def.title, selection: Binding(get: { split }, set: { set("split", .string($0)) })) {
                    ForEach(choices, id: \.0) { Text($0.title).tag($0.value) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if split == "upper_lower" {
                Section {
                    Stepper(value: Binding(get: { upper }, set: { set("upper", .number(Double($0))) }), in: (lower == 0 ? 1 : 0)...4) {
                        LabeledContent(CoachL10n.pick("Upper sessions", "אימוני פלג גוף עליון")) { Text("\(upper)").monospacedDigit() }
                    }
                    Stepper(value: Binding(get: { lower }, set: { set("lower", .number(Double($0))) }), in: (upper == 0 ? 1 : 0)...4) {
                        LabeledContent(CoachL10n.pick("Lower sessions", "אימוני רגליים")) { Text("\(lower)").monospacedDigit() }
                    }
                } footer: {
                    Text(lowerFlex && lower >= 2
                         ? CoachL10n.pick("\(upper) upper + \(lower) legs a week (legs may drop to 1). Saving also updates your sports mix.",
                                          "\(upper) עליון + \(lower) רגליים בשבוע (רגליים יכולות לרדת ל-1). השמירה מעדכנת גם את תמהיל הענפים.")
                         : CoachL10n.pick("\(upper + lower) strength sessions a week. Saving also updates your sports mix.",
                                          "\(upper + lower) אימוני כוח בשבוע. השמירה מעדכנת גם את תמהיל הענפים."))
                }
            }
            if split == "upper_lower" || split == "auto" {
                Section {
                    Toggle(CoachL10n.pick("Legs: 1–2, coach decides", "רגליים: 1–2, המאמן מחליט"),
                           isOn: Binding(get: { lowerFlex }, set: { set("lowerFlex", .bool($0)) }))
                } footer: {
                    Text(CoachL10n.pick("Keeps 1 leg session when running and basketball already load your legs. Turn off for a fixed number.",
                                        "נשאר אימון רגליים אחד כשהריצה והכדורסל כבר מעמיסים על הרגליים. כבו למספר קבוע."))
                }
            }
        }
        .navigationTitle(def.title)
    }

    private func set(_ key: String, _ v: JSONValue) {
        var next = o
        next[key] = v
        value = .object(next)
    }
}
