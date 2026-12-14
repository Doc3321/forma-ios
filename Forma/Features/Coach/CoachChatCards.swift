import SwiftUI
import UIKit

/// Sport colours and symbols for coach cards.
enum CoachSport {
    static func color(_ sport: String?) -> Color {
        switch sport ?? "" {
        case "basketball": Theme.hoops
        case "run": Theme.run
        case "strength": Theme.strength
        case "ride": Theme.ride
        case "mobility": CoachStyle.sleep
        case "game": Theme.urgent
        default: CoachStyle.accent
        }
    }
    static func symbol(_ sport: String?) -> String { WorkoutDoc.sportSymbol(sport ?? "") }
}

/// A card surface shared by every chat card.
struct CoachCardShell<Content: View>: View {
    var tint: Color = CoachStyle.accent
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 1))
    }
}

/// ✓ / ⚠ / ⛔ rule check line ("HARD_AFTER_GAME · Hard session the day after a game").
struct CoachCheckRow: View {
    let check: CoachCheck

    var body: some View {
        let (symbol, color): (String, Color) = check.ok ? ("checkmark.circle.fill", Theme.ok)
            : check.severity == "block" ? ("xmark.octagon.fill", Theme.urgent)
            : check.severity == "warn" ? ("exclamationmark.triangle.fill", CoachStyle.load)
            : ("info.circle.fill", .secondary)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(check.message).font(.footnote)
                if let r = check.ruleId { Text(verbatim: r).font(.caption2.monospaced()).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(check.ok ? String(localized: "Passed") : check.severity == "block" ? String(localized: "Blocked") : String(localized: "Warning")): \(check.message)"))
    }
}

// MARK: - Session

struct CoachSessionCardView: View {
    @State private var editing: CoachDocBox?
    @State private var watchStatus: String?
    @State private var status: String?
    @State private var detail = false
    /// The session as updated here (e.g. after picking another routine), until the parent passes a new one.
    @State private var updated: CoachSessionView?
    private let original: CoachSessionView

    init(session: CoachSessionView) { original = session }

    private var session: CoachSessionView { updated ?? original }
    private var isPlannedCoach: Bool { session.source == "coach" && (status ?? session.status ?? "Planned") == "Planned" }

    var body: some View {
        let tint = CoachSport.color(session.source == "game" ? "game" : session.sport)
        CoachCardShell(tint: tint) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: CoachSport.symbol(session.sport))
                    .font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(tint, in: .rect(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.displayTitle).font(.headline)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                    if session.isOwnerRoutine {
                        CoachRoutinePicker(session: session, editable: isPlannedCoach) { updated = $0 }
                    }
                    if let focus = session.legFocus { CoachLegFocusLine(focus: focus) }
                    HStack(spacing: 6) {
                        if session.hard { StatusPill(text: String(localized: "Hard"), color: Theme.urgent) }
                        if session.locked { StatusPill(text: String(localized: "Locked"), color: .secondary) }
                        if let s = status ?? session.status, s != "Planned" { StatusPill(text: s, color: s == "Completed" ? Theme.ok : .secondary) }
                    }
                }
            }
            if session.isOwnerRoutine {
                CoachRoutineExercises(templateId: session.templateId)
            }
            if let doc = session.workout, !doc.blocks.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(doc.blocks.prefix(4)) { b in
                        Text("\(WorkoutDocBlock.kindTitle(b.kind)): \(b.steps.prefix(3).map(\.title).joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            HStack(spacing: 8) {
                Button { detail = true } label: { Label(CoachL10n.pick("Details", "פרטים"), systemImage: "info.circle") }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(CoachL10n.pick("Details: \(session.displayTitle)", "פרטים: \(session.displayTitle)")))
                if let doc = session.workout {
                    Button { editing = CoachDocBox(doc: doc) } label: { Label("Open", systemImage: "arrow.up.right.square") }
                        .buttonStyle(.glass)
                        .accessibilityLabel(Text("Open \(session.title)"))
                    if CoachWatchScheduler.isAvailable {
                        Button { Task { watchStatus = await CoachWatchScheduler.schedule(doc, date: session.date) } } label: {
                            Label("Send to watch", systemImage: "applewatch")
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel(Text("Send \(session.title) to Apple Watch"))
                    }
                }
                if session.source == "coach" && (status ?? session.status) == "Planned" {
                    Menu {
                        Button { setStatus("Completed") } label: { Label("Mark done", systemImage: "checkmark") }
                        Button { setStatus("Skipped") } label: { Label("Skip", systemImage: "forward") }
                    } label: { Image(systemName: "ellipsis.circle").padding(6) }
                    .accessibilityLabel(Text("More actions for \(session.title)"))
                }
            }
            .font(.subheadline)
            if let watchStatus { Text(watchStatus).font(.caption).foregroundStyle(.secondary) }
        }
        // The whole card opens the session sheet; its own buttons and menus keep their taps.
        .contentShape(.rect)
        .onTapGesture { detail = true }
        .sheet(item: $editing) { box in
            NavigationStack { WorkoutBuilderView(doc: box.doc, customWorkoutId: session.customWorkoutId, showsClose: true) }
        }
        .sheet(isPresented: $detail) {
            CoachSessionDetailSheet(session: session) { next in
                updated = next
                status = next.status
            }
        }
        .onChange(of: original) { _, _ in updated = nil }
    }

    private var subtitle: String {
        var parts = [CoachStyle.day(session.date)]
        if let t = session.startTime { parts.append(t) }
        if let m = session.minutes { parts.append(String(localized: "\(Int(m.rounded())) min")) }
        if let k = session.km, k > 0 { parts.append("\(k.clean) km") }
        if let p = session.plyoContacts, p > 0 { parts.append(String(localized: "\(p) contacts")) }
        return parts.joined(separator: " · ")
    }

    private func setStatus(_ s: String) {
        Task {
            await Toaster.shared.run(s == "Completed" ? String(localized: "Marked done") : String(localized: "Skipped")) {
                let v = try await CoachAPI.setSessionStatus(session.id, s)
                status = v.status
            }
        }
    }
}

/// Identifiable wrapper so a doc can drive `.sheet(item:)`.
struct CoachDocBox: Identifiable, Hashable {
    let doc: WorkoutDoc
    let id = UUID()
}

// MARK: - Proposal

/// Before → after diff, rule checks, Approve / Edit / Decline, and Undo for 10 minutes after Approve.
struct CoachProposalCardView: View {
    let proposal: CoachProposalView
    var approveTitle: String? = nil
    private var approveText: String { approveTitle ?? CoachL10n.pick("Approve", "אישור") }
    @State private var current: CoachProposalView?
    @State private var busy = false
    @State private var error: String?
    @State private var declining = false
    @State private var editing = false
    @State private var sessionRef: CoachSessionRef?

    private var p: CoachProposalView { current ?? proposal }

    /// The coach session this proposal is about, on the day it sits now (after applying: its new day).
    private var ref: CoachSessionRef? {
        guard let id = p.coachSessionId else { return nil }
        let date = p.state == "Accepted" ? (p.after?.date ?? p.toDate ?? p.sessionDate) : (p.before?.date ?? p.sessionDate ?? p.after?.date)
        guard let date else { return nil }
        return CoachSessionRef(id: id, date: date)
    }

    var body: some View {
        CoachCardShell(tint: p.blocked ? Theme.urgent : CoachStyle.accent) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.title).font(.headline)
                Spacer()
                stateBadge
            }
            if let title = p.sessionTitle ?? p.before?.title ?? p.after?.title {
                Text(title).font(.subheadline.weight(.semibold))
            }
            if let ref {
                Button { sessionRef = ref } label: {
                    HStack(alignment: .center, spacing: 6) {
                        diff
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(CoachL10n.pick("Shows the session's details", "מציג את פרטי האימון")))
            } else {
                diff
            }
            if let e = p.evidence ?? p.reason, !e.isEmpty { Text(e).font(.footnote).foregroundStyle(.secondary) }
            if !p.checks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(p.checks.enumerated()), id: \.offset) { _, c in CoachCheckRow(check: c) }
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
            actions
        }
        .confirmationDialog(CoachL10n.pick("Why not?", "למה לא?"), isPresented: $declining, titleVisibility: .visible) {
            Button(CoachL10n.pick("Not now", "לא עכשיו")) { decline("not_now") }
            Button(CoachL10n.pick("I don't like this workout", "האימון הזה לא מתאים לי")) { decline("dont_like") }
            Button(CoachL10n.pick("I feel fine", "אני מרגיש טוב")) { decline("feel_fine") }
            Button(CoachL10n.pick("Other", "אחר")) { decline("other") }
            Button(CoachL10n.pick("Skip", "דילוג"), role: .cancel) { decline(nil) }
        }
        .sheet(item: $sessionRef) { r in CoachSessionLoaderSheet(id: r.id, date: r.date) }
        .sheet(isPresented: $editing) {
            CoachProposalEditSheet(proposal: p) { updated in current = updated }
                .presentationDetents([.medium, .large])
        }
        .onChange(of: proposal) { _, n in current = n }
    }

    @ViewBuilder private var diff: some View {
        if p.before != nil || p.after != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let b = p.before {
                    Text(b.summary.isEmpty ? (b.title ?? "") : b.summary)
                        .font(.footnote).strikethrough(p.after != nil).foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Before: \(b.summary)"))
                }
                if let a = p.after {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "arrow.turn.down.right").font(.caption).accessibilityHidden(true)
                        Text(a.summary.isEmpty ? (a.title ?? "") : a.summary).font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(CoachStyle.accent)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text("After: \(a.summary)"))
                } else if p.kind == "rest" || p.kind == "skip" {
                    Text("Rest day").font(.footnote.weight(.semibold)).foregroundStyle(CoachStyle.accent)
                }
            }
        }
    }

    @ViewBuilder private var stateBadge: some View {
        switch p.state {
        case "Pending": EmptyView()
        case "Accepted": StatusPill(text: String(localized: "Applied ✓"), color: Theme.ok)
        case "Declined": StatusPill(text: String(localized: "Declined"), color: .secondary)
        case "Reverted": StatusPill(text: String(localized: "Undone"), color: .secondary)
        case "Expired", "Superseded": StatusPill(text: String(localized: "Expired"), color: .secondary)
        case "Failed": StatusPill(text: String(localized: "Failed"), color: Theme.urgent)
        default: StatusPill(text: p.state, color: .secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        if p.isPending {
            HStack(spacing: 8) {
                Button { run { try await CoachAPI.accept(p.id) } } label: { Label(approveText, systemImage: "checkmark") }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                    .disabled(p.blocked)
                    .accessibilityLabel(Text("\(approveText): \(p.title)"))
                    .accessibilityHint(p.blocked ? Text("Blocked by a safety rule") : Text("Applies the change"))
                Button { editing = true } label: { Label(CoachL10n.pick("Edit", "עריכה"), systemImage: "slider.horizontal.3") }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(CoachL10n.pick("Edit: \(p.title)", "עריכה: \(p.title)")))
                Button { declining = true } label: { Label(CoachL10n.pick("Dismiss", "דחייה"), systemImage: "xmark") }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(CoachL10n.pick("Dismiss: \(p.title)", "דחייה: \(p.title)")))
            }
            .font(.subheadline)
            .disabled(busy)
        } else {
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                if p.canUndo(at: ctx.date) {
                    HStack {
                        Button { run { try await CoachAPI.undo(p.id) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.glass)
                            .accessibilityLabel(Text("Undo: \(p.title)"))
                        if let until = p.undoUntil { Text("Undo available \(until.inTime)").font(.caption).foregroundStyle(.secondary) }
                    }
                    .disabled(busy)
                }
            }
        }
    }

    private func decline(_ reason: String?) { run { try await CoachAPI.decline(p.id, reason: reason) } }

    private func run(_ work: @escaping () async throws -> CoachProposalView) {
        busy = true
        error = nil
        Task {
            do {
                current = try await work()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch let e as APIError {
                error = e.message
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Edit a proposal: the new date (moves, new sessions, weeks) and/or the dose factor (shorten). Saving re-validates.
struct CoachProposalEditSheet: View {
    let proposal: CoachProposalView
    var onSaved: (CoachProposalView) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var factor = 0.8
    @State private var busy = false
    @State private var error: String?

    private var editsDate: Bool { ["move", "new_session", "week", "swap_sport", "make_harder"].contains(proposal.kind) || proposal.toDate != nil }
    private var editsFactor: Bool { proposal.kind == "shorten" || proposal.factor != nil }

    var body: some View {
        NavigationStack {
            Form {
                if editsDate {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                if editsFactor {
                    Section {
                        Slider(value: $factor, in: 0.3...1.0, step: 0.05) { Text("Length") }
                            .accessibilityValue(Text("\(Int((factor * 100).rounded())) percent"))
                    } header: { Text("Length: \(Int((factor * 100).rounded()))%") }
                }
                if !editsDate && !editsFactor {
                    Text("This change has nothing to adjust. Decline it and ask the coach for something else.").foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(Theme.urgent) }
            }
            .navigationTitle("Edit change")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(busy || (!editsDate && !editsFactor))
                }
            }
            .onAppear {
                if let d = (proposal.toDate ?? proposal.sessionDate).flatMap(DateOnly.parse) { date = d }
                factor = proposal.factor ?? 0.8
            }
        }
    }

    private func save() {
        busy = true
        Task {
            do {
                let body = CoachProposalEditBody(toDate: editsDate ? DateOnly.string(date) : nil, factor: editsFactor ? factor : nil, doc: nil)
                onSaved(try await CoachAPI.edit(proposal.id, body))
                dismiss()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - Week

/// 7-day strip coloured by sport (hard days marked); tap a day to expand. Approve week accepts the proposal.
struct CoachWeekCardView: View {
    let proposal: CoachProposalView?
    let week: CoachWeekView
    @State private var expanded: String?
    /// Sessions changed here (another routine picked), by id.
    @State private var overrides: [String: CoachSessionView] = [:]
    @State private var detail: CoachSessionView?

    /// Routines can be swapped once the week is real: no proposal, or one that's been applied.
    private var canEditRoutines: Bool { proposal == nil || proposal?.state == "Accepted" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CoachCardShell {
                HStack {
                    Text("Week of \(CoachStyle.day(week.start))").font(.headline)
                    Spacer()
                    if let m = week.totalMinutes { Text(Durations.short(minutes: m)).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary) }
                }
                HStack(spacing: 4) {
                    ForEach(week.days) { d in dayCell(d) }
                }
                if let open = expanded, let day = week.days.first(where: { $0.date == open }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CoachStyle.day(day.date)).font(.subheadline.weight(.semibold))
                        if day.sessions.isEmpty { Text("Rest").font(.footnote).foregroundStyle(.secondary) }
                        ForEach(day.sessions) { original in
                            let s = overrides[original.id] ?? original
                            VStack(alignment: .leading, spacing: 3) {
                                Button { detail = s } label: {
                                    HStack(spacing: 8) {
                                        Circle().fill(CoachSport.color(s.source == "game" ? "game" : s.sport)).frame(width: 8, height: 8).accessibilityHidden(true)
                                        Text(s.displayTitle).font(.footnote).multilineTextAlignment(.leading)
                                        Spacer()
                                        if let m = s.minutes { Text(CoachL10n.pick("\(Int(m.rounded())) min", "\(Int(m.rounded())) דק׳")).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                                        if s.hard { Image(systemName: "flame.fill").font(.caption).foregroundStyle(Theme.urgent).accessibilityLabel(Text(CoachL10n.pick("Hard", "קשה"))) }
                                        Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(Text(CoachL10n.pick("Shows the session's details", "מציג את פרטי האימון")))
                                if s.isOwnerRoutine {
                                    CoachRoutinePicker(session: s, editable: canEditRoutines && s.source == "coach" && (s.status ?? "Planned") == "Planned") { overrides[original.id] = $0 }
                                        .padding(.leading, 16)
                                }
                                if let focus = s.legFocus { CoachLegFocusLine(focus: focus).padding(.leading, 16) }
                            }
                        }
                    }
                }
                if let h = week.hardDays { Text("\(h) hard days").font(.caption).foregroundStyle(.secondary) }
                ForEach(Array(week.dropped.enumerated()), id: \.offset) { _, d in
                    Label("\(d.title): \(d.reason)", systemImage: "minus.circle").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(week.checks.enumerated()), id: \.offset) { _, c in CoachCheckRow(check: c) }
            }
            if let proposal { CoachProposalCardView(proposal: proposal, approveTitle: CoachL10n.pick("Approve week", "אישור השבוע")) }
        }
        // A week still waiting for approval isn't saved yet: its sessions open read-only.
        .sheet(item: $detail) { s in
            CoachSessionDetailSheet(session: s, preview: !canEditRoutines) { overrides[s.id] = $0 }
        }
    }

    private func dayCell(_ d: CoachWeekDay) -> some View {
        let date = API.parseDate(d.date)
        let hard = d.sessions.contains(where: \.hard)
        return Button {
            withAnimation(.snappy) { expanded = expanded == d.date ? nil : d.date }
        } label: {
            VStack(spacing: 4) {
                Text(date?.formatted(.dateTime.weekday(.narrow)) ?? "").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                VStack(spacing: 2) {
                    if d.sessions.isEmpty {
                        Capsule().fill(Color.secondary.opacity(0.2)).frame(height: 6)
                    }
                    ForEach(d.sessions.prefix(3)) { s in
                        Capsule().fill(CoachSport.color(s.source == "game" ? "game" : s.sport).opacity(s.hard ? 1 : 0.5)).frame(height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                Image(systemName: "flame.fill").font(.system(size: 9)).foregroundStyle(Theme.urgent).opacity(hard ? 1 : 0)
            }
            .padding(.vertical, 6).padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(expanded == d.date ? CoachStyle.accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(date?.formatted(.dateTime.weekday(.wide)) ?? d.date): \(d.sessions.isEmpty ? String(localized: "rest") : d.sessions.map(\.title).joined(separator: ", "))\(hard ? String(localized: ", hard") : "")"))
        .accessibilityHint(Text("Shows the day's sessions"))
    }
}

// MARK: - Workout

/// A composed WorkoutDoc: blocks, doses, estimate and issues; Save to library · Schedule · Start now · Edit in
/// builder · Send to Apple Watch.
struct CoachWorkoutCardView: View {
    let card: CoachWorkoutCard
    @State private var savedId: String?
    @State private var busy = false
    @State private var scheduling = false
    @State private var scheduleDate = Date()
    @State private var scheduled: CoachProposalView?
    @State private var editing: CoachDocBox?
    @State private var watchStatus: String?
    @State private var error: String?

    private var doc: WorkoutDoc { card.workout }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CoachCardShell(tint: CoachSport.color(doc.sport)) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: CoachSport.symbol(doc.sport))
                        .font(.title3).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(CoachSport.color(doc.sport), in: .rect(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doc.name.isEmpty ? String(localized: "Workout") : doc.name).font(.headline)
                        Text(estimateLine).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                ForEach(doc.blocks) { b in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(blockTitle(b)).font(.caption.weight(.bold)).foregroundStyle(.secondary).textCase(.uppercase)
                        ForEach(b.steps) { s in
                            HStack(alignment: .firstTextBaseline) {
                                Text(s.repeats.map { "\($0)× \(s.title)" } ?? s.title).font(.footnote)
                                Spacer(minLength: 8)
                                Text(s.dose.label).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                ForEach(Array(card.issues.enumerated()), id: \.offset) { _, i in
                    Label(i.message, systemImage: i.isError ? "xmark.octagon" : "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(i.isError ? Theme.urgent : CoachStyle.load)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
                actions
                if let watchStatus { Text(watchStatus).font(.caption).foregroundStyle(.secondary) }
            }
            if let scheduled { CoachProposalCardView(proposal: scheduled) }
        }
        .sheet(item: $editing) { box in
            NavigationStack { WorkoutBuilderView(doc: box.doc, customWorkoutId: savedId ?? card.customWorkoutId, showsClose: true) }
        }
        .sheet(isPresented: $scheduling) {
            NavigationStack {
                Form { DatePicker("Day", selection: $scheduleDate, in: Date()..., displayedComponents: .date) }
                    .navigationTitle("Schedule")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scheduling = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("Propose") { schedule() } }
                    }
            }
            .presentationDetents([.medium])
        }
    }

    private var estimateLine: String {
        var parts = [WorkoutDoc.sportTitle(doc.sport)]
        if let m = card.estimate?.minutes ?? doc.estMinutes.map(Double.init) { parts.append(String(localized: "\(Int(m.rounded())) min")) }
        if let l = card.estimate?.load { parts.append(String(localized: "load \(Int(l.rounded()))")) }
        if let c = card.estimate?.contacts, c > 0 { parts.append(String(localized: "\(c) contacts")) }
        return parts.joined(separator: " · ")
    }

    private func blockTitle(_ b: WorkoutDocBlock) -> String {
        var t = WorkoutDocBlock.kindTitle(b.kind)
        if let r = b.repeats, r > 1 { t += " ×\(r)" }
        return t
    }

    private var hasErrors: Bool { card.issues.contains(where: \.isError) }

    @ViewBuilder private var actions: some View {
        let saved = savedId ?? card.customWorkoutId
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actionButtons(saved) }
            VStack(alignment: .leading, spacing: 8) { actionButtons(saved) }
        }
        .font(.subheadline)
        .disabled(busy)
    }

    @ViewBuilder private func actionButtons(_ saved: String?) -> some View {
        Button { save() } label: { Label(saved == nil ? String(localized: "Save") : String(localized: "Saved"), systemImage: saved == nil ? "tray.and.arrow.down" : "checkmark") }
            .buttonStyle(.glass)
            .disabled(saved != nil || hasErrors)
            .accessibilityLabel(Text("Save \(doc.name) to your library"))
        Button { scheduling = true } label: { Label("Schedule", systemImage: "calendar.badge.plus") }
            .buttonStyle(.glass)
            .disabled(hasErrors)
            .accessibilityLabel(Text("Schedule \(doc.name)"))
        Button { startNow() } label: { Label("Start now", systemImage: "play.fill") }
            .buttonStyle(.glassProminent).tint(CoachSport.color(doc.sport))
            .disabled(hasErrors)
            .accessibilityLabel(Text("Start \(doc.name) now"))
        Menu {
            Button { editing = CoachDocBox(doc: doc) } label: { Label("Edit in builder", systemImage: "slider.horizontal.3") }
            if CoachWatchScheduler.isAvailable {
                Button { Task { watchStatus = await CoachWatchScheduler.schedule(doc, date: DateOnly.today) } } label: {
                    Label("Send to Apple Watch", systemImage: "applewatch")
                }
            }
        } label: { Image(systemName: "ellipsis.circle").padding(6) }
        .accessibilityLabel(Text("More actions for \(doc.name)"))
    }

    @discardableResult
    private func ensureSaved() async throws -> String {
        if let id = savedId ?? card.customWorkoutId { return id }
        let v = try await CoachAPI.createCustom(doc, clientId: clientId())
        savedId = v.id
        return v.id
    }

    private func save() {
        busy = true
        Task {
            await Toaster.shared.run(String(localized: "Saved to your workouts")) { _ = try await ensureSaved() }
            busy = false
        }
    }

    private func schedule() {
        scheduling = false
        busy = true
        Task {
            do { scheduled = try await CoachAPI.schedule(doc, date: DateOnly.string(scheduleDate)) } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    /// Start now: save, compile into today's native session (strength routine / Hoops workout / run), done.
    private func startNow() {
        busy = true
        Task {
            await Toaster.shared.run(String(localized: "Added to today. Start it from Today or Train.")) {
                let id = try await ensureSaved()
                _ = try await CoachAPI.compile(id, date: DateOnly.today)
            }
            busy = false
        }
    }
}
