import SwiftUI

// Dated games (docs/coach-api.md, planner-performance contract §2): the athlete's real game dates. The planner keeps the
// 24 h before a game free of hard / heavy-leg / plyo work and makes the day after recovery. Every change re-plans the
// affected weeks and answers with a `replan` summary ("Plan updated for the week of …").

// MARK: - Models

/// GameView.
struct CoachGame: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var date: String                // YYYY-MM-DD
    var time: String                // HH:mm
    var minutes: Int
    var opponent: String?
    var note: String?
    var status: String              // scheduled | cancelled | played

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? DateOnly.today
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? "20:00"
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? 90
        opponent = try c.decodeIfPresent(String.self, forKey: .opponent)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "scheduled"
    }
    enum CodingKeys: String, CodingKey { case id, date, time, minutes, opponent, note, status }

    var isCancelled: Bool { status == "cancelled" }
    var opponentName: String? { opponent.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }

    /// "Thu 15 Dec · 20:00".
    var whenText: String { "\(CoachStyle.day(date)) · \(time)" }

    /// "Next game: Thu 15 Dec · 20:00 vs Hapoel".
    @MainActor var nextText: String {
        if let o = opponentName { return CoachL10n.pick("Next game: \(whenText) vs \(o)", "המשחק הבא: \(whenText) נגד \(o)") }
        return CoachL10n.pick("Next game: \(whenText)", "המשחק הבא: \(whenText)")
    }
}

/// One weekly `team_games` slot (the regular pattern, shown read-only here).
struct CoachGameSlot: Decodable, Sendable, Hashable {
    var weekday: String
    var time: String
    var minutes: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekday = try c.decodeIfPresent(String.self, forKey: .weekday) ?? "tue"
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? "20:00"
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? 90
    }
    enum CodingKeys: String, CodingKey { case weekday, time, minutes }
}

/// GET /api/coach/me/games.
struct CoachGamesList: Decodable, Sendable {
    var games: [CoachGame]
    var next: CoachGame?
    var regular: [CoachGameSlot]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        games = try c.decodeIfPresent([CoachGame].self, forKey: .games) ?? []
        next = try c.decodeIfPresent(CoachGame.self, forKey: .next)
        regular = (try? c.decodeIfPresent([CoachGameSlot].self, forKey: .regular)) ?? []
    }
    enum CodingKeys: String, CodingKey { case games, next, regular }
}

/// ReplanView: the weeks re-planned because of a change.
struct CoachReplan: Decodable, Sendable, Hashable {
    struct Failure: Decodable, Sendable, Hashable { var code: String?; var message: String? }
    struct Week: Decodable, Sendable, Hashable, Identifiable {
        var weekStart: String
        var proposalId: String?
        var state: String?          // Accepted | Pending | nil
        var error: Failure?
        var id: String { weekStart }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            weekStart = try c.decodeIfPresent(String.self, forKey: .weekStart) ?? DateOnly.today
            proposalId = try c.decodeIfPresent(String.self, forKey: .proposalId)
            state = try c.decodeIfPresent(String.self, forKey: .state)
            error = try? c.decodeIfPresent(Failure.self, forKey: .error)
        }
        enum CodingKeys: String, CodingKey { case weekStart, proposalId, state, error }
    }
    var weeks: [Week]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weeks = try c.decodeIfPresent([Week].self, forKey: .weeks) ?? []
    }
    enum CodingKeys: String, CodingKey { case weeks }
}

/// Every mutating games call answers with some of { game, games, replan }.
struct CoachGameResult: Decodable, Sendable {
    var game: CoachGame?
    var games: [CoachGame]
    var replan: CoachReplan?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        game = try c.decodeIfPresent(CoachGame.self, forKey: .game)
        games = try c.decodeIfPresent([CoachGame].self, forKey: .games) ?? []
        replan = try? c.decodeIfPresent(CoachReplan.self, forKey: .replan)
    }
    enum CodingKeys: String, CodingKey { case game, games, replan }
}

/// POST /games (and each item of /games/bulk). Nil fields are left out (the server defaults minutes to 90).
struct CoachGameBody: Encodable, Sendable {
    var date: String
    var time: String
    var minutes: Int?
    var opponent: String?
    var note: String?
}

/// PUT /games/{id} from the edit form: every field is sent. The server keeps a field that is null, and clears one that is
/// blank, so a removed opponent or note is sent as "".
struct CoachGameEditBody: Encodable, Sendable {
    var date: String
    var time: String
    var minutes: Int
    var opponent: String?
    var note: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encode(time, forKey: .time)
        try c.encode(minutes, forKey: .minutes)
        try c.encode(opponent ?? "", forKey: .opponent)
        try c.encode(note ?? "", forKey: .note)
    }
    enum CodingKeys: String, CodingKey { case date, time, minutes, opponent, note }
}

extension CoachAPI {
    struct GameStatusBody: Encodable, Sendable { var status: String }
    struct GamesBulkBody: Encodable, Sendable { var games: [CoachGameBody] }

    /// `from` / `to` default on the server to today−30 … today+365.
    static func games(from: String? = nil, to: String? = nil) async throws -> CoachGamesList {
        var parts: [String] = []
        if let from { parts.append("from=\(q(from))") }
        if let to { parts.append("to=\(q(to))") }
        return try await API.shared.get("/api/coach/me/games" + (parts.isEmpty ? "" : "?" + parts.joined(separator: "&")), as: CoachGamesList.self)
    }
    static func addGame(_ body: CoachGameBody) async throws -> CoachGameResult {
        try await API.shared.post("/api/coach/me/games", body, as: CoachGameResult.self)
    }
    static func addGames(_ games: [CoachGameBody]) async throws -> CoachGameResult {
        try await API.shared.post("/api/coach/me/games/bulk", GamesBulkBody(games: games), as: CoachGameResult.self)
    }
    static func editGame(_ id: String, _ body: CoachGameEditBody) async throws -> CoachGameResult {
        try await API.shared.put("/api/coach/me/games/\(id)", body, as: CoachGameResult.self)
    }
    /// Cancel ("cancelled") or restore ("scheduled"): the game stays listed.
    static func setGameStatus(_ id: String, _ status: String) async throws -> CoachGameResult {
        try await API.shared.put("/api/coach/me/games/\(id)", GameStatusBody(status: status), as: CoachGameResult.self)
    }
    /// DELETE answers `{ replan }`.
    static func deleteGame(_ id: String) async throws -> CoachReplan? {
        let data = try await API.shared.send(API.shared.request("DELETE", "/api/coach/me/games/\(id)"))
        return (try? API.decoder.decode(CoachGameResult.self, from: data.isEmpty ? Data("{}".utf8) : data))?.replan
    }
}

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Model

@MainActor @Observable
final class CoachGamesModel {
    private(set) var list: CoachGamesList?
    private(set) var error: String?
    private(set) var busy = false
    /// The last change's re-planned weeks (cleared when the next change has none).
    var replan: CoachReplan?

    var games: [CoachGame] { list?.games ?? [] }

    /// The time new games start with: the weekly pattern's, else the latest game's, else 20:00.
    var defaultTime: String { list?.regular.first?.time ?? games.last?.time ?? "20:00" }

    func load() async {
        do {
            list = try await CoachAPI.games()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Runs one change; on success shows the toast, keeps the replan summary and reloads. Returns the API error (nil = ok).
    @discardableResult
    func perform(_ success: String, _ work: () async throws -> CoachReplan?) async -> APIError? {
        busy = true
        defer { busy = false }
        do {
            let r = try await work()
            replan = (r?.weeks.isEmpty ?? true) ? nil : r
            Toaster.shared.show(success)
            Refresh.shared.bump()
            await load()
            return nil
        } catch let e as APIError {
            Toaster.shared.show(e.message, error: true)
            return e
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            return APIError(status: 0, code: "error", message: error.localizedDescription)
        }
    }

    func setStatus(_ g: CoachGame, cancelled: Bool) async {
        await perform(cancelled ? L("Game cancelled", "המשחק בוטל") : L("Game restored", "המשחק שוחזר")) {
            try await CoachAPI.setGameStatus(g.id, cancelled ? "cancelled" : "scheduled").replan
        }
    }

    func delete(_ g: CoachGame) async {
        await perform(L("Game deleted", "המשחק נמחק")) { try await CoachAPI.deleteGame(g.id) }
    }

    /// Accept a re-planned week that waits for an OK, or undo one that was applied (the server allows 10 minutes).
    func decide(_ week: CoachReplan.Week, accept: Bool) async {
        guard let id = week.proposalId else { return }
        do {
            let p: CoachProposalView
            if accept { p = try await CoachAPI.accept(id) } else { p = try await CoachAPI.undo(id) }
            if var r = replan, let i = r.weeks.firstIndex(where: { $0.id == week.id }) {
                r.weeks[i].state = p.state
                replan = r
            }
            Toaster.shared.show(accept ? L("Plan updated", "התוכנית עודכנה") : L("Change undone", "השינוי בוטל"))
            Refresh.shared.bump()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Screen

/// Games: grouped by month (upcoming first; past and cancelled dimmed), add one or several, edit, cancel / restore, delete.
/// Reached from Coach home ("Next game"), Settings → Coach and onboarding's basketball step.
struct CoachGamesView: View {
    @State private var model = CoachGamesModel()
    @State private var sheet: GameSheet?

    enum GameSheet: Identifiable {
        case add, bulk, edit(CoachGame)
        var id: String {
            switch self {
            case .add: "add"
            case .bulk: "bulk"
            case .edit(let g): "edit-\(g.id)"
            }
        }
    }

    private struct Month: Identifiable {
        var id: String              // YYYY-MM
        var games: [CoachGame]
        var title: String { DateOnly.parse(id + "-01")?.formatted(.dateTime.month(.wide).year()) ?? id }
    }

    private var today: String { DateOnly.today }
    private var upcoming: [Month] {
        let up = model.games.filter { $0.date >= today }.sorted { ($0.date, $0.time) < ($1.date, $1.time) }
        let byMonth = Dictionary(grouping: up) { String($0.date.prefix(7)) }
        return byMonth.keys.sorted().map { Month(id: $0, games: byMonth[$0] ?? []) }
    }
    private var past: [CoachGame] {
        model.games.filter { $0.date < today }.sorted { ($0.date, $0.time) > ($1.date, $1.time) }
    }

    var body: some View {
        List {
            if let e = model.error, model.list == nil {
                Section { ErrorBanner(text: e) }.listRowBackground(Color.clear)
            }
            if let r = model.replan, !r.weeks.isEmpty {
                Section { CoachReplanRows(model: model, replan: r) }
            }
            if let list = model.list {
                if let next = list.next {
                    Section {
                        Label(next.nextText, systemImage: "basketball.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.hoops)
                    }
                }
                if list.games.isEmpty {
                    Section {
                        EmptyState(symbol: "calendar.badge.plus", title: L("No games yet", "עדיין אין משחקים"),
                                   detail: L("Add your game dates and the coach plans around them: nothing hard the day before, recovery the day after.",
                                             "מוסיפים תאריכי משחקים והמאמן מתכנן סביבם: שום דבר קשה יום לפני, התאוששות ביום שאחרי."))
                        Button { sheet = .add } label: { Label(L("Add a game", "הוספת משחק"), systemImage: "plus").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(upcoming) { m in
                    Section(m.title) {
                        ForEach(m.games) { g in row(g, past: false) }
                    }
                }
                if !past.isEmpty {
                    Section(L("Past", "עבר")) {
                        ForEach(past) { g in row(g, past: true) }
                    }
                }
                if !list.regular.isEmpty {
                    Section {
                        ForEach(list.regular, id: \.self) { s in
                            LabeledContent(CoachWeekdays.title(s.weekday)) {
                                Text("\(s.time) · \(L("\(s.minutes) min", "\(s.minutes) דק׳"))").monospacedDigit()
                            }
                        }
                    } header: {
                        Text(L("Regular weekly games", "משחקים שבועיים קבועים"))
                    } footer: {
                        Text(L("Change these in Settings → Coach → Goals.", "משנים אותם בהגדרות ← מאמן ← מטרות."))
                    }
                }
            } else if model.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Games", "משחקים"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { sheet = .add } label: { Label(L("Add a game", "הוספת משחק"), systemImage: "plus") }
                    Button { sheet = .bulk } label: { Label(L("Add several dates", "הוספת כמה תאריכים"), systemImage: "calendar.badge.plus") }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel(Text(L("Add games", "הוספת משחקים")))
                .accessibilityIdentifier("coach.games.add")
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $sheet) { s in
            switch s {
            case .add: CoachGameEditor(game: nil, model: model, defaultTime: model.defaultTime)
            case .bulk: CoachBulkGamesEditor(model: model, defaultTime: model.defaultTime)
            case .edit(let g): CoachGameEditor(game: g, model: model, defaultTime: g.time)
            }
        }
    }

    private func row(_ g: CoachGame, past: Bool) -> some View {
        Button { sheet = .edit(g) } label: { CoachGameRow(game: g, dimmed: past || g.isCancelled) }
            .disabled(model.busy)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { Task { await model.delete(g) } } label: { Label(L("Delete", "מחיקה"), systemImage: "trash") }
                if !past {
                    Button { Task { await model.setStatus(g, cancelled: !g.isCancelled) } } label: {
                        Label(g.isCancelled ? L("Restore", "שחזור") : L("Cancel game", "ביטול משחק"),
                              systemImage: g.isCancelled ? "arrow.uturn.backward" : "xmark.circle")
                    }
                    .tint(g.isCancelled ? CoachStyle.accent : .orange)
                }
            }
    }
}

/// One game: date tile, opponent, time · length · note; cancelled games are struck through.
struct CoachGameRow: View {
    let game: CoachGame
    var dimmed = false

    var body: some View {
        let d = DateOnly.parse(game.date)
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(d?.formatted(.dateTime.weekday(.abbreviated)) ?? "").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(d?.formatted(.dateTime.day()) ?? game.date).font(.title3.weight(.bold)).monospacedDigit()
            }
            .frame(width: 46, height: 46)
            .background(Theme.hoops.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(game.opponentName.map { L("vs \($0)", "נגד \($0)") } ?? L("Game", "משחק"))
                    .font(.headline).foregroundStyle(.primary)
                    .strikethrough(game.isCancelled)
                let meta = [game.time, L("\(game.minutes) min", "\(game.minutes) דק׳"), game.note.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }
                Text(meta.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if game.isCancelled {
                Text(L("Cancelled", "בוטל")).font(.caption.weight(.bold)).foregroundStyle(.orange)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Color.orange.opacity(0.14), in: .capsule)
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spoken))
    }

    private var spoken: String {
        var parts: [String] = [CoachStyle.day(game.date), game.time]
        if let o = game.opponentName { parts.append(L("vs \(o)", "נגד \(o)")) }
        if game.isCancelled { parts.append(L("Cancelled", "בוטל")) }
        return parts.joined(separator: ", ")
    }
}

/// "Plan updated for the week of …" for each re-planned week, with Accept (waiting for OK) or Undo (applied).
struct CoachReplanRows: View {
    let model: CoachGamesModel
    let replan: CoachReplan

    var body: some View {
        ForEach(replan.weeks) { w in
            VStack(alignment: .leading, spacing: 6) {
                if let e = w.error {
                    Label(L("Couldn't re-plan the week of \(CoachStyle.day(w.weekStart))", "לא הצלחנו לתכנן מחדש את השבוע של \(CoachStyle.day(w.weekStart))"),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(CoachStyle.load)
                    if let m = e.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                } else {
                    Label(L("Plan updated for the week of \(CoachStyle.day(w.weekStart))", "התוכנית עודכנה לשבוע של \(CoachStyle.day(w.weekStart))"),
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(CoachStyle.accent)
                    if w.state == "Pending" {
                        Text(L("Waiting for your OK.", "מחכה לאישור שלך.")).font(.footnote).foregroundStyle(.secondary)
                    }
                    if w.proposalId != nil {
                        HStack {
                            if w.state == "Pending" {
                                Button(L("Accept", "אישור")) { Task { await model.decide(w, accept: true) } }
                                    .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                            } else if w.state == "Accepted" {
                                Button(L("Undo", "ביטול השינוי")) { Task { await model.decide(w, accept: false) } }
                                    .buttonStyle(.glass)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Add / edit

private enum GameDates {
    static var today: Date { DateOnly.parse(DateOnly.today) ?? Date() }
    /// The server accepts dates from today−60 days to today+2 years.
    static var earliest: Date { Calendar.current.date(byAdding: .day, value: -60, to: today) ?? today }
    static var latest: Date { Calendar.current.date(byAdding: .year, value: 2, to: today) ?? today }
}

/// Add one game or edit one (with cancel / restore and delete).
struct CoachGameEditor: View {
    let game: CoachGame?
    let model: CoachGamesModel
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var time: Date
    @State private var minutes: Int
    @State private var opponent: String
    @State private var note: String
    @State private var fieldErrors: [String: String] = [:]
    @State private var formError: String?
    @State private var confirmDelete = false

    init(game: CoachGame?, model: CoachGamesModel, defaultTime: String) {
        self.game = game
        self.model = model
        let start = game.flatMap { DateOnly.parse($0.date) } ?? GameDates.today
        _date = State(initialValue: start)
        _time = State(initialValue: CoachSettingText.date(game?.time ?? defaultTime))
        _minutes = State(initialValue: min(240, max(20, game?.minutes ?? 90)))
        _opponent = State(initialValue: game?.opponent ?? "")
        _note = State(initialValue: game?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(L("Date", "תאריך"), selection: $date, in: GameDates.earliest...GameDates.latest, displayedComponents: .date)
                    if let e = fieldErrors["date"] { Text(e).font(.caption).foregroundStyle(Theme.urgent) }
                    DatePicker(L("Start", "התחלה"), selection: $time, displayedComponents: .hourAndMinute)
                    if let e = fieldErrors["time"] { Text(e).font(.caption).foregroundStyle(Theme.urgent) }
                    Stepper(value: $minutes, in: 20...240, step: 5) {
                        LabeledContent(L("Length", "אורך")) { Text(L("\(minutes) min", "\(minutes) דק׳")).monospacedDigit() }
                    }
                }
                Section {
                    TextField(L("Opponent (optional)", "יריבה (לא חובה)"), text: $opponent)
                        .onChange(of: opponent) { _, v in if v.count > 60 { opponent = String(v.prefix(60)) } }
                    TextField(L("Note (optional)", "הערה (לא חובה)"), text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .onChange(of: note) { _, v in if v.count > 200 { note = String(v.prefix(200)) } }
                    if let e = fieldErrors["opponent"] ?? fieldErrors["note"] { Text(e).font(.caption).foregroundStyle(Theme.urgent) }
                }
                if let formError { Section { Text(formError).font(.footnote).foregroundStyle(Theme.urgent) } }
                if let game {
                    Section {
                        Button {
                            Task {
                                await model.setStatus(game, cancelled: !game.isCancelled)
                                dismiss()
                            }
                        } label: {
                            Label(game.isCancelled ? L("Restore game", "שחזור המשחק") : L("Cancel game", "ביטול המשחק"),
                                  systemImage: game.isCancelled ? "arrow.uturn.backward" : "xmark.circle")
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label(L("Delete game", "מחיקת המשחק"), systemImage: "trash") }
                    } footer: {
                        Text(L("A cancelled game stays on the list, struck through, and the coach stops planning around it.",
                               "משחק שבוטל נשאר ברשימה, מחוק בקו, והמאמן מפסיק לתכנן סביבו."))
                    }
                }
            }
            .navigationTitle(game == nil ? L("Add a game", "הוספת משחק") : L("Edit game", "עריכת משחק"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "ביטול")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save", "שמירה")) { save() }.disabled(model.busy)
                }
            }
            .confirmationDialog(L("Delete this game?", "למחוק את המשחק?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete", "מחיקה"), role: .destructive) {
                    guard let game else { return }
                    Task {
                        await model.delete(game)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let d = DateOnly.string(date)
        let t = CoachSettingText.hhmm(time)
        let opp = opponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let nt = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let err: APIError?
            if let game {
                err = await model.perform(L("Game updated", "המשחק עודכן")) {
                    try await CoachAPI.editGame(game.id, CoachGameEditBody(date: d, time: t, minutes: minutes, opponent: opp.isEmpty ? nil : opp, note: nt.isEmpty ? nil : nt)).replan
                }
            } else {
                err = await model.perform(L("Game added", "המשחק נוסף")) {
                    try await CoachAPI.addGame(CoachGameBody(date: d, time: t, minutes: minutes, opponent: opp.isEmpty ? nil : opp, note: nt.isEmpty ? nil : nt)).replan
                }
            }
            if let err {
                fieldErrors = err.fields.compactMapValues(\.first)
                formError = fieldErrors.isEmpty ? err.message : nil
            } else {
                dismiss()
            }
        }
    }
}

/// Several dates at once, same start time and length (POST /games/bulk, 1–30 games).
struct CoachBulkGamesEditor: View {
    let model: CoachGamesModel
    @Environment(\.dismiss) private var dismiss
    @State private var dates: Set<DateComponents> = []
    @State private var time: Date
    @State private var minutes = 90
    @State private var opponent = ""
    @State private var formError: String?

    init(model: CoachGamesModel, defaultTime: String) {
        self.model = model
        _time = State(initialValue: CoachSettingText.date(defaultTime))
    }

    private var days: [String] {
        dates.compactMap { c -> String? in
            guard let y = c.year, let m = c.month, let d = c.day else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        .sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MultiDatePicker(L("Game dates", "תאריכי משחקים"), selection: $dates, in: GameDates.today..<GameDates.latest)
                } footer: {
                    Text(days.count > 30 ? L("Up to 30 games at once.", "עד 30 משחקים בבת אחת.")
                         : L("\(days.count) selected", "\(days.count) נבחרו"))
                }
                Section {
                    DatePicker(L("Start", "התחלה"), selection: $time, displayedComponents: .hourAndMinute)
                    Stepper(value: $minutes, in: 20...240, step: 5) {
                        LabeledContent(L("Length", "אורך")) { Text(L("\(minutes) min", "\(minutes) דק׳")).monospacedDigit() }
                    }
                    TextField(L("Opponent (optional)", "יריבה (לא חובה)"), text: $opponent)
                        .onChange(of: opponent) { _, v in if v.count > 60 { opponent = String(v.prefix(60)) } }
                } footer: {
                    Text(L("Every date gets the same start time and length; edit single games afterwards.",
                           "לכל התאריכים אותה שעה ואותו אורך; אפשר לערוך משחק בודד אחר כך."))
                }
                if let formError { Section { Text(formError).font(.footnote).foregroundStyle(Theme.urgent) } }
            }
            .navigationTitle(L("Add several dates", "הוספת כמה תאריכים"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "ביטול")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Add \(days.count)", "הוספת \(days.count)")) { save() }
                        .disabled(days.isEmpty || days.count > 30 || model.busy)
                }
            }
        }
    }

    private func save() {
        let t = CoachSettingText.hhmm(time)
        let opp = opponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = days.map { CoachGameBody(date: $0, time: t, minutes: minutes, opponent: opp.isEmpty ? nil : opp, note: nil) }
        Task {
            let err = await model.perform(L("\(body.count) games added", "\(body.count) משחקים נוספו")) { try await CoachAPI.addGames(body).replan }
            if let err {
                let fieldText = err.fields.values.compactMap(\.first).first
                formError = fieldText ?? err.message
            } else {
                dismiss()
            }
        }
    }
}
