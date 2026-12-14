import SwiftUI

// MARK: - Models (api: Modules/Training/Rescheduling/Rescheduler.cs)

/// One session on a day of a proposal. `sessionId` is "entryId:yyyy-MM-dd" for schedule sessions.
struct TrainProposalSession: Decodable, Sendable, Identifiable, Hashable {
    let sessionId: String
    let entryId: String?
    let plannedFor: String?
    let title: String
    let kind: String                   // gym | hoops | run | ride
    let minutes: Int?
    let muscleGroups: [String]?
    let isOptional: Bool?
    let state: String                  // planned | inProgress | done | partial | missed | skipped
    let missed: Bool?
    let moved: Bool?

    enum CodingKeys: String, CodingKey {
        case sessionId, entryId, plannedFor, title, kind, minutes, muscleGroups, state, missed, moved
        case isOptional = "optional"
    }

    var id: String { sessionId }
    var isMissed: Bool { missed ?? false }
    var isDone: Bool { state == "done" || state == "partial" }
}

struct TrainProposalDay: Decodable, Sendable, Identifiable, Hashable {
    let date: String
    let restDay: Bool?
    let sessions: [TrainProposalSession]

    var id: String { date }
    var isRest: Bool { restDay ?? false }
}

struct TrainProposalMove: Decodable, Sendable, Identifiable, Hashable {
    let sessionId: String
    let entryId: String
    let plannedFor: String
    let from: String
    let to: String
    let merged: Bool?

    var id: String { sessionId }
}

struct TrainProposalDrop: Decodable, Sendable, Identifiable, Hashable {
    let sessionId: String
    let entryId: String?
    let plannedFor: String?
    let reason: String

    var id: String { sessionId }
}

/// `plannedAfter`: sessions done this week plus those still planned in it once the moves are applied.
struct TrainProposalGoal: Decodable, Sendable, Hashable {
    let target: Int?
    let plannedAfter: Int
    let doneSoFar: Int
}

struct TrainProposal: Decodable, Sendable, Hashable {
    let today: String
    let from: String
    let to: String
    let before: [TrainProposalDay]
    let after: [TrainProposalDay]
    let moves: [TrainProposalMove]
    let drops: [TrainProposalDrop]
    let goal: TrainProposalGoal
    let warnings: [String]

    /// Changes whenever the suggestion does (resets the tweak state).
    var signature: String {
        (moves.map { "\($0.sessionId)>\($0.to)" } + drops.map { "\($0.sessionId)x" }).joined(separator: ",")
    }
    /// Every missed session the proposal is about (to dismiss them together).
    var missedSessionIds: [String] {
        var seen = Set<String>()
        return (moves.map(\.sessionId) + drops.map(\.sessionId)).filter { seen.insert($0).inserted }
    }
    var hasSuggestion: Bool { !moves.isEmpty || !drops.isEmpty }
}

struct TrainApplyResult: Decodable, Sendable {
    let applied: Int?
    let proposal: TrainProposal?
}

/// One planned date of a schedule session to mark missed.
struct TrainMissTarget: Identifiable, Hashable, Sendable {
    let entryId: String
    let plannedFor: String
    let name: String
    var id: String { "\(entryId):\(plannedFor)" }
}

// MARK: - API

private struct TrainMissedBody: Encodable {
    let entryId: String
    let plannedFor: String
    let reason: String?
    let note: String?
    let today: String
    let tz: Int
}

struct TrainApplyMove: Encodable, Hashable, Sendable {
    let entryId: String
    let plannedFor: String
    let date: String
}

private struct TrainApplyBody: Encodable {
    let moves: [TrainApplyMove]
    let today: String
    let tz: Int
}

private struct TrainDismissBody: Encodable {
    let sessionIds: [String]
}

/// Adaptive rescheduling (api: Modules/Training/RescheduleEndpoints.cs). `today` and `tz` (minutes east of UTC)
/// are sent the same way as the calendar sends them.
enum TrainRescheduleAPI {
    static var tz: Int { TimeZone.current.secondsFromGMT() / 60 }
    static var proposalPath: String { "/api/training/reschedule?today=\(DateOnly.today)&tz=\(tz)" }

    /// Marks one planned date missed (reason: no_time | sick | injured | other) and returns the proposal.
    static func markMissed(_ target: TrainMissTarget, reason: String?, note: String?) async throws -> TrainProposal {
        try await API.shared.post("/api/training/missed",
                                  TrainMissedBody(entryId: target.entryId, plannedFor: target.plannedFor, reason: reason, note: note,
                                                  today: DateOnly.today, tz: tz),
                                  as: TrainProposal.self)
    }

    /// Applies the moves together (all or nothing).
    static func apply(_ moves: [TrainApplyMove]) async throws -> TrainApplyResult {
        try await API.shared.post("/api/training/reschedule/apply", TrainApplyBody(moves: moves, today: DateOnly.today, tz: tz),
                                  as: TrainApplyResult.self)
    }

    /// Stops suggesting these misses (until one is marked missed again).
    static func dismiss(_ sessionIds: [String]) async throws {
        guard !sessionIds.isEmpty else { return }
        try await API.shared.post("/api/training/reschedule/dismiss", TrainDismissBody(sessionIds: Array(sessionIds.prefix(50))))
    }
}

// MARK: - Copy

/// A reason the user can pick: the value sent to the API, its label and symbol.
struct TrainMissReasonOption: Identifiable {
    let value: String
    let label: LocalizedStringKey
    let symbol: String
    var id: String { value }
}

enum TrainRescheduleText {
    static let reasons: [TrainMissReasonOption] = [
        TrainMissReasonOption(value: "no_time", label: "No time", symbol: "clock"),
        TrainMissReasonOption(value: "sick", label: "Sick", symbol: "thermometer.medium"),
        TrainMissReasonOption(value: "injured", label: "Injured", symbol: "bandage"),
        TrainMissReasonOption(value: "other", label: "Other", symbol: "ellipsis.circle"),
    ]

    /// The calendar's missReason (NoTime, Sick, Injured, Other).
    static func missReason(_ r: String?) -> String? {
        switch r {
        case "NoTime": String(localized: "No time")
        case "Sick": String(localized: "Sick")
        case "Injured": String(localized: "Injured")
        case "Other": String(localized: "Other reason")
        default: nil
        }
    }

    static func drop(_ reason: String) -> String {
        switch reason {
        case "no_days_left": String(localized: "There are no days left this week to fit it in.")
        case "day_full": String(localized: "Every day left already has as much training as fits (2 sessions or 2 hours).")
        case "muscle_overlap": String(localized: "Every day left would work the same muscles as that day or the day next to it.")
        case "goal_met": String(localized: "Only a rest day was free, and you reach your weekly goal without it.")
        case "rest_day_limit": String(localized: "Only a rest day was free, and one rest day is already used.")
        default: String(localized: "No day left has room without overloading you.")
        }
    }

    static func warning(_ code: String) -> String? {
        switch code {
        case "horizon_extended": String(localized: "Only a day or so is left this week, so this looks a few days into next week.")
        case "rest_day_used": String(localized: "One rest day is used to fit a session in.")
        case "goal_unreachable": String(localized: "Even with these moves you'll come in under your weekly goal. That's okay: rest is training too.")
        default: nil  // sessions_dropped and nothing_missed are shown in their own sections
        }
    }

    static func kindSymbol(_ kind: String) -> String {
        switch kind {
        case "hoops": "basketball.fill"
        case "run": "figure.run"
        case "ride": "figure.outdoor.cycle"
        default: "dumbbell.fill"
        }
    }

    static func kindColor(_ kind: String) -> Color {
        switch kind {
        case "hoops": Theme.hoops
        case "run": Theme.run
        case "ride": Theme.ride
        default: Theme.strength
        }
    }

    static func day(_ d: String) -> String { TrainDates.format(d, .dateTime.weekday(.abbreviated).day()) }
}

// MARK: - Flow

/// One rescheduling conversation: mark missed (optionally with why), then the proposal, then apply or dismiss.
@MainActor @Observable
final class TrainRescheduleFlow: Identifiable {
    enum Step { case reason, proposal }

    let target: TrainMissTarget?
    var step: Step = .reason
    private(set) var proposal: TrainProposal? = nil
    private(set) var error: String? = nil
    private(set) var marking = false
    private(set) var busy = false

    init(target: TrainMissTarget) {
        self.target = target
        self.step = .reason
    }

    init(proposal: TrainProposal) {
        self.target = nil
        self.proposal = proposal
        self.step = .proposal
    }

    /// Marks the session missed right away (no reason yet; the server stores "other").
    func mark() async {
        guard let target else { return }
        marking = true
        defer { marking = false }
        do {
            proposal = try await TrainRescheduleAPI.markMissed(target, reason: nil, note: nil)
            error = nil
        } catch {
            self.error = error.localizedDescription
            TrainHaptics.error()
        }
        Refresh.shared.bump()
    }

    /// Saves why it was missed (the same call again, now with the reason) and moves on to the proposal.
    func saveReason(_ reason: String?, note: String) async {
        let trimmed = String(note.trimmed.prefix(500))
        guard let target, reason != nil || !trimmed.isEmpty else { step = .proposal; return }
        busy = true
        defer { busy = false }
        do {
            proposal = try await TrainRescheduleAPI.markMissed(target, reason: reason ?? "other", note: trimmed.isEmpty ? nil : trimmed)
            error = nil
            TrainHaptics.tap()
            Refresh.shared.bump()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
        step = .proposal
    }

    /// Applies `moves`, then stops suggesting the ones the user left out. true on success.
    func apply(_ moves: [TrainApplyMove], leftOut: [String]) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            if !moves.isEmpty { _ = try await TrainRescheduleAPI.apply(moves) }
            if !leftOut.isEmpty { try? await TrainRescheduleAPI.dismiss(leftOut) }
            TrainHaptics.success()
            Toaster.shared.show(moves.count == 1 ? String(localized: "Session moved") : String(localized: "\(moves.count) sessions moved"))
            Refresh.shared.bump()
            return true
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            TrainHaptics.error()
            Refresh.shared.bump()
            return false
        }
    }

    /// Keeps the week as it is and stops suggesting these misses.
    func dismissSuggestion() async -> Bool {
        guard let ids = proposal?.missedSessionIds, !ids.isEmpty else { return true }
        busy = true
        defer { busy = false }
        do {
            try await TrainRescheduleAPI.dismiss(ids)
            TrainHaptics.tap()
            Refresh.shared.bump()
            return true
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            return false
        }
    }
}

// MARK: - Host

/// "Mark this session missed", provided by the screen that hosts the rescheduling sheet.
struct TrainMissAction {
    let run: @MainActor (TrainMissTarget) -> Void
    @MainActor func callAsFunction(_ target: TrainMissTarget) { run(target) }
}

private struct TrainMissActionKey: EnvironmentKey {
    static let defaultValue: TrainMissAction? = nil
}

extension EnvironmentValues {
    var trainMarkMissed: TrainMissAction? {
        get { self[TrainMissActionKey.self] }
        set { self[TrainMissActionKey.self] = newValue }
    }
}

private struct TrainRescheduleHost: ViewModifier {
    @State private var flow: TrainRescheduleFlow?

    func body(content: Content) -> some View {
        content
            .environment(\.trainMarkMissed, TrainMissAction { target in
                TrainHaptics.thud()
                let f = TrainRescheduleFlow(target: target)
                flow = f
                Task { await f.mark() }
            })
            .sheet(item: $flow) { f in TrainRescheduleSheet(flow: f) }
    }
}

extension View {
    /// Lets rows below mark sessions missed (swipe, context menu, buttons) and shows the reason + proposal sheet.
    func trainRescheduleHost() -> some View { modifier(TrainRescheduleHost()) }
}

/// A "Missed" button for cards (Today's plan, a session page). Hidden when no screen above hosts the flow.
struct TrainMarkMissedButton: View {
    let target: TrainMissTarget
    var compact = false
    @Environment(\.trainMarkMissed) private var markMissed

    var body: some View {
        if let markMissed {
            Button { markMissed(target) } label: {
                if compact {
                    Label("Missed", systemImage: "xmark.circle").labelStyle(.iconOnly).font(.headline).padding(.vertical, 8)
                } else {
                    Label("Missed", systemImage: "xmark.circle").font(.headline).padding(.vertical, 8)
                }
            }
            .buttonStyle(.glass)
            .accessibilityLabel("Mark \(target.name) missed")
        }
    }
}

// MARK: - Sheet

struct TrainRescheduleSheet: View {
    let flow: TrainRescheduleFlow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch flow.step {
                case .reason: TrainMissReasonStep(flow: flow)
                case .proposal: proposalStep
                }
            }
            .navigationTitle(flow.step == .reason ? String(localized: "Marked missed") : String(localized: "Rest of your week"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var proposalStep: some View {
        if let p = flow.proposal {
            TrainProposalView(proposal: p, flow: flow) { dismiss() }
                .id(p.signature)
        } else if let e = flow.error {
            ContentUnavailableView {
                Label("Couldn't mark it missed", systemImage: "exclamationmark.triangle")
            } description: { Text(e) } actions: {
                Button("Close") { dismiss() }.buttonStyle(.glass)
            }
        } else {
            ProgressView("Finding room in your week…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// "Why did you miss it?": optional, skippable.
private struct TrainMissReasonStep: View {
    let flow: TrainRescheduleFlow
    @State private var reason: String?
    @State private var note = ""

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: flow.error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(flow.error == nil ? Theme.urgent : Theme.waiting)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(flow.target?.name ?? "").font(.headline)
                        if let e = flow.error {
                            Text(e).font(.subheadline).foregroundStyle(Theme.urgent)
                        } else if let t = flow.target {
                            Text(TrainDates.format(t.plannedFor, .dateTime.weekday(.wide).day().month(.abbreviated)))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if flow.marking { ProgressView() }
                }
            }

            if flow.error == nil {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(TrainRescheduleText.reasons) { r in
                            reasonButton(r.value, r.label, r.symbol)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text("Why did you miss it?")
                } footer: {
                    Text("Optional. Sick and injured don't count against you.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            if flow.error == nil {
                GlassEffectContainer {
                    HStack(spacing: 12) {
                        Button { flow.step = .proposal } label: {
                            Text("Skip").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                        Button { Task { await flow.saveReason(reason, note: note) } } label: {
                            Text("Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .disabled(flow.busy || flow.marking || (reason == nil && note.trimmed.isEmpty))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }

    private func reasonButton(_ value: String, _ label: LocalizedStringKey, _ symbol: String) -> some View {
        let on = reason == value
        return Button {
            reason = on ? nil : value
            TrainHaptics.tick()
        } label: {
            Label(label, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Theme.strength : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Proposal

/// A session as it lands in the "after" week.
private struct TrainAfterEntry: Identifiable, Hashable {
    let session: TrainProposalSession
    let movedFrom: String?
    var id: String { session.sessionId }
}

/// Before vs after for each day left, moves (toggle / another day when tweaking), drops with reasons, goal and warnings.
struct TrainProposalView: View {
    let proposal: TrainProposal
    let flow: TrainRescheduleFlow
    let onClose: () -> Void

    @State private var tweaking = false
    @State private var excluded: Set<String> = []
    @State private var targets: [String: String] = [:]

    // MARK: derived

    private var weekStart: String { proposal.before.first?.date ?? proposal.from }
    private var weekEnd: String { TrainDates.addDays(weekStart, 6) }

    private var sessions: [String: TrainProposalSession] {
        Dictionary(proposal.before.flatMap(\.sessions).map { ($0.sessionId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var restDays: Set<String> { Set(proposal.before.filter(\.isRest).map(\.date)) }

    private func target(_ m: TrainProposalMove) -> String? {
        excluded.contains(m.sessionId) ? nil : (targets[m.sessionId] ?? m.to)
    }

    private var chosenMoves: [TrainProposalMove] { proposal.moves.filter { target($0) != nil } }

    /// Days from the earliest missed one through the end of the range.
    private var shownDays: [TrainProposalDay] {
        proposal.before.filter { $0.date >= proposal.from || $0.sessions.contains(where: \.isMissed) }
    }

    private func afterEntries(_ day: TrainProposalDay) -> [TrainAfterEntry] {
        let movedAway = Set(chosenMoves.map(\.sessionId))
        let stay = day.sessions.filter { !movedAway.contains($0.sessionId) }.map { TrainAfterEntry(session: $0, movedFrom: nil) }
        let arriving = proposal.moves.compactMap { m -> TrainAfterEntry? in
            guard target(m) == day.date, let s = sessions[m.sessionId] else { return nil }
            return TrainAfterEntry(session: s, movedFrom: m.from)
        }
        return stay + arriving
    }

    /// A moved session lands on a day that already has training.
    private func merged(_ entries: [TrainAfterEntry]) -> Bool {
        entries.contains { $0.movedFrom != nil } && entries.filter { !$0.session.isMissed && $0.session.state != "skipped" }.count >= 2
    }

    private var plannedAfter: Int {
        var n = proposal.goal.plannedAfter
        for m in proposal.moves {
            if m.to <= weekEnd { n -= 1 }
            if let t = target(m), t <= weekEnd { n += 1 }
        }
        return max(0, n)
    }

    private var warnings: [String] {
        var codes = proposal.warnings.filter { $0 == "horizon_extended" }
        if chosenMoves.contains(where: { restDays.contains(target($0) ?? "") }) { codes.append("rest_day_used") }
        if let goal = proposal.goal.target, plannedAfter < goal { codes.append("goal_unreachable") }
        return codes.compactMap(TrainRescheduleText.warning)
    }

    private func candidateDays(_ m: TrainProposalMove) -> [String] {
        var days: [String] = []
        var d = proposal.from
        var steps = 0
        while d <= proposal.to && steps < 15 {
            if d != m.from && d >= proposal.today { days.append(d) }
            let next = TrainDates.addDays(d, 1)
            if next == d { break }  // unparseable date
            d = next
            steps += 1
        }
        if !days.contains(m.to) { days.append(m.to) }
        return days.sorted()
    }

    // MARK: body

    var body: some View {
        List {
            if !proposal.hasSuggestion {
                Section {
                    ContentUnavailableView {
                        Label("Your week still works", systemImage: "checkmark.circle")
                    } description: {
                        Text(proposal.warnings.contains("nothing_missed")
                             ? "Nothing missed needs a new day."
                             : "Nothing needs to move.")
                    }
                }
            } else {
                summarySection
                daysSection
                if !proposal.moves.isEmpty { movesSection }
                if !proposal.drops.isEmpty { dropsSection }
            }
        }
        .listStyle(.insetGrouped)
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) { actions }
    }

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                if let goal = proposal.goal.target {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(plannedAfter) of \(goal)").font(.title2.weight(.bold).monospacedDigit())
                        Text("planned this week").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(min(plannedAfter, goal)), total: Double(max(goal, 1)))
                        .tint(plannedAfter >= goal ? Theme.ok : Theme.strength)
                } else {
                    Text("\(plannedAfter) sessions planned this week").font(.headline)
                }
                Text("\(proposal.goal.doneSoFar) done so far").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(warnings, id: \.self) { w in
                Label(w, systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var daysSection: some View {
        Section("Before → after") {
            ForEach(shownDays) { day in
                let after = afterEntries(day)
                TrainProposalDayRow(day: day, after: after, merged: merged(after), isToday: day.date == proposal.today)
            }
        }
    }

    private var movesSection: some View {
        Section {
            ForEach(proposal.moves) { m in
                let s = sessions[m.sessionId]
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        TrainIconChip(symbol: TrainRescheduleText.kindSymbol(s?.kind ?? "gym"),
                                      tint: TrainRescheduleText.kindColor(s?.kind ?? "gym"), size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s?.title ?? String(localized: "Session")).font(.headline)
                            if let t = target(m) {
                                Text("\(TrainRescheduleText.day(m.from)) → \(TrainRescheduleText.day(t))")
                                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.strength)
                            } else {
                                Text("Stays missed").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if tweaking {
                            Toggle("Move", isOn: Binding(
                                get: { !excluded.contains(m.sessionId) },
                                set: { on in
                                    if on { excluded.remove(m.sessionId) } else { excluded.insert(m.sessionId) }
                                    TrainHaptics.tick()
                                }))
                                .labelsHidden()
                        }
                    }
                    if tweaking && target(m) != nil {
                        Picker("Day", selection: Binding(
                            get: { targets[m.sessionId] ?? m.to },
                            set: { targets[m.sessionId] = $0 == m.to ? nil : $0 })) {
                            ForEach(candidateDays(m), id: \.self) { d in
                                Text(TrainDates.format(d, .dateTime.weekday(.wide).day().month(.abbreviated))).tag(d)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Moves")
        } footer: {
            if tweaking { Text("Turn off a move to leave that session missed, or pick another day for it.") }
        }
    }

    private var dropsSection: some View {
        Section("Couldn't fit") {
            ForEach(proposal.drops) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(sessions[d.sessionId]?.title ?? String(localized: "Session")).font(.headline)
                    Text(TrainRescheduleText.drop(d.reason)).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var actions: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                if proposal.hasSuggestion {
                    Button { Task { if await flow.dismissSuggestion() { onClose() } } } label: {
                        Text("Dismiss").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    if !proposal.moves.isEmpty {
                        Button {
                            withAnimation { tweaking.toggle() }
                            TrainHaptics.tick()
                        } label: {
                            Text(tweaking ? "Done" : "Tweak").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                        Button { Task { await accept() } } label: {
                            Group {
                                if tweaking || !excluded.isEmpty || !targets.isEmpty {
                                    Text("Apply \(chosenMoves.count)")
                                } else {
                                    Text("Accept")
                                }
                            }
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.strength)
                        .disabled(chosenMoves.isEmpty)
                    }
                } else {
                    Button { onClose() } label: {
                        Text("Done").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.strength)
                }
            }
            .disabled(flow.busy)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func accept() async {
        let moves = chosenMoves.compactMap { m -> TrainApplyMove? in
            guard let t = target(m) else { return nil }
            return TrainApplyMove(entryId: m.entryId, plannedFor: m.plannedFor, date: t)
        }
        let leftOut = proposal.moves.filter { target($0) == nil }.map(\.sessionId)
        if await flow.apply(moves, leftOut: leftOut) { onClose() }
    }
}

/// One day: what was planned and what it looks like after the moves.
private struct TrainProposalDayRow: View {
    let day: TrainProposalDay
    let after: [TrainAfterEntry]
    let merged: Bool
    let isToday: Bool

    private var changed: Bool { after.map(\.id) != day.sessions.map(\.sessionId) || after.contains { $0.movedFrom != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(TrainDates.format(day.date, .dateTime.weekday(.wide).day())).font(.subheadline.weight(.semibold))
                if isToday { Text("Today").font(.caption.weight(.semibold)).foregroundStyle(Theme.strength) }
                Spacer()
                if merged { StatusPill(text: String(localized: "Merged"), color: Theme.waiting) }
                if day.isRest { StatusPill(text: String(localized: "Rest day"), color: .secondary) }
            }
            if changed {
                line("Before", entries: day.sessions.map { TrainAfterEntry(session: $0, movedFrom: nil) }, dim: true)
                line("After", entries: after, dim: false)
            } else if day.sessions.isEmpty {
                Text(day.isRest ? "Rest" : "Nothing planned").font(.footnote).foregroundStyle(.secondary)
            } else {
                chips(after, dim: false)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: LocalizedStringKey, entries: [TrainAfterEntry], dim: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
            if entries.isEmpty {
                Text("—").font(.footnote).foregroundStyle(.secondary)
            } else {
                chips(entries, dim: dim)
            }
        }
    }

    private func chips(_ entries: [TrainAfterEntry], dim: Bool) -> some View {
        TrainFlowLayout(spacing: 6) {
            ForEach(entries) { e in TrainProposalChip(entry: e, dim: dim) }
        }
    }
}

private struct TrainProposalChip: View {
    let entry: TrainAfterEntry
    let dim: Bool

    var body: some View {
        let s = entry.session
        let moved = entry.movedFrom != nil
        let color = TrainRescheduleText.kindColor(s.kind)
        HStack(spacing: 4) {
            Image(systemName: s.isDone ? "checkmark" : TrainRescheduleText.kindSymbol(s.kind)).font(.caption2.weight(.bold))
            Text(s.title).strikethrough(s.isMissed && !moved).lineLimit(1)
            if let from = entry.movedFrom {
                Text("from \(TrainRescheduleText.day(from))").foregroundStyle(.secondary)
            } else if s.isMissed {
                Text("missed").foregroundStyle(Theme.urgent)
            }
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(moved ? Color.white : (s.isMissed ? Color.secondary : Color.primary))
        .background(moved ? color : color.opacity(dim ? 0.08 : 0.14), in: .capsule)
        .overlay { if s.isMissed && !moved { Capsule().stroke(Theme.urgent.opacity(0.6), lineWidth: 1) } }
    }
}

// MARK: - Banner

/// "Missed sessions can still fit" on Train home and the calendar, when the server suggests moves.
struct TrainRescheduleBanner: View {
    let proposal: TrainProposal
    var card = false
    @State private var flow: TrainRescheduleFlow?

    var body: some View {
        Button {
            TrainHaptics.tap()
            flow = TrainRescheduleFlow(proposal: proposal)
        } label: {
            HStack(spacing: 12) {
                TrainIconChip(symbol: "calendar.badge.clock", tint: Theme.urgent, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Missed sessions can still fit").font(.headline).foregroundStyle(.primary)
                    Text(proposal.moves.count == 1
                         ? String(localized: "1 move suggested for this week")
                         : String(localized: "\(proposal.moves.count) moves suggested for this week"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(card ? 14 : 0)
            .background {
                if card { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.background.secondary) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the suggested moves")
        .sheet(item: $flow) { TrainRescheduleSheet(flow: $0) }
    }
}
