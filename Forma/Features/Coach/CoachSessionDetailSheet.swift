import Observation
import SwiftUI
import UIKit

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Page context for the floating chat button

/// What the user is looking at right now, so the floating coach button opens the chat about it. The session sheet sets it
/// while it's open and clears it when it closes.
@MainActor @Observable
final class CoachChatPageContext {
    static let shared = CoachChatPageContext()
    var current: CoachChatContext?
    /// Screens on show that have their own bottom action bar (see `coachFloatingButtonHidden()`).
    var hidingScreens = 0
    var hideFloatingButton: Bool { hidingScreens > 0 }
}

// MARK: - API (§3 move, running-plan skip/restore/reschedule)

struct CoachMoveSessionBody: Encodable, Sendable { var date: String; var startTime: String? }
struct CoachRescheduleBody: Encodable, Sendable { var date: String }

extension CoachAPI {
    /// Your own move of a planned coach session (today … 8 weeks ahead). `startTime` "HH:mm", "" clears it, nil keeps it.
    static func moveSession(_ id: String, date: String, startTime: String?) async throws -> CoachSessionView {
        try await API.shared.put("/api/coach/me/sessions/\(id)/move", CoachMoveSessionBody(date: date, startTime: startTime), as: CoachSessionView.self)
    }
    /// Running-plan sessions (source "plan") live on the run coach's routes.
    static func skipPlanRun(_ id: String) async throws { try await API.shared.post("/api/coach/sessions/\(id)/skip") }
    static func restorePlanRun(_ id: String) async throws { try await API.shared.post("/api/coach/sessions/\(id)/restore") }
    static func reschedulePlanRun(_ id: String, date: String) async throws {
        try await API.shared.post("/api/coach/sessions/\(id)/reschedule", CoachRescheduleBody(date: date))
    }
}

// MARK: - Copy

enum CoachSessionCopy {
    @MainActor static func sport(_ s: String) -> String {
        switch s {
        case "basketball": L("Basketball", "כדורסל")
        case "run": L("Run", "ריצה")
        case "strength": L("Strength", "כוח")
        case "ride": L("Ride", "רכיבה")
        case "mobility": L("Mobility", "מוביליטי")
        default: L("Training", "אימון")
        }
    }

    @MainActor static func intent(_ i: String?) -> String? {
        switch i ?? "" {
        case "skill": L("Skill", "מיומנות")
        case "shooting": L("Shooting", "קליעה")
        case "conditioning": L("Conditioning", "כושר")
        case "strength": L("Strength", "כוח")
        case "power": L("Power", "פיצוץ")
        case "recovery": L("Recovery", "התאוששות")
        case "endurance": L("Endurance", "סיבולת")
        case "speed": L("Speed", "מהירות")
        case "tempo": L("Tempo", "טמפו")
        case "game": L("Game", "משחק")
        case "rest": L("Rest", "מנוחה")
        default: nil
        }
    }

    @MainActor static func blockKind(_ k: String) -> String {
        switch k {
        case "warmup": L("Warm-up", "חימום")
        case "main": L("Main set", "חלק עיקרי")
        case "skill": L("Skill", "מיומנות")
        case "strength": L("Strength", "כוח")
        case "conditioning": L("Conditioning", "כושר")
        case "run": L("Run", "ריצה")
        case "ride": L("Ride", "רכיבה")
        case "cooldown": L("Cool-down", "שחרור")
        default: k.capitalized
        }
    }

    @MainActor static func dose(_ d: WorkoutDose) -> String {
        switch d.kind {
        case .setsTime: return "\(d.sets ?? 1)×\(WorkoutDocFormat.clock(d.timeS ?? 0))"
        case .setsReps: return "\(d.sets ?? 1)×\(d.reps ?? 0)"
        case .time: return WorkoutDocFormat.clock(d.timeS ?? 0)
        case .distance: return WorkoutDocFormat.meters(d.distanceM ?? 0)
        case .shots: return (d.sets.map { "\($0)×" } ?? "") + L("\(d.shots ?? 0) shots", "\(d.shots ?? 0) זריקות")
        case .contacts: return (d.sets.map { "\($0)×" } ?? "") + L("\(d.contacts ?? 0) contacts", "\(d.contacts ?? 0) נחיתות")
        case .reps: return L("\(d.reps ?? 0) reps", "\(d.reps ?? 0) חזרות")
        case .open: return L("open", "פתוח")
        }
    }

    /// Pace, heart rate, zone, power, effort and load targets; numbers stay as numbers in both languages.
    @MainActor static func target(_ t: WorkoutTarget?) -> String? {
        guard let t, !t.isEmpty else { return nil }
        var parts: [String] = []
        if let p = t.paceSPerKm, p.count == 2 {
            parts.append("\(WorkoutDocFormat.clock(Int(p[0])))–\(WorkoutDocFormat.clock(Int(p[1])))" + L("/km", "/ק״מ"))
        }
        if let h = t.hrBpm, h.count == 2 { parts.append("\(Int(h[0]))–\(Int(h[1])) " + L("bpm", "דפ״מ")) }
        if let z = t.hrZone ?? t.zone { parts.append(z) }
        if let w = t.powerW, w.count == 2 { parts.append("\(Int(w[0]))–\(Int(w[1])) W") }
        if let f = t.ftpPct, f.count == 2 { parts.append("\(Int(f[0]))–\(Int(f[1]))% FTP") }
        if let r = t.rpe { parts.append("RPE \(r.clean)") }
        if let r = t.rir { parts.append("RIR \(r.clean)") }
        if let l = t.loadKg { parts.append(L("\(l.clean) kg", "\(l.clean) ק״ג")) }
        if let p = t.pct1rm { parts.append("\(p.clean)% 1RM") }
        if let m = t.makes { parts.append(L("\(Int(m)) makes", "\(Int(m)) קליעות")) }
        if let m = t.makePct { parts.append(L("\(Int(m))% makes", "\(Int(m))% קליעה")) }
        if let s = t.timeSMax { parts.append(L("under \(WorkoutDocFormat.clock(Int(s)))", "מתחת ל-\(WorkoutDocFormat.clock(Int(s)))")) }
        if let c = t.cadence { parts.append(L("\(Int(c)) spm", "\(Int(c)) צעדים לדקה")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @MainActor static func status(_ s: String?) -> String? {
        switch s ?? "Planned" {
        case "Completed": L("Done", "בוצע")
        case "Skipped": L("Skipped", "דולג")
        default: nil
        }
    }

    @MainActor static func adjustment(_ a: String?) -> String? {
        switch a ?? "" {
        case "moved": L("You moved this session; re-plans keep it where you put it.", "הזזת את האימון הזה; תכנון מחדש ישאיר אותו איפה ששמת.")
        case "readiness": L("Adjusted to today's readiness.", "הותאם למוכנות של היום.")
        case "chat": L("Changed with the coach in chat.", "שונה יחד עם המאמן בצ׳אט.")
        default: nil
        }
    }

    /// "Thu 18 Dec · Intervals 6×800" — the chat's "About:" chip.
    @MainActor static func contextLabel(_ s: CoachSessionView) -> String { "\(CoachStyle.day(s.date)) · \(s.displayTitle)" }

    /// Chat context for a session: coach sessions by `coachSessionId`, running-plan sessions by `sessionId`.
    @MainActor static func chatContext(_ s: CoachSessionView) -> CoachChatContext {
        guard s.hasServerId else { return CoachChatContext(label: contextLabel(s)) }
        return s.source == "plan"
            ? CoachChatContext(sessionId: s.id, label: contextLabel(s))
            : CoachChatContext(coachSessionId: s.id, label: contextLabel(s))
    }
}

// MARK: - Sheet

/// Everything about one planned session: the full content (steps, paces, exercises and loads, drills), why the coach
/// put it there, and what you can do with it (start, move, skip/restore, ask the coach, send to the watch).
/// `preview` (onboarding, before the plan is saved) shows content and why only.
struct CoachSessionDetailSheet: View {
    private let original: CoachSessionView
    private let preview: Bool
    var onChange: ((CoachSessionView) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var updated: CoachSessionView?
    @State private var busy = false
    @State private var moving = false
    @State private var asking = false
    @State private var editing: CoachDocBox?
    @State private var watchStatus: String?
    @State private var routines = CoachRoutineStore.shared

    init(session: CoachSessionView, preview: Bool = false, onChange: ((CoachSessionView) -> Void)? = nil) {
        original = session
        self.preview = preview
        self.onChange = onChange
    }

    private var s: CoachSessionView { updated ?? original }
    private var tint: Color { CoachSport.color(s.source == "game" ? "game" : s.sport) }
    private var status: String { s.status ?? "Planned" }
    private var isGame: Bool { s.source == "game" || s.intent == "game" }
    /// Actions that change the session need a saved one with a server id, and never apply to games or locked practices.
    private var canChange: Bool { !preview && s.hasServerId && !isGame && !s.locked && (s.source == "coach" || s.source == "plan") }
    /// An upper slot from the planner with no routine linked yet ("Upper 1" placeholder).
    private var openSlot: Bool { s.isUnlinkedSlot }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    content
                    why
                    if preview {
                        Label(L("Start, move and skip are available after you start the plan.", "התחלה, הזזה ודילוג זמינים אחרי שמתחילים את התוכנית."),
                              systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        actions
                    }
                    if let watchStatus { Text(watchStatus).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(CoachSessionCopy.sport(s.sport))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text(L("Close", "סגירה")))
                }
            }
            .sheet(isPresented: $moving) { CoachMoveSessionSheet(session: s) { applied($0) } }
            .sheet(isPresented: $asking) { CoachChatView(context: CoachSessionCopy.chatContext(s)) }
            .sheet(item: $editing) { box in
                NavigationStack { WorkoutBuilderView(doc: box.doc, customWorkoutId: s.customWorkoutId, showsClose: true) }
            }
        }
        .presentationDetents([.medium, .large])
        .environment(\.layoutDirection, CoachL10n.isHebrew ? .rightToLeft : .leftToRight)
        .task { if s.isOwnerRoutine || openSlot { await routines.load() } }
        .onAppear { if !preview { CoachChatPageContext.shared.current = CoachSessionCopy.chatContext(s) } }
        .onDisappear { CoachChatPageContext.shared.current = nil }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: CoachSport.symbol(s.sport))
                .font(.title2).foregroundStyle(.white)
                .frame(width: 52, height: 52).background(tint.gradient, in: .rect(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.displayTitle).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if let i = CoachSessionCopy.intent(s.intent) { StatusPill(text: i, color: tint) }
                    if s.hard { StatusPill(text: L("Hard", "קשה"), color: Theme.urgent) }
                    if s.locked { StatusPill(text: L("Locked", "נעול"), color: .secondary) }
                    if let st = CoachSessionCopy.status(s.status) { StatusPill(text: st, color: status == "Completed" ? Theme.ok : .secondary) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [CoachStyle.day(s.date)]
        if let t = s.startTime { parts.append(t) }
        if let m = s.minutes { parts.append(L("\(Int(m.rounded())) min", "\(Int(m.rounded())) דק׳")) }
        if let k = s.km, k > 0 { parts.append(L("\(k.clean) km", "\(k.clean) ק״מ")) }
        if let p = s.plyoContacts, p > 0 { parts.append(L("\(p) contacts", "\(p) נחיתות")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if s.isOwnerRoutine || openSlot {
            section(L("Your routine", "השגרה שלך"), "dumbbell.fill") {
                CoachRoutinePicker(session: s, editable: canChange && status == "Planned") { applied($0) }
                if !openSlot {
                    CoachRoutineExercises(templateId: s.templateId, limit: 30)
                } else if !(canChange && status == "Planned") {
                    // The picker shows "Create this routine" / "Pick a routine" only when the slot can change.
                    Text(L("Create or pick your routine for this slot from the coach plan.", "צרו או בחרו את השגרה למשבצת הזו מתוך תוכנית המאמן."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        if let doc = s.workout, !doc.blocks.isEmpty {
            section(contentTitle, "list.bullet.rectangle") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(doc.blocks) { b in blockView(b) }
                    if let n = doc.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                        Text(n).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        } else if !s.isOwnerRoutine && !openSlot {
            section(contentTitle, "list.bullet.rectangle") {
                Text(fallbackContent).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var contentTitle: String {
        switch s.sport {
        case "run": L("Workout", "האימון")
        case "basketball": L("Drills", "תרגילים")
        case "mobility": L("Routine", "השגרה")
        case "strength": s.region == "lower" ? L("Blocks", "בלוקים") : L("Exercises", "תרגילים")
        default: L("What's in it", "מה יש בו")
        }
    }

    private var fallbackContent: String {
        if isGame { return L("Your team game. The plan works around it.", "המשחק של הקבוצה. התוכנית נבנית סביבו.") }
        if s.sport == "run", let k = s.km, k > 0 {
            return L("\(k.clean) km at an easy, conversational pace.", "\(k.clean) ק״מ בקצב קל שאפשר לדבר בו.")
        }
        return L("Details come from your plan.", "הפרטים מגיעים מהתוכנית שלך.")
    }

    private func blockView(_ b: WorkoutDocBlock) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(b.name.flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? CoachSessionCopy.blockKind(b.kind))
                    .font(.caption.weight(.bold)).foregroundStyle(tint).textCase(.uppercase)
                if let r = b.repeats, r > 1 { Text("×\(r)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(tint) }
                if let rest = b.restBetweenS, rest > 0 {
                    Text(L("rest \(WorkoutDocFormat.clock(rest)) between", "מנוחה \(WorkoutDocFormat.clock(rest)) בין סבבים"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            ForEach(b.steps) { st in stepRow(st) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func stepRow(_ st: WorkoutDocStep) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text((st.repeats ?? 1) > 1 ? "\(st.repeats ?? 1)× \(st.title)" : st.title).font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text(CoachSessionCopy.dose(st.dose)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            if let t = CoachSessionCopy.target(st.target) {
                Text(t).font(.caption.monospacedDigit()).foregroundStyle(tint)
            }
            if let r = st.recovery {
                let target = CoachSessionCopy.target(r.target)
                Text(L("Recovery \(CoachSessionCopy.dose(r.dose))", "התאוששות \(CoachSessionCopy.dose(r.dose))") + (target.map { " · \($0)" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let n = st.note?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                Text(n).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Why

    @ViewBuilder private var why: some View {
        let reason = s.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adj = CoachSessionCopy.adjustment(s.adjustment)
        if (reason?.isEmpty == false) || s.legFocus != nil || adj != nil {
            section(L("Why it's here", "למה הוא כאן"), "lightbulb.fill") {
                if let reason, !reason.isEmpty { Text(reason).font(.subheadline) }
                if let f = s.legFocus { CoachLegFocusLine(focus: f) }
                if let adj { Label(adj, systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if status == "Planned" && !isGame { start }
            HStack(spacing: 8) {
                if canChange && status == "Planned" {
                    Button { moving = true } label: { Label(L("Move", "הזזה"), systemImage: "calendar") }
                        .buttonStyle(.glass)
                }
                if canChange && status == "Planned" {
                    Button { setSkipped(true) } label: { Label(L("Skip", "דילוג"), systemImage: "forward") }
                        .buttonStyle(.glass)
                } else if canChange && status == "Skipped" {
                    Button { setSkipped(false) } label: { Label(L("Restore", "שחזור"), systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.glass)
                }
            }
            .font(.subheadline)
            .disabled(busy)
            Button { asking = true } label: {
                Label(L("Ask the coach about this", "לשאול את המאמן על זה"), systemImage: "bubble.left.and.text.bubble.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .accessibilityHint(Text(L("Opens the chat about this session, to swap or change it", "פותח את הצ׳אט על האימון הזה, כדי להחליף או לשנות")))
            if let doc = s.workout, CoachWatchScheduler.isAvailable, status == "Planned" {
                Button { Task { watchStatus = await CoachWatchScheduler.schedule(doc, date: s.date) } } label: {
                    Label(L("Send to Apple Watch", "שליחה ל-Apple Watch"), systemImage: "applewatch").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    /// The existing start flows: your routine → the Train logger, a running-plan run → its workout page,
    /// basketball → Hoops, a coach run without steps → Run, any other coach workout → added to today's native session.
    @ViewBuilder private var start: some View {
        let label = Label(L("Start", "התחלה"), systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
        if let tid = s.templateId {
            NavigationLink { TrainStartView(request: TrainStartBody(templateId: tid)) } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
        } else if s.source == "plan" && s.hasServerId {
            NavigationLink { RunWorkoutView(sessionId: s.id) } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
        } else if s.sport == "basketball" {
            NavigationLink { HoopsHomeView() } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
        } else if s.workout != nil && s.hasServerId && ["strength", "mobility"].contains(s.sport) {
            // Opens the logger with the session's own exercises.
            NavigationLink { TrainStartView(request: TrainStartBody(name: s.title, coachSessionId: s.id)) } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
            if let doc = s.workout {
                Button { editing = CoachDocBox(doc: doc) } label: {
                    Label(L("Open in builder", "פתיחה בבונה"), systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        } else if s.workout != nil && s.hasServerId {
            Button { startDoc() } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
                .disabled(busy)
            if let doc = s.workout {
                Button { editing = CoachDocBox(doc: doc) } label: {
                    Label(L("Open in builder", "פתיחה בבונה"), systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        } else if s.sport == "run" {
            NavigationLink { RunHomeView() } label: { label }
                .buttonStyle(.glassProminent).tint(tint).controlSize(.large)
        }
    }

    private func startDoc() {
        guard let doc = s.workout else { return }
        busy = true
        Task {
            await Toaster.shared.run(L("Added to today. Start it from Today or Train.", "נוסף להיום. אפשר להתחיל מ'היום' או מ'אימון'.")) {
                let id: String
                if let existing = s.customWorkoutId { id = existing } else { id = try await CoachAPI.createCustom(doc, clientId: clientId()).id }
                _ = try await CoachAPI.compile(id, date: DateOnly.today)
            }
            busy = false
        }
    }

    private func setSkipped(_ skip: Bool) {
        busy = true
        let session = s
        Task {
            await Toaster.shared.run(skip ? L("Skipped", "דולג") : L("Restored", "שוחזר")) {
                if session.source == "plan" {
                    if skip { try await CoachAPI.skipPlanRun(session.id) } else { try await CoachAPI.restorePlanRun(session.id) }
                    var next = session
                    next.status = skip ? "Skipped" : "Planned"
                    applied(next)
                } else {
                    let next = try await CoachAPI.setSessionStatus(session.id, skip ? "Skipped" : "Planned")
                    applied(next)
                }
            }
            busy = false
        }
    }

    private func applied(_ next: CoachSessionView) {
        updated = next
        onChange?(next)
    }

    // MARK: Pieces

    private func section<Inner: View>(_ title: String, _ symbol: String, @ViewBuilder _ inner: () -> Inner) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
            inner()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Move

/// Pick a day (today … 8 weeks ahead) and optionally a start time. Coach sessions move with their time; running-plan
/// runs move by day (another planned run on that day swaps).
struct CoachMoveSessionSheet: View {
    let session: CoachSessionView
    var onMoved: (CoachSessionView) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var hasTime: Bool
    @State private var time: Date
    @State private var saving = false
    @State private var error: String?

    init(session: CoachSessionView, onMoved: @escaping (CoachSessionView) -> Void) {
        self.session = session
        self.onMoved = onMoved
        let today = Calendar.current.startOfDay(for: Date())
        let d = DateOnly.parse(session.date) ?? today
        _date = State(initialValue: max(d, today))
        _hasTime = State(initialValue: session.startTime != nil)
        var t = Date()
        if let st = session.startTime {
            let p = st.split(separator: ":").compactMap { Int($0) }
            if p.count == 2, let v = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) { t = v }
        }
        _time = State(initialValue: t)
    }

    private var range: ClosedRange<Date> {
        let today = Calendar.current.startOfDay(for: Date())
        return today...(Calendar.current.date(byAdding: .day, value: 56, to: today) ?? today)
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("Day", "יום"), selection: $date, in: range, displayedComponents: .date)
                if session.source != "plan" {
                    Toggle(L("Set a time", "לקבוע שעה"), isOn: $hasTime)
                    if hasTime { DatePicker(L("Time", "שעה"), selection: $time, displayedComponents: .hourAndMinute) }
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
            }
            .navigationTitle(L("Move session", "הזזת אימון"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "ביטול")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Move", "הזזה")) { save() }.disabled(saving)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        saving = true
        error = nil
        let day = DateOnly.string(date)
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let clock = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        Task {
            do {
                if session.source == "plan" {
                    try await CoachAPI.reschedulePlanRun(session.id, date: day)
                    var next = session
                    next.date = day
                    onMoved(next)
                } else {
                    // "" clears a time that was set; nil leaves no time as it was.
                    let start: String? = hasTime ? clock : (session.startTime != nil ? "" : nil)
                    let moved = try await CoachAPI.moveSession(session.id, date: day, startTime: start)
                    onMoved(moved)
                }
                Toaster.shared.show(L("Moved to \(CoachStyle.day(day))", "הוזז ל-\(CoachStyle.day(day))"))
                Refresh.shared.bump()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Loader (calendar items, proposals)

/// Opens the sheet for a session known only by id and date (a calendar item, a proposal): loads that day's plan.
struct CoachSessionLoaderSheet: View {
    let id: String
    let date: String
    @State private var session: CoachSessionView?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let session {
                CoachSessionDetailSheet(session: session)
            } else if failed {
                NavigationStack {
                    EmptyState(symbol: "calendar.badge.exclamationmark", title: L("Session not found", "האימון לא נמצא"),
                               detail: L("It may have been moved or re-planned.", "ייתכן שהוא הוזז או תוכנן מחדש."))
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Close", "סגירה")) { dismiss() } } }
                }
                .presentationDetents([.medium])
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).presentationDetents([.medium])
            }
        }
        .task {
            guard session == nil else { return }
            let list = (try? await CoachAPI.plan(from: date, to: date)) ?? []
            if let found = list.first(where: { $0.hasServerId && $0.id.caseInsensitiveCompare(id) == .orderedSame }) { session = found } else { failed = true }
        }
    }
}

/// Identifiable id + date pair for `.sheet(item:)`.
struct CoachSessionRef: Identifiable, Hashable {
    let id: String
    let date: String
}

// MARK: - Floating coach button

/// A round coach button above the tab bar on every tab. Opens the chat as a sheet about what's on screen
/// (`CoachChatPageContext`); hidden for anyone without the coach and while a screen needs the corner.
struct CoachFloatingButton: View {
    @State private var availability = CoachAvailability.shared
    @State private var page = CoachChatPageContext.shared
    @State private var open = false
    @State private var context: CoachChatContext?

    var body: some View {
        Group {
            if availability.available && !page.hideFloatingButton {
                Button {
                    context = page.current
                    open = true
                } label: {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(CoachStyle.accent).interactive(), in: .circle)
                .shadow(color: CoachStyle.accent.opacity(0.35), radius: 12, y: 6)
                .accessibilityLabel(Text(CoachL10n.pick("Ask coach", "שאל את המאמן")))
                .accessibilityIdentifier("coach.floating")
                // Clear of the floating tab bar (and its minimised state), on the trailing edge in both directions.
                .padding(.trailing, 16)
                .padding(.bottom, 72)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .task { await availability.check() }
        .sheet(isPresented: $open) { CoachChatView(context: context) }
    }
}

private struct CoachFloatingButtonHidden: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { CoachChatPageContext.shared.hidingScreens += 1 }
            .onDisappear { CoachChatPageContext.shared.hidingScreens = max(0, CoachChatPageContext.shared.hidingScreens - 1) }
    }
}

extension View {
    /// Screens with their own bottom action bar (live workout, editors, "Looks good"-style bars) keep the corner:
    /// the floating coach button hides while they're on screen.
    func coachFloatingButtonHidden() -> some View { modifier(CoachFloatingButtonHidden()) }
}
