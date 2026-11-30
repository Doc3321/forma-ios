import SwiftUI
import UIKit

// The shared training calendar in the Basketball context (web: /hoops/plan → CalendarView context="hoops").
// GET /api/training/calendar?from&to&tz&today, with skip / move / done through POST /api/training/occurrences
// (schedule sessions) or POST /api/hoops/occurrences (days of the older Hoops-only plan).

/// What a practice or game logger opens with (from a planned day, or editing a logged one).
struct HoopsPracticePrefill: Hashable {
    var kind = "TeamPractice"
    var date: String? = nil
    var planned: String? = nil
    var title: String? = nil
    var minutes: Int? = nil
    var entry: String? = nil
    var slot: String? = nil
    var session: String? = nil
    var format: String? = nil
    var goal: String? = nil
    var notes: String? = nil
}

enum HoopsPlanOutcome {
    case session(String)
    case practice(HoopsPracticePrefill)
    case message(String)
}

@MainActor
enum HoopsPlanActions {
    static func isPractice(_ i: HoopsCalendarItem) -> Bool {
        i.isBasketball && i.hoopsTemplateId == nil && (i.hoopsKind == "TeamPractice" || i.hoopsKind == "Game")
    }

    /// "Start", "Log", "Resume" or nothing, like the web's primary action.
    static func primaryAction(_ i: HoopsCalendarItem) -> String? {
        if (i.isRest ?? false) || i.source == "log" { return nil }
        if i.planState == "inProgress" { return String(localized: "Resume") }
        guard i.planState == "planned" || i.planState == "missed" else { return nil }
        if i.date > DateOnly.today { return nil }
        guard i.isBasketball else { return nil }
        if (i.flexible ?? false) && isPractice(i) { return String(localized: "Log game") }
        return isPractice(i) ? String(localized: "Log") : String(localized: "Start")
    }

    /// Starting or opening a planned basketball day: workouts record live, practices and games open the logger.
    static func start(_ item: HoopsCalendarItem) -> HoopsPlanOutcome {
        if let sid = item.hoopsSessionId, item.planState == "inProgress" || item.isDone {
            return isPractice(item) ? .practice(HoopsPracticePrefill(kind: item.hoopsKind ?? "TeamPractice", session: sid)) : .session(sid)
        }
        if item.workoutId != nil || !item.isBasketball {
            return .message(String(localized: "Start gym and running sessions from Train."))
        }
        let schedule = item.source == "schedule" ? item.entryId : nil
        let slot = item.source == "hoops" ? item.entryId : nil
        let placeholder = item.source == "hoops" ? item.sessionId : nil
        let flexible = item.flexible ?? false
        if item.hoopsTemplateId == nil {
            var p = HoopsPracticePrefill(kind: item.hoopsKind == "Game" || flexible ? "Game" : "TeamPractice", date: item.date,
                                         planned: flexible ? item.date : item.plannedDay, title: item.name, minutes: item.minutes,
                                         entry: schedule, slot: slot, session: placeholder)
            if flexible {
                p.format = item.variant
                p.title = item.variant == "custom" ? item.customFormat : nil
                p.goal = item.goal
                p.notes = item.notes
            }
            return .practice(p)
        }
        let template = HoopsLibrary.shared.template(item.hoopsTemplateId)
        let id = HoopsStarter.start(template, HoopsStartOptions(
            id: placeholder, planSlotId: slot, scheduleEntryId: schedule, plannedFor: flexible ? item.date : item.plannedDay,
            title: flexible ? (template?.name ?? item.name) : item.name, kind: item.hoopsKind ?? template?.kind ?? "Shooting"))
        return .session(id)
    }

    static func typeColor(_ i: HoopsCalendarItem) -> Color {
        if i.isRest ?? false { return .secondary }
        switch i.type {
        case "Basketball": return Theme.hoops
        case "Running": return Theme.run
        case "Cardio": return Theme.ride
        case "Mobility", "Recovery": return Theme.ride
        case "Rest": return .secondary
        default: return Theme.strength
        }
    }

    static func symbol(_ i: HoopsCalendarItem) -> String {
        if i.isRest ?? false { return "bed.double.fill" }
        switch i.type {
        case "Basketball": return HoopsKindIcon.symbol(i.hoopsKind ?? "Shooting")
        case "Running": return "figure.run"
        case "Cardio": return "heart.fill"
        case "Mobility", "Recovery": return "figure.cooldown"
        default: return "dumbbell.fill"
        }
    }

    static func detail(_ i: HoopsCalendarItem) -> String {
        var parts: [String] = []
        if i.isRest ?? false { return String(localized: "Recovery day") }
        parts.append(i.isBasketball ? HoopsText.kind(i.hoopsKind ?? "Shooting") : i.type)
        if let m = i.minutes ?? i.plannedMinutes { parts.append("\(m) \(String(localized: "min"))") }
        if let from = i.movedFrom { parts.append(HoopsText.fmt(String(localized: "moved from {day}"), ["day": HoopsDay.short(from)])) }
        if let to = i.movedTo { parts.append(HoopsText.fmt(String(localized: "moved to {day}"), ["day": HoopsDay.short(to)])) }
        if i.isOptional ?? false { parts.append(String(localized: "optional")) }
        return parts.joined(separator: " · ")
    }
}

/// One planned or logged session on a day.
struct HoopsPlanRow: View {
    let item: HoopsCalendarItem
    var onSelect: () -> Void
    var onAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    Image(systemName: HoopsPlanActions.symbol(item))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HoopsPlanActions.typeColor(item))
                        .frame(width: 32, height: 32)
                        .background(HoopsPlanActions.typeColor(item).opacity(0.14), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.body.weight(.semibold))
                            .strikethrough(["skipped", "moved", "replaced"].contains(item.planState))
                            .foregroundStyle(["skipped", "moved", "replaced"].contains(item.planState) ? Color.secondary : Color.primary)
                            .lineLimit(2)
                        Text(HoopsPlanActions.detail(item)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let action = HoopsPlanActions.primaryAction(item) {
                Button(action: onAction) {
                    Label(action, systemImage: "play.fill").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .tint(HoopsPlanActions.typeColor(item))
            } else if !(item.isRest ?? false) {
                StatusPill(text: HoopsText.planState(item.planState), color: stateColor)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private var stateColor: Color {
        switch item.planState {
        case "done": return Theme.ok
        case "partial", "inProgress": return Theme.waiting
        case "missed": return Theme.urgent
        default: return .secondary
        }
    }
}

/// Seven day columns; each session is a short bar in its type colour: solid when done, faint when planned,
/// outlined red when missed.
struct HoopsWeekStrip: View {
    let days: [String]
    let items: [HoopsCalendarItem]
    var selected: String? = nil
    var onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { d in
                let list = items.filter { $0.date == d && !($0.isRest ?? false) && !$0.unplaced }
                Button { onSelect(d) } label: {
                    VStack(spacing: 4) {
                        Text(HoopsDay.weekdayShort(d)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text(HoopsDay.dayNumber(d))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(d == DateOnly.today ? Color.white : Color.primary)
                            .frame(width: 30, height: 30)
                            .background(d == DateOnly.today ? Theme.hoops : Color.clear, in: .circle)
                        VStack(spacing: 2) {
                            ForEach(Array(list.prefix(3).enumerated()), id: \.offset) { _, i in
                                let c = HoopsPlanActions.typeColor(i)
                                Capsule()
                                    .fill(i.isDone ? c : c.opacity(0.3))
                                    .overlay(Capsule().stroke(i.planState == "missed" ? Theme.urgent : Color.clear, lineWidth: 1.5))
                                    .frame(width: 18, height: 5)
                            }
                        }
                        .frame(height: 19, alignment: .top)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(selected == d ? Theme.hoops.opacity(0.12) : Color.clear, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(HoopsDay.long(d)), \(list.count)")
            }
        }
    }
}

/// Skip, move, tick off or undo one planned day, and start or open it.
struct HoopsPlanItemSheet: View {
    let item: HoopsCalendarItem
    var onOutcome: (HoopsPlanOutcome) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var moving = false
    @State private var moveTo = Date()
    @State private var busy = false

    private var plannedDate: Date { HoopsDay.date(item.plannedDay) ?? Date() }
    private var canAct: Bool { item.entryId != nil && (item.source == "schedule" || item.source == "hoops") }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: HoopsPlanActions.symbol(item))
                            .foregroundStyle(HoopsPlanActions.typeColor(item))
                            .frame(width: 40, height: 40)
                            .background(HoopsPlanActions.typeColor(item).opacity(0.14), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.headline)
                            Text(HoopsDay.long(item.date)).font(.subheadline).foregroundStyle(.secondary)
                            Text(HoopsPlanActions.detail(item)).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatusPill(text: HoopsText.planState(item.planState))
                    }
                    if let s = item.scheduleName { LabeledContent("Schedule", value: s) }
                    if let g = item.goal, !g.isEmpty { LabeledContent("Goal", value: g) }
                }

                Section {
                    if item.isBasketball, let action = HoopsPlanActions.primaryAction(item) ?? (item.hoopsSessionId != nil ? String(localized: "Open session") : nil) {
                        Button { finish(HoopsPlanActions.start(item)) } label: { Label(action, systemImage: "play.fill") }
                    } else if !item.isBasketball {
                        Text("Gym and running sessions start from Train.").foregroundStyle(.secondary)
                    }
                    if canAct && !(item.isRest ?? false) {
                        if ["planned", "missed"].contains(item.planState) {
                            Button { act("skip") } label: { Label("Skip this day", systemImage: "forward.end") }
                            Button { moving.toggle(); moveTo = plannedDate } label: { Label("Move to another day", systemImage: "calendar") }
                            if moving {
                                DatePicker("New date", selection: $moveTo, in: range, displayedComponents: .date)
                                Button("Move") { act("move", date: DateOnly.string(moveTo)) }.disabled(busy)
                            }
                            if item.source == "schedule" {
                                Button { act("complete") } label: { Label("Mark done", systemImage: "checkmark.circle") }
                            }
                        }
                        if item.manuallyCompleted ?? false {
                            Button { act("uncomplete") } label: { Label("Not done after all", systemImage: "arrow.uturn.backward") }
                        }
                        if ["skipped", "moved"].contains(item.planState) || item.movedFrom != nil {
                            Button { act("reset") } label: { Label("Undo skip or move", systemImage: "arrow.uturn.backward") }
                        }
                    }
                }
                .disabled(busy)
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private var range: ClosedRange<Date> {
        let cal = Calendar.current
        let lo = cal.date(byAdding: .day, value: -14, to: plannedDate) ?? plannedDate
        let hi = cal.date(byAdding: .day, value: 14, to: plannedDate) ?? plannedDate
        return lo...hi
    }

    private func finish(_ outcome: HoopsPlanOutcome) {
        dismiss()
        onOutcome(outcome)
    }

    private func act(_ action: String, date: String? = nil) {
        guard let entry = item.entryId else { return }
        busy = true
        Task {
            await Toaster.shared.run(String(localized: "Plan updated")) {
                if item.source == "hoops" {
                    struct ReqBody: Encodable { let slotId: String; let plannedFor: String; let action: String; let newDate: String?; let clientUpdatedAt: Int64 }
                    let a = action == "move" || action == "skip" || action == "reset" ? action : "reset"
                    try await API.shared.post("/api/hoops/occurrences", ReqBody(slotId: entry, plannedFor: item.plannedDay, action: a, newDate: date,
                                                                              clientUpdatedAt: HoopsStamp.next()))
                } else {
                    struct ReqBody: Encodable { let entryId: String; let plannedFor: String; let action: String; let date: String? }
                    try await API.shared.post("/api/training/occurrences", ReqBody(entryId: entry, plannedFor: item.plannedDay, action: action, date: date))
                }
            }
            busy = false
            dismiss()
        }
    }
}

/// Opens what a plan action produced (a live session, or the practice/game logger).
struct HoopsPlanOutcomeModifier: ViewModifier {
    @Binding var outcome: HoopsPlanOutcome?
    @State private var route: HoopsSessionRoute?
    @State private var practice: HoopsPracticePrefill?

    func body(content: Content) -> some View {
        content
            .hoopsSessionDestination($route)
            .navigationDestination(item: $practice) { p in HoopsPracticeView(prefill: p) }
            .onChange(of: outcomeKey) {
                guard let o = outcome else { return }
                outcome = nil
                switch o {
                case .session(let id): route = HoopsSessionRoute(id: id)
                case .practice(let p): practice = p
                case .message(let m): Toaster.shared.show(m)
                }
            }
    }

    private var outcomeKey: String {
        switch outcome {
        case .session(let id): return "s\(id)"
        case .practice(let p): return "p\(p.hashValue)"
        case .message(let m): return "m\(m)"
        case nil: return ""
        }
    }
}

extension HoopsPracticePrefill: Identifiable {
    var id: Int { hashValue }
}

struct HoopsPlanView: View {
    @State private var weekStart = HoopsDay.weekStart(DateOnly.today)
    @State private var selected = DateOnly.today
    @State private var calendar = Resource<[HoopsCalendarItem]>("")
    @State private var overview = Resource<HoopsOverview>("")
    @State private var acting: HoopsCalendarItem?
    @State private var outcome: HoopsPlanOutcome?

    private var days: [String] { (0..<7).map { HoopsDay.add(weekStart, days: $0) } }
    private var items: [HoopsCalendarItem] { calendar.value ?? [] }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let o = overview.value, !o.hasPlan {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "calendar").font(.title).foregroundStyle(Theme.hoops)
                            Text("Plan your basketball + gym week").font(.title3.weight(.bold))
                            Text("Set up your weekly schedule in Train. Basketball workouts, practices and gym days then show here with their state.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.glass)
                            .accessibilityLabel("Previous week")
                        Spacer()
                        Button { shift(0) } label: {
                            VStack(spacing: 2) {
                                Text("\(HoopsDay.dayMonth(weekStart)) – \(HoopsDay.dayMonth(HoopsDay.add(weekStart, days: 6)))")
                                    .font(.headline)
                                let counted = items.filter(\.counts)
                                if !counted.isEmpty {
                                    Text(HoopsText.fmt(String(localized: "{done} of {planned} done"),
                                                       ["done": "\(counted.filter(\.isDone).count)", "planned": "\(counted.count)"]))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.glass)
                            .accessibilityLabel("Next week")
                    }
                    if calendar.value == nil && calendar.error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        HoopsWeekStrip(days: days, items: items, selected: selected) { d in
                            selected = d
                            withAnimation { proxy.scrollTo(d, anchor: .top) }
                        }
                    }
                    if let e = calendar.error { ErrorBanner(text: e) }
                }

                if let c = overview.value?.competitive {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Weekly competitive session").font(.headline)
                                Text(HoopsText.fmt(String(localized: "Not in “{name}” yet. Add it from Train → Schedule."), ["name": c.scheduleName]))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "trophy.fill").foregroundStyle(Theme.hoops) }
                    }
                }

                ForEach(Array(items.filter(\.unplaced).enumerated()), id: \.offset) { _, item in
                    Section("This week, any day") {
                        HoopsPlanRow(item: item, onSelect: { acting = item }, onAction: { outcome = HoopsPlanActions.start(item) })
                    }
                }

                ForEach(days, id: \.self) { d in
                    let list = items.filter { $0.date == d && !$0.unplaced }
                    Section {
                        if list.isEmpty {
                            Text("Nothing planned").foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(list.enumerated()), id: \.offset) { _, item in
                                HoopsPlanRow(item: item, onSelect: { acting = item }, onAction: { outcome = HoopsPlanActions.start(item) })
                            }
                        }
                    } header: {
                        HStack {
                            Text(HoopsDay.long(d)).foregroundStyle(d == DateOnly.today ? Theme.hoops : Color.secondary)
                            Spacer()
                            if d == DateOnly.today { Text("Today").foregroundStyle(Theme.hoops) }
                        }
                    }
                    .id(d)
                }
            }
        }
        .navigationTitle("Planner")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Today") { shift(0) }
            }
        }
        .sheet(item: $acting) { item in
            HoopsPlanItemSheet(item: item) { outcome = $0 }
                .presentationDetents([.medium, .large])
        }
        .modifier(HoopsPlanOutcomeModifier(outcome: $outcome))
        .live(every: 60) { await load() }
        .onChange(of: weekStart) { Task { await load() } }
    }

    private func shift(_ delta: Int) {
        if delta == 0 {
            weekStart = HoopsDay.weekStart(DateOnly.today)
            selected = DateOnly.today
        } else {
            weekStart = HoopsDay.add(weekStart, days: delta * 7)
            selected = weekStart
        }
    }

    private func load() async {
        let today = DateOnly.today
        calendar.path = "/api/training/calendar?from=\(weekStart)&to=\(HoopsDay.add(weekStart, days: 6))&tz=\(HoopsDay.tz)&today=\(today)"
        overview.path = "/api/hoops/overview?today=\(today)&tz=\(HoopsDay.tz)"
        await calendar.load()
        await overview.load()
        await HoopsLibrary.shared.load()
    }
}

extension HoopsCalendarItem: Identifiable {
    var id: String { "\(source)-\(entryId ?? workoutId ?? hoopsSessionId ?? sessionId ?? name)-\(plannedDay)-\(date)-\(position ?? 0)" }
}
