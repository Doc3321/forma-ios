import SwiftUI
import UIKit

// Log a shooting session by hand (web: /hoops/log), team practice / pickup game (/hoops/practice),
// athlete profile (/hoops/profile) and workout import (/hoops/import).

// MARK: - Parsing typed batches ("8/10, 5/10")

enum HoopsShotParser {
    struct Batch: Hashable { let makes: Int; let attempts: Int }

    /// Each batch needs 1–200 attempts and no more makes than attempts; 0/8 is a real set.
    static func parse(_ text: String) -> (sets: [Batch], errors: [String]) {
        var sets: [Batch] = []
        var errors: [String] = []
        let tokens = text.components(separatedBy: CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)).filter { !$0.isEmpty }
        for token in tokens {
            guard let sep = token.firstIndex(where: { $0 == "/" || $0 == "\\" || $0 == "-" }),
                  let makes = Int(token[..<sep]), let attempts = Int(token[token.index(after: sep)...]),
                  token[..<sep].count <= 3, token[token.index(after: sep)...].count <= 3 else {
                errors.append(token)
                continue
            }
            if attempts < 1 || attempts > 200 || makes > attempts || makes < 0 { errors.append(token) } else { sets.append(Batch(makes: makes, attempts: attempts)) }
        }
        return (sets, errors)
    }

    /// "Form Shooting: 8/10, 5/10" — one drill per line, its batches after a colon (or after the name).
    static func lines(_ text: String) -> [(name: String, sets: [Batch], errors: [String])] {
        text.components(separatedBy: .newlines).map { $0.trimmed }.filter { !$0.isEmpty }.map { line -> (name: String, sets: [Batch], errors: [String]) in
            let name: String
            let rest: String
            if let colon = line.firstIndex(of: ":") {
                name = String(line[..<colon]); rest = String(line[line.index(after: colon)...])
            } else if let r = line.range(of: #"\d+\s*/\s*\d+"#, options: .regularExpression) {
                name = String(line[..<r.lowerBound]); rest = String(line[r.lowerBound...])
            } else {
                name = line; rest = ""
            }
            let cleaned = name.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "-–—")).trimmed
            let p = parse(rest.replacingOccurrences(of: " / ", with: "/"))
            return (cleaned, p.sets, p.errors)
        }
    }
}

// MARK: - Log by hand

private struct HoopsLogRow: Identifiable, Hashable {
    var id = clientId()
    var drillId: String?
    var name = ""
    var zone: String?
    var text = ""
}

/// A session written down afterwards: batches per drill as makes/attempts, totals by type and spot as you type.
/// Saved on the phone first, like a live session.
struct HoopsLogView: View {
    @State private var library = HoopsLibrary.shared
    @State private var store = HoopsSessionStore.shared
    @State private var date = Date()
    @State private var minutes: Int?
    @State private var rows: [HoopsLogRow] = [HoopsLogRow()]
    @State private var paste = ""
    @State private var context: String?
    @State private var contextNote = ""
    @State private var rpe: Int?
    @State private var fatigue: Int?
    @State private var legFatigue: Int?
    @State private var notes = ""
    @State private var route: HoopsSessionRoute?

    private var drills: [HoopsDrill] { (library.drills ?? []).filter { $0.measure == "Shots" } }
    private func drill(_ row: HoopsLogRow) -> HoopsDrill? { drills.first { $0.id == row.drillId } }

    private var valid: [(row: HoopsLogRow, sets: [HoopsShotParser.Batch])] {
        rows.compactMap { r -> (row: HoopsLogRow, sets: [HoopsShotParser.Batch])? in
            let p = HoopsShotParser.parse(r.text)
            return !p.sets.isEmpty && (r.drillId != nil || !r.name.trimmed.isEmpty) ? (r, p.sets) : nil
        }
    }

    var body: some View {
        let ok = valid
        let makes = ok.reduce(0) { $0 + $1.sets.reduce(0) { $0 + $1.makes } }
        let attempts = ok.reduce(0) { $0 + $1.sets.reduce(0) { $0 + $1.attempts } }
        Form {
            Section("When") {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                HStack {
                    Text("Duration (min)")
                    Spacer()
                    TextField("30", value: $minutes, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 80)
                }
            }

            ForEach($rows) { $row in
                Section {
                    Picker("Drill", selection: $row.drillId) {
                        Text("Choose a drill").tag(String?.none)
                        ForEach(drills) { d in Text(d.name).tag(String?.some(d.id)) }
                    }
                    if row.drillId == nil {
                        TextField("or type a name", text: $row.name)
                    }
                    TextField("8/10, 5/10", text: $row.text)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                    Picker("Spot", selection: $row.zone) {
                        Text("Not set").tag(String?.none)
                        ForEach(HoopsConst.zones, id: \.self) { Text(HoopsText.zone($0)).tag(String?.some($0)) }
                    }
                    let p = HoopsShotParser.parse(row.text)
                    if !p.errors.isEmpty {
                        Text(HoopsText.fmt(String(localized: "Couldn't read: {tokens}"), ["tokens": p.errors.joined(separator: ", ")])).font(.footnote).foregroundStyle(Theme.urgent)
                    } else if !p.sets.isEmpty {
                        let m = p.sets.reduce(0) { $0 + $1.makes }
                        let a = p.sets.reduce(0) { $0 + $1.attempts }
                        Text("\(m)/\(a) · \(HoopsText.pct(m, a))").font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                } header: {
                    HStack {
                        Text(HoopsText.fmt(String(localized: "Drill {n}"), ["n": "\((rows.firstIndex { $0.id == row.id } ?? 0) + 1)"]))
                        Spacer()
                        Button { removeRow(row.id) } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Remove")
                    }
                }
            }

            Section {
                Button { rows.append(HoopsLogRow()) } label: { Label("Add drill", systemImage: "plus") }
                DisclosureGroup("Paste lines instead") {
                    TextField("One drill per line, e.g. “Form shooting: 8/10, 5/10”", text: $paste, axis: .vertical).lineLimit(3...8)
                    Button("Read lines") { readLines() }.disabled(paste.trimmed.isEmpty)
                }
            }

            if attempts > 0 {
                Section("Total so far") {
                    HoopsPct(makes: makes, attempts: attempts, big: true)
                    ForEach(breakdown(ok), id: \.key) { b in HoopsBarRow(label: b.label, makes: b.makes, attempts: b.attempts) }
                }
            }

            Section {
                DisclosureGroup("How it felt") {
                    HoopsFlow(spacing: 6) {
                        ForEach(HoopsConst.contexts, id: \.self) { c in HoopsChip(title: HoopsText.context(c), isOn: context == c) { context = context == c ? nil : c } }
                    }
                    .padding(.vertical, 4)
                    if context == "Custom" { TextField("Describe it", text: $contextNote) }
                    HoopsTapScale(label: "How hard was it? (session RPE)", count: 10, value: $rpe, hint: "1 = very easy · 10 = maximal effort")
                    HoopsTapScale(label: "Fatigue", count: 5, value: $fatigue, hint: "1 = fresh · 5 = exhausted")
                    HoopsTapScale(label: "Leg fatigue", count: 5, value: $legFatigue, hint: "1 = fresh legs · 5 = very heavy")
                    TextField("How did it feel? What worked?", text: $notes, axis: .vertical).lineLimit(3...8)
                }
            }
        }
        .navigationTitle("Log a shooting session")
        .navigationBarTitleDisplayMode(.inline)
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            Button { save() } label: {
                Label(attempts > 0 ? "Save session · \(makes)/\(attempts)" : "Save session", systemImage: "square.and.arrow.down")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.hoops)
            .disabled(ok.isEmpty)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .hoopsSessionDestination($route)
        .task { if library.drills == nil { await library.load() } }
    }

    private struct Line { let key: String; let label: String; let makes: Int; let attempts: Int }

    private func breakdown(_ ok: [(row: HoopsLogRow, sets: [HoopsShotParser.Batch])]) -> [Line] {
        var cat: [String: (Int, Int)] = [:]
        var zones: [String: (Int, Int)] = [:]
        for x in ok {
            let m = x.sets.reduce(0) { $0 + $1.makes }
            let a = x.sets.reduce(0) { $0 + $1.attempts }
            if let c = drill(x.row)?.category { let v = cat[c] ?? (0, 0); cat[c] = (v.0 + m, v.1 + a) }
            if let z = x.row.zone ?? drill(x.row)?.zone { let v = zones[z] ?? (0, 0); zones[z] = (v.0 + m, v.1 + a) }
        }
        return cat.sorted { $0.key < $1.key }.map { Line(key: "c\($0.key)", label: HoopsText.category($0.key), makes: $0.value.0, attempts: $0.value.1) }
            + zones.sorted { $0.key < $1.key }.map { Line(key: "z\($0.key)", label: HoopsText.zone($0.key), makes: $0.value.0, attempts: $0.value.1) }
    }

    private func removeRow(_ id: String) {
        rows.removeAll { $0.id == id }
        if rows.isEmpty { rows = [HoopsLogRow()] }
    }

    private func readLines() {
        let lines = HoopsShotParser.lines(paste)
        guard !lines.isEmpty else { return }
        let fresh: [HoopsLogRow] = lines.map { line in
            let n = line.name.lowercased()
            let match = n.isEmpty ? nil : (drills.first { $0.name.lowercased() == n } ?? drills.first { $0.name.lowercased().contains(n) || n.contains($0.name.lowercased()) })
            let text = line.sets.map { "\($0.makes)/\($0.attempts)" }.joined(separator: ", ") + (line.errors.isEmpty ? "" : " " + line.errors.joined(separator: " "))
            return HoopsLogRow(drillId: match?.id, name: match == nil ? line.name : "", zone: nil, text: text)
        }
        rows = rows.filter { !$0.text.trimmed.isEmpty || $0.drillId != nil || !$0.name.trimmed.isEmpty } + fresh
        paste = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func save() {
        let ok = valid
        guard !ok.isEmpty else { Toaster.shared.show(String(localized: "Add at least one drill with a set."), error: true); return }
        let now = HoopsStamp.next()
        let duration = max(0, min(600, minutes ?? 0))
        // Logged after the fact: placed on its day, at noon, with the minutes given.
        let day = DateOnly.string(date)
        let start = DateOnly.parse(day) ?? date
        let end = start.addingTimeInterval(Double(duration) * 60)
        var items: [HoopsSessionItem] = []
        var sets: [HoopsShootingSet] = []
        for (position, x) in ok.enumerated() {
            let d = drill(x.row)
            let item = HoopsSessionItem(
                id: clientId(), drillId: d?.id, position: position, name: d?.name ?? String(x.row.name.trimmed.prefix(120)), measure: "Shots",
                category: d?.category, zone: x.row.zone ?? d?.zone, setZones: [], plannedSets: x.sets.count,
                target: min(100, x.sets.map(\.attempts).max() ?? 10), seconds: nil, restSeconds: nil, instructions: nil, cues: nil, notes: nil,
                completedSets: 0, done: true, clientUpdatedAt: now, makesTarget: nil, extraSets: 0, skipped: false, intent: "Shooting")
            items.append(item)
            for (n, s) in x.sets.enumerated() {
                sets.append(HoopsShootingSet(id: clientId(), itemId: item.id, setNumber: n + 1, zone: item.zone, category: item.category,
                                             attempts: s.attempts, makes: s.makes, recordedAt: HoopsStamp.iso(end), clientUpdatedAt: now, isExtra: false, side: nil))
            }
        }
        let doc = HoopsSessionDoc(
            id: clientId(), planSlotId: nil, scheduleEntryId: nil, gameFormat: nil, plannedFor: nil, localDate: day, kind: "Shooting",
            title: String(localized: "Log a shooting session"), templateId: nil, isAssessment: false, status: "Completed",
            startedAt: HoopsStamp.iso(start), completedAt: HoopsStamp.iso(end), pausedAt: nil, pausedSeconds: 0, plannedMinutes: nil,
            actualMinutes: duration > 0 ? duration : nil, rpe: rpe, fatigue: fatigue, attended: nil, focus: nil,
            notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(4000)), coachFeedback: nil, avgHeartRate: nil, maxHeartRate: nil,
            clientUpdatedAt: now, items: items, sets: sets, legFatigue: legFatigue, context: context,
            contextNote: context == nil || contextNote.trimmed.isEmpty ? nil : String(contextNote.trimmed.prefix(200)), intent: "Shooting", readiness: nil)
        store.create(doc)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toaster.shared.show(String(localized: "Session saved"))
        if duration > 0 {
            Task { await HealthSync.shared.saveWorkout(.basketball, start: start, end: end) }
        }
        route = HoopsSessionRoute(id: doc.id)
    }
}

// MARK: - Team practice / pickup game

/// A practice or game logged as a whole: no shot tracking. Also edits a logged one, or fills in a planned day.
struct HoopsPracticeView: View {
    let prefill: HoopsPracticePrefill
    @Environment(\.dismiss) private var dismiss
    @State private var store = HoopsSessionStore.shared
    @State private var existing: HoopsSessionDoc?
    @State private var ready = false
    @State private var recent = Resource<[HoopsSessionSummary]>("")
    @State private var route: HoopsSessionRoute?

    @State private var date = Date()
    @State private var title = ""
    @State private var minutes = 120
    @State private var attended = true
    @State private var rpe: Int?
    @State private var fatigue: Int?
    @State private var focus = ""
    @State private var notes = ""
    @State private var coach = ""
    @State private var avgHr: Int?
    @State private var maxHr: Int?
    @State private var format = "5v5"
    // Game box score (core), only for games that were played.
    @State private var pts: Int?
    @State private var reb: Int?
    @State private var ast: Int?
    @State private var gameMin: Int?
    @State private var fgm: Int?
    @State private var fga: Int?

    private var game: Bool { (existing?.kind ?? prefill.kind) == "Game" }
    private var durations: [Int] { game ? [45, 60, 75, 90, 120] : [60, 90, 105, 120, 150] }
    /// "Pickup game · 4v4" unless the user named it.
    private var gameTitle: String {
        title.trimmed.isEmpty ? ([String(localized: "Pickup game"), format == "custom" ? nil : format] as [String?]).compactMap { $0 }.joined(separator: " · ") : title.trimmed
    }

    var body: some View {
        Group {
            if ready { form } else { ProgressView() }
        }
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await setup() }
    }

    private var navTitle: String {
        let editing = existing?.status == "Completed" || existing?.status == "Skipped"
        if game { return editing ? String(localized: "Edit game") : String(localized: "Log a game") }
        return editing ? String(localized: "Edit practice") : String(localized: "Team practice")
    }

    private var form: some View {
        Form {
            Section {
                Text(game ? "Pickup or small-sided game: how it went." : "Quick log after practice. No shot tracking needed.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Details") {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                TextField(game ? gameTitle : String(localized: "Team practice"), text: $title)
                Toggle(game ? "The game happened" : "I attended", isOn: $attended)
                if !attended {
                    Text(game ? "Saved as not played." : "Saved as missed. Add a note about why if you like.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if attended {
                Section("Effort") {
                    if game {
                        Picker("Format", selection: $format) {
                            ForEach(HoopsConst.gameFormats, id: \.self) { f in Text(f == "custom" ? String(localized: "Custom") : f).tag(f) }
                        }
                        .pickerStyle(.segmented)
                    }
                    HoopsFlow(spacing: 6) {
                        ForEach(durations, id: \.self) { m in HoopsChip(title: "\(m) \(String(localized: "min"))", isOn: minutes == m) { minutes = m } }
                    }
                    .padding(.vertical, 4)
                    Stepper(value: $minutes, in: 1...600, step: 5) { LabeledContent("Duration", value: "\(minutes) \(String(localized: "min"))") }
                    HoopsTapScale(label: "How hard was it? (session RPE)", count: 10, value: $rpe, hint: "1 = very easy · 10 = maximal effort")
                    HoopsTapScale(label: "Fatigue", count: 5, value: $fatigue, hint: "1 = fresh · 5 = exhausted")
                }
            }
            if game && attended {
                Section {
                    statRow("Points", $pts, 300)
                    statRow("Rebounds", $reb, 100)
                    statRow("Assists", $ast, 100)
                    statRow("Minutes played", $gameMin, 240)
                    statRow("FG made", $fgm, 200)
                    statRow("FG attempted", $fga, 300)
                } header: { Text("Game stats") } footer: { Text(fgFooter) }
            }
            Section("Notes and more") {
                if attended {
                    TextField(game ? "Development goal (e.g. attack closeouts with my left hand)" : "Practice focus (e.g. half-court defense, press break)", text: $focus)
                }
                TextField("My observations", text: $notes, axis: .vertical).lineLimit(3...8)
                if !game { TextField("Coach feedback", text: $coach, axis: .vertical).lineLimit(2...6) }
            }
            if attended {
                Section {
                    HStack {
                        Text("Average bpm")
                        Spacer()
                        TextField("–", value: $avgHr, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70)
                    }
                    HStack {
                        Text("Max bpm")
                        Spacer()
                        TextField("–", value: $maxHr, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70)
                    }
                } header: { Text("Heart rate (optional)") } footer: { Text("Type it from your watch if you wear one. Nothing here is required.") }
            }
            Section {
                Button { save() } label: {
                    Text(game ? "Save game" : "Save practice").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.hoops)
                .listRowBackground(Color.clear)
            }
            if let list = recent.value, !list.isEmpty {
                Section(game ? "Recent games" : "Recent practices") {
                    ForEach(list.prefix(8)) { s in
                        Button { route = HoopsSessionRoute(id: s.id) } label: {
                            HStack {
                                HoopsKindIcon(kind: s.kind, size: 30)
                                VStack(alignment: .leading) {
                                    Text(s.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Text(HoopsDay.short(s.localDate)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(s.status == "Skipped" ? String(localized: "Missed")
                                     : ([s.actualMinutes.map { "\($0) \(String(localized: "min"))" }, s.rpe.map { "RPE \($0)" }] as [String?]).compactMap { $0 }.joined(separator: " · "))
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .hoopsSessionDestination($route)
    }

    private func setup() async {
        if !ready {
            date = prefill.date.flatMap { HoopsDay.date($0) } ?? Date()
            title = prefill.title ?? (prefill.kind == "Game" ? "" : String(localized: "Team practice"))
            minutes = prefill.minutes ?? (prefill.kind == "Game" ? 90 : 120)
            focus = prefill.goal ?? ""
            notes = prefill.notes ?? ""
            format = prefill.format ?? "5v5"
            if let sid = prefill.session {
                var doc = store.record(sid)?.doc
                if doc == nil, let server = try? await API.shared.get("/api/hoops/sessions/\(sid)", as: HoopsSessionDoc.self) {
                    store.adoptServer(server)
                    doc = store.record(sid)?.doc ?? server
                }
                if let d = doc {
                    existing = d
                    date = HoopsDay.date(d.localDate) ?? date
                    title = d.title
                    minutes = d.actualMinutes ?? d.plannedMinutes ?? minutes
                    attended = d.attended ?? true
                    rpe = d.rpe; fatigue = d.fatigue
                    focus = d.focus ?? ""; notes = d.notes ?? ""; coach = d.coachFeedback ?? ""
                    avgHr = d.avgHeartRate; maxHr = d.maxHeartRate
                    format = d.gameFormat ?? format
                    pts = d.gamePoints; reb = d.gameRebounds; ast = d.gameAssists
                    gameMin = d.gameMinutes; fgm = d.gameFgMade; fga = d.gameFgAttempted
                }
            }
            ready = true
        }
        recent.path = "/api/hoops/sessions?limit=8&kind=\(game ? "Game" : "TeamPractice")"
        await recent.load()
    }

    private func hr(_ v: Int?) -> Int? { v.flatMap { (30...240).contains($0) ? $0 : nil } }

    /// One optional numeric box-score row, clamped to the server's bounds.
    @ViewBuilder private func statRow(_ label: LocalizedStringKey, _ value: Binding<Int?>, _ hi: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", value: value, format: .number)
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70)
                .onChange(of: value.wrappedValue) { _, v in if let v, v < 0 || v > hi { value.wrappedValue = max(0, min(v, hi)) } }
        }
    }

    private var fgFooter: String {
        if let m = fgm, let a = fga, a > 0 { return "\(m)/\(a) · \(Int((Double(m) / Double(a) * 100).rounded()))% FG" }
        return String(localized: "Points, rebounds, assists, minutes and field goals — all optional.")
    }

    /// Field goals only make sense as a pair; makes can't exceed attempts.
    private func fgPair() -> (made: Int?, att: Int?) {
        guard let a = fga, a > 0 else { return (nil, nil) }
        return (min(fgm ?? 0, a), a)
    }

    private func save() {
        let kind = game ? "Game" : "TeamPractice"
        let finalTitle = game ? String(gameTitle.prefix(120)) : (title.trimmed.isEmpty ? String(localized: "Team practice") : String(title.trimmed.prefix(120)))
        func apply(_ d: inout HoopsSessionDoc) {
            d.localDate = DateOnly.string(date)
            d.title = finalTitle
            d.kind = kind
            d.gameFormat = game ? format : nil
            d.status = attended ? "Completed" : "Skipped"
            d.attended = attended
            d.actualMinutes = attended ? minutes : nil
            d.rpe = attended ? rpe : nil
            d.fatigue = attended ? fatigue : nil
            d.focus = focus.trimmed.isEmpty ? nil : String(focus.trimmed.prefix(200))
            d.notes = notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(4000))
            d.coachFeedback = coach.trimmed.isEmpty || game ? nil : String(coach.trimmed.prefix(4000))
            d.avgHeartRate = hr(avgHr)
            d.maxHeartRate = hr(maxHr)
            let scored = game && attended
            let fg = fgPair()
            d.gamePoints = scored ? pts : nil
            d.gameRebounds = scored ? reb : nil
            d.gameAssists = scored ? ast : nil
            d.gameMinutes = scored ? gameMin : nil
            d.gameFgMade = scored ? fg.made : nil
            d.gameFgAttempted = scored ? fg.att : nil
            d.completedAt = HoopsStamp.iso()
            if d.startedAt == nil { d.startedAt = HoopsStamp.iso() }
        }
        if let e = existing, store.record(e.id) != nil {
            store.mutate(e.id) { r in apply(&r.doc) }
        } else {
            let planned = prefill.slot != nil || prefill.entry != nil ? (prefill.planned ?? prefill.date) : nil
            var doc = HoopsSessionDoc(
                id: existing?.id ?? clientId(), planSlotId: prefill.slot, scheduleEntryId: prefill.entry, gameFormat: nil, plannedFor: planned,
                localDate: DateOnly.today, kind: kind, title: finalTitle, templateId: nil, isAssessment: false, status: "Completed",
                startedAt: HoopsStamp.iso(), completedAt: nil, pausedAt: nil, pausedSeconds: 0, plannedMinutes: prefill.minutes, actualMinutes: nil,
                rpe: nil, fatigue: nil, attended: nil, focus: nil, notes: nil, coachFeedback: nil, avgHeartRate: nil, maxHeartRate: nil,
                clientUpdatedAt: HoopsStamp.next(), items: [], sets: [], legFatigue: nil, context: nil, contextNote: nil, intent: nil, readiness: nil)
            apply(&doc)
            store.create(doc)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toaster.shared.show(game ? String(localized: "Game saved") : String(localized: "Practice saved"))
        if attended && existing == nil {
            let start = DateOnly.parse(DateOnly.string(date)) ?? date
            Task { await HealthSync.shared.saveWorkout(.basketball, start: start, end: start.addingTimeInterval(Double(minutes) * 60)) }
        }
        Refresh.shared.bump()
        dismiss()
    }
}

// MARK: - Athlete profile

struct HoopsProfileView: View {
    @State private var profile = Resource<HoopsProfile>("/api/hoops/profile")
    @State private var position = ""
    @State private var hand: String?
    @State private var height: Int?
    @State private var goal = ""
    @State private var notes = ""
    @State private var ratings: [String: Int] = [:]
    @State private var seeded = false
    @State private var busy = false

    var body: some View {
        Form {
            if let e = profile.error { Section { ErrorBanner(text: e) } }
            Section {
                Text("Used to tailor suggestions. Ratings are your own self-assessment, not measurements.").font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Basics") {
                HStack {
                    Text("Position")
                    Spacer()
                    TextField("–", text: $position).multilineTextAlignment(.trailing).frame(maxWidth: 160)
                        .onChange(of: position) { if position.count > 40 { position = String(position.prefix(40)) } }
                }
                HStack {
                    Text("Height")
                    Spacer()
                    TextField("cm", value: $height, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70)
                    Text("cm").foregroundStyle(.secondary)
                }
                Picker("Shooting hand", selection: $hand) {
                    Text("–").tag(String?.none)
                    Text("Left").tag(String?.some("left"))
                    Text("Right").tag(String?.some("right"))
                }
                .pickerStyle(.segmented)
                if let w = profile.value?.weightKg {
                    LabeledContent {
                        Text(Units.weight(w))
                    } label: {
                        VStack(alignment: .leading) {
                            Text("Weight")
                            Text("From your latest body measurement.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    LabeledContent("Weight", value: String(localized: "Log your weight in Body."))
                }
            }
            Section("Main goal") {
                TextField("e.g. Become a reliable open shooter while keeping strength and athleticism.", text: $goal, axis: .vertical).lineLimit(2...5)
            }
            Section {
                ForEach(HoopsConst.skills, id: \.self) { skill in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(HoopsText.skill(skill))
                        HStack(spacing: 4) {
                            ForEach(1...5, id: \.self) { level in
                                Button {
                                    ratings[skill] = ratings[skill] == level ? 0 : level
                                    UISelectionFeedbackGenerator().selectionChanged()
                                } label: {
                                    Text("\(level)").font(.body.weight(.bold).monospacedDigit())
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .foregroundStyle(ratings[skill] == level ? Color.white : (ratings[skill] ?? 0) > level ? Theme.hoops : Color.primary)
                                        .background(ratings[skill] == level ? Theme.hoops : (ratings[skill] ?? 0) > level ? Theme.hoops.opacity(0.15) : Color(.tertiarySystemFill),
                                                    in: .rect(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(HoopsText.skill(skill)) \(level)")
                                .accessibilityAddTraits(ratings[skill] == level ? .isSelected : [])
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("Self-assessment")
                    Spacer()
                    Text(HoopsText.fmt(String(localized: "{n} of {total} rated"), ["n": "\(HoopsConst.skills.filter { (ratings[$0] ?? 0) > 0 }.count)", "total": "\(HoopsConst.skills.count)"]))
                        .textCase(nil)
                }
            } footer: { Text("1 = needs work · 5 = a strength") }
            Section("Notes (injuries, availability…)") {
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
            }
        }
        .navigationTitle("Athlete profile")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.buttonStyle(.glassProminent).tint(Theme.hoops).disabled(busy || profile.value == nil)
            }
        }
        .task {
            await profile.load()
            seed()
        }
    }

    private func seed() {
        guard !seeded, let p = profile.value else { return }
        seeded = true
        position = p.position ?? ""
        hand = p.dominantHand
        height = p.heightCm.map { Int($0.rounded()) }
        goal = p.mainGoal ?? ""
        notes = p.notes ?? ""
        ratings = Dictionary((p.ratings ?? []).map { ($0.skill, $0.level) }, uniquingKeysWith: { a, _ in a })
    }

    private func save() {
        busy = true
        let h = height.flatMap { (100...250).contains($0) ? Double($0) : nil }
        let body = HoopsProfileInput(
            position: position.trimmed.isEmpty ? nil : position.trimmed, dominantHand: hand,
            mainGoal: goal.trimmed.isEmpty ? nil : String(goal.trimmed.prefix(500)), notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(2000)),
            ratings: HoopsConst.skills.compactMap { s in (ratings[s] ?? 0) > 0 ? HoopsSkillRating(skill: s, level: ratings[s] ?? 1) : nil }, heightCm: h)
        Task {
            await Toaster.shared.run(String(localized: "Profile saved")) { try await API.shared.put("/api/hoops/profile", body) }
            busy = false
        }
    }
}

// MARK: - Import (TRAINING_V1 code)

/// Paste a TRAINING_V1 code (from FORMA's export, ChatGPT, Claude or a coach), check it with the server, then import
/// it and start or open the workout. Drill names the library doesn't know become your own custom drills.
struct HoopsImportView: View {
    @State private var text = ""
    @State private var preview: HoopsImportResult?
    @State private var imported: HoopsImportResult?
    @State private var problem: String?
    @State private var busy = false
    @State private var library = HoopsLibrary.shared
    @State private var route: HoopsSessionRoute?

    var body: some View {
        Form {
            Section {
                Text("Paste a workout code from FORMA, ChatGPT, Claude or a coach. FORMA checks it before anything is saved.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button {
                    if let s = UIPasteboard.general.string, !s.trimmed.isEmpty { text = s; Task { await check() } }
                    else { Toaster.shared.show(String(localized: "The clipboard is empty. Copy the workout first."), error: true) }
                } label: { Label("Paste workout from clipboard", systemImage: "doc.on.clipboard") }
            }
            Section("Workout code") {
                TextEditor(text: $text)
                    .font(.footnote.monospaced())
                    .frame(minHeight: 160)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Check") { Task { await check() } }.disabled(busy || text.trimmed.isEmpty)
            }
            if let problem { Section { ErrorBanner(text: problem) } }
            if let r = imported ?? preview { result(r) }
        }
        .navigationTitle("Import workout")
        .navigationBarTitleDisplayMode(.inline)
        .hoopsSessionDestination($route)
    }

    @ViewBuilder
    private func result(_ r: HoopsImportResult) -> some View {
        Section(imported == nil ? String(localized: "Review workout") : String(localized: "Workout imported")) {
            Text(r.name).font(.headline)
            ForEach(r.workouts, id: \.index) { w in
                HStack {
                    Image(systemName: w.target == "hoops" ? "basketball.fill" : w.target == "rest" ? "bed.double" : "dumbbell")
                        .foregroundStyle(w.target == "hoops" ? Theme.hoops : Color.secondary)
                    VStack(alignment: .leading) {
                        Text(w.name)
                        if w.nameTaken && imported == nil {
                            Text("You have a workout with this name; importing adds another.").font(.caption).foregroundStyle(.secondary)
                        } else if w.reused {
                            Text("Already in your workouts").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if imported != nil, let id = w.hoopsTemplateId {
                        Button("Start now") { start(id) }.buttonStyle(.glassProminent).tint(Theme.hoops)
                    }
                }
            }
            let custom = (r.unresolvedDrills ?? []) + (r.newDrills ?? [])
            if !custom.isEmpty {
                Text(HoopsText.fmt(String(localized: "New custom drills: {names}"), ["names": Array(Set(custom)).sorted().joined(separator: ", ")]))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Array((r.warnings ?? []).enumerated()), id: \.offset) { _, w in
                Label(w.message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.waiting)
            }
        }
        if imported == nil {
            Section {
                Button { Task { await doImport() } } label: {
                    Text("Import workout").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent).tint(Theme.hoops)
                .disabled(busy || r.workouts.isEmpty)
                .listRowBackground(Color.clear)
            }
        }
    }

    private struct DrillChoice: Encodable { let drillId: String?; let create: Bool }
    private struct ReqBody: Encodable {
        let document: JSONValue
        let schedule: Bool
        let timeZone: String
        let drills: [String: DrillChoice]?
    }

    private func document() -> JSONValue? {
        var raw = text.trimmed
        // Codes are often pasted inside a ```json fence.
        if raw.hasPrefix("```") {
            raw = raw.components(separatedBy: .newlines).dropFirst().filter { !$0.hasPrefix("```") }.joined(separator: "\n")
        }
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"), start < end else { return nil }
        let json = String(raw[start...end])
        guard let doc = try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), case .object = doc else { return nil }
        return doc
    }

    private func check() async {
        problem = nil
        preview = nil
        imported = nil
        guard let doc = document() else {
            problem = String(localized: "We couldn't find a workout code here. Paste a TRAINING_V1 code; plain-text workouts can be imported in the web app.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            preview = try await API.shared.post("/api/training/import?dryRun=true", ReqBody(document: doc, schedule: false, timeZone: TimeZone.current.identifier, drills: nil),
                                                as: HoopsImportResult.self)
            if preview?.workouts.contains(where: { $0.target == "hoops" }) == false {
                problem = String(localized: "This looks like a gym workout, not a basketball one. Import it in Train.")
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func doImport() async {
        guard let doc = document() else { return }
        busy = true
        defer { busy = false }
        // Names the library doesn't know become custom drills (nothing is substituted silently).
        var drills: [String: DrillChoice] = [:]
        for name in preview?.unresolvedDrills ?? [] { drills[name] = DrillChoice(drillId: nil, create: true) }
        do {
            imported = try await API.shared.post("/api/training/import", ReqBody(document: doc, schedule: false, timeZone: TimeZone.current.identifier,
                                                                               drills: drills.isEmpty ? nil : drills), as: HoopsImportResult.self)
            await library.load()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "Workout imported"))
            Refresh.shared.bump()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func start(_ templateId: String) {
        guard let t = library.template(templateId) else {
            Toaster.shared.show(String(localized: "Still loading the workout. Try again in a moment."), error: true)
            return
        }
        route = HoopsSessionRoute(id: HoopsStarter.start(t))
    }
}
