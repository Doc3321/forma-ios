import SwiftUI

private struct TrainOccurrenceBody: Encodable {
    let entryId: String
    let plannedFor: String
    let action: String
    let date: String?
}

enum TrainCalendarAPI {
    static func path(from: String, to: String) -> String {
        "/api/training/calendar?from=\(from)&to=\(to)&tz=\(TimeZone.current.secondsFromGMT() / 60)&today=\(DateOnly.today)"
    }

    /// skip | move | complete | uncomplete | restore | unschedule | reset
    @MainActor
    static func act(_ item: TrainCalendarItem, _ action: String, date: String? = nil) async -> Bool {
        guard let entryId = item.entryId else { return false }
        var ok = false
        await Toaster.shared.run(nil) {
            try await API.shared.post("/api/training/occurrences",
                                      TrainOccurrenceBody(entryId: entryId, plannedFor: item.plannedFor, action: action, date: date))
            ok = true
        }
        return ok
    }
}

/// Starts a workout when shown, then becomes the logger (so any list row can link straight to a start).
struct TrainStartView: View {
    let request: TrainStartBody
    private enum Phase { case starting, started, failed }
    @State private var phase: Phase = .starting

    var body: some View {
        Group {
            switch phase {
            case .starting: ProgressView("Starting…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .started: TrainActiveWorkoutView()
            case .failed:
                ContentUnavailableView {
                    Label("Couldn't start the workout", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try again") { phase = .starting }.buttonStyle(.glassProminent).tint(Theme.strength)
                }
            }
        }
        .task(id: phase == .starting) {
            guard phase == .starting else { return }
            phase = await TrainStarter.start(request) ? .started : .failed
        }
    }
}

// MARK: - Calendar

/// Planned and completed training, week by week, across every sport (web: /train/calendar).
struct TrainCalendarView: View {
    @State private var weekStart = TrainDates.weekStart(DateOnly.today)
    @State private var selected = DateOnly.today
    @State private var items: Resource<[TrainCalendarItem]>
    @State private var schedules = Resource<[TrainSchedule]>("/api/training/schedules")
    @State private var reschedule = Resource<TrainProposal>(TrainRescheduleAPI.proposalPath)

    /// True when this is the root of the Plan tab (titled "Plan" rather than "Calendar").
    private let planTab: Bool

    init(planTab: Bool = false) {
        self.planTab = planTab
        let start = TrainDates.weekStart(DateOnly.today)
        _items = State(initialValue: Resource(TrainCalendarAPI.path(from: start, to: TrainDates.addDays(start, 6))))
    }

    private var days: [String] { (0..<7).map { TrainDates.addDays(weekStart, $0) } }

    var body: some View {
        let list = items.value ?? []
        let counted = list.filter(\.counts)
        let done = counted.filter(\.isDone).count
        let active = (schedules.value ?? []).filter(\.isActive)
        // Coach-plan users already have a week (coach sessions and games): don't nag them to set up a schedule.
        let hasCoachPlan = list.contains { $0.source == "plan" || $0.source == "game" }
        ScrollViewReader { proxy in
            List {
                if let p = reschedule.value, !p.moves.isEmpty {
                    Section { TrainRescheduleBanner(proposal: p) }
                }
                if schedules.value != nil && active.isEmpty && items.value != nil && !hasCoachPlan {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("No weekly plan yet", systemImage: "calendar").font(.headline)
                            Text("Everything you log still shows here. Add a schedule to see planned sessions too.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            NavigationLink { TrainSchedulesView() } label: { Text("Set up a schedule").font(.subheadline.weight(.semibold)) }
                                .tint(Theme.strength)
                        }
                    }
                }

                Section {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.glass).accessibilityLabel("Previous week")
                        Spacer()
                        Button { shift(0) } label: {
                            VStack(spacing: 1) {
                                Text("\(TrainDates.format(weekStart, .dateTime.day().month(.abbreviated))) – \(TrainDates.format(TrainDates.addDays(weekStart, 6), .dateTime.day().month(.abbreviated)))")
                                    .font(.headline)
                                if !counted.isEmpty {
                                    Text("\(done) of \(counted.count) done").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Go to this week")
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.glass).accessibilityLabel("Next week")
                    }
                    if items.value == nil && items.error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        TrainWeekStrip(days: days, items: list, selected: selected) { day in
                            selected = day
                            withAnimation { proxy.scrollTo(day, anchor: .top) }
                        }
                        TrainCalendarLegend()
                    }
                }

                if let e = items.error { Section { ErrorBanner(text: e) } }

                let unplaced = list.filter(\.isUnplaced)
                if !unplaced.isEmpty {
                    Section("Any day this week") {
                        ForEach(unplaced) { item in TrainPlanRow(item: item) }
                    }
                }

                if items.value != nil {
                    ForEach(days, id: \.self) { day in
                        let dayItems = list.filter { $0.date == day && !$0.isUnplaced }.sorted { $0.position < $1.position }
                        Section {
                            if dayItems.isEmpty {
                                Text("Nothing planned").foregroundStyle(.secondary)
                            } else {
                                ForEach(dayItems) { item in TrainPlanRow(item: item) }
                            }
                        } header: {
                            HStack {
                                Text(TrainDates.format(day, .dateTime.weekday(.wide).day().month(.abbreviated)))
                                Spacer()
                                if day == DateOnly.today { Text("Today").foregroundStyle(Theme.strength) }
                            }
                            .foregroundStyle(day == selected ? Theme.strength : .secondary)
                        }
                        .id(day)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle(planTab ? CoachL10n.pick("Plan", "תוכנית") : String(localized: "Calendar"))
        .toolbar {
            if planTab {
                // Start a new goal from the plan: the coach re-plans the coming weeks around it.
                ToolbarItem(placement: .topBarLeading) { NewGoalButton() }
            }
            if !active.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        if active.count == 1, let s = active.first { TrainScheduleEditorLoader(id: s.id) } else { TrainSchedulesView() }
                    } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("Edit schedule")
                }
            }
        }
        .live(every: 60) {
            await items.load()
            await schedules.load()
            reschedule.path = TrainRescheduleAPI.proposalPath
            await reschedule.load()
        }
        .trainRescheduleHost()
    }

    private func shift(_ delta: Int) {
        weekStart = delta == 0 ? TrainDates.weekStart(DateOnly.today) : TrainDates.addDays(weekStart, delta * 7)
        selected = delta == 0 ? DateOnly.today : weekStart
        items.path = TrainCalendarAPI.path(from: weekStart, to: TrainDates.addDays(weekStart, 6))
        TrainHaptics.tick()
        Task { await items.load() }
    }
}

/// What the bars in the week strip mean.
struct TrainCalendarLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            swatch(Theme.strength, "Done")
            swatch(Theme.strength.opacity(0.3), "Planned")
            HStack(spacing: 5) {
                Capsule().fill(Theme.strength.opacity(0.3)).overlay(Capsule().stroke(Theme.urgent, lineWidth: 1.5)).frame(width: 14, height: 6)
                Text("Missed")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private func swatch(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 14, height: 6)
            Text(label)
        }
    }
}

/// Seven days with a bar per session (done solid, planned faint, missed outlined).
struct TrainWeekStrip: View {
    let days: [String]
    let items: [TrainCalendarItem]
    let selected: String
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let dayItems = items.filter { $0.date == day && !$0.isUnplaced }
                let isSelected = day == selected
                let isToday = day == DateOnly.today
                Button { onSelect(day) } label: {
                    VStack(spacing: 4) {
                        Text(TrainDates.format(day, .dateTime.weekday(.narrow)))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(TrainDates.format(day, .dateTime.day()))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(isSelected ? Color.white : (isToday ? Theme.strength : .primary))
                            .frame(width: 32, height: 32)
                            .background(isSelected ? Theme.strength : Color.clear, in: .circle)
                        VStack(spacing: 2) {
                            ForEach(dayItems.prefix(3)) { i in
                                Capsule()
                                    .fill(bar(i))
                                    .overlay { if i.state == "missed" { Capsule().stroke(Theme.urgent, lineWidth: 1.2) } }
                                    .frame(width: 18, height: 5)
                            }
                        }
                        .frame(height: 19, alignment: .top)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(TrainDates.format(day, .dateTime.weekday(.wide).day())), \(dayItems.count) sessions")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func bar(_ i: TrainCalendarItem) -> Color {
        let color = TrainText.sportColor(i.isRest ? "Rest" : i.type)
        if i.isDone { return color }
        if ["skipped", "replaced"].contains(i.state) || i.isRest { return Color.secondary.opacity(0.35) }
        return color.opacity(0.3)
    }
}

/// One session in a day list; opens its page, with quick skip / move / done in the context menu.
struct TrainPlanRow: View {
    let item: TrainCalendarItem
    @Environment(\.trainMarkMissed) private var markMissed

    private var pillText: String {
        if item.state == "skipped" && item.missReason != nil {
            return item.isExcused ? String(localized: "Excused") : String(localized: "Missed")
        }
        return TrainText.planState(item.state)
    }

    private var pillColor: Color {
        if item.state == "skipped" && item.missReason != nil { return item.isExcused ? Theme.waiting : Theme.urgent }
        return TrainText.planStateColor(item.state)
    }

    var body: some View {
        NavigationLink { TrainPlanItemView(item: item) } label: {
            HStack(spacing: 12) {
                TrainIconChip(symbol: TrainText.sportSymbol(item.isRest ? "Rest" : item.type), tint: TrainText.sportColor(item.isRest ? "Rest" : item.type), size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.isRest ? (item.name.isEmpty ? String(localized: "Recovery day") : item.name) : item.name)
                        .font(.headline)
                        .strikethrough(["skipped", "moved", "replaced"].contains(item.state))
                        .lineLimit(2)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if !item.isRest { StatusPill(text: pillText, color: pillColor) }
            }
            .opacity(item.state == "moved" ? 0.65 : 1)
        }
        .contextMenu { TrainPlanActions(item: item) }
        .swipeActions(edge: .leading) {
            if let target = item.missTarget, let markMissed {
                Button { markMissed(target) } label: { Label("Missed", systemImage: "xmark.circle") }
                    .tint(Theme.urgent)
            }
        }
    }

    private var detail: String {
        var parts: [String] = []
        if item.state == "skipped", let reason = TrainRescheduleText.missReason(item.missReason) {
            parts.append(item.isExcused ? String(localized: "\(reason) · doesn't count against you") : reason)
        }
        if item.isOptional { parts.append(String(localized: "Optional")) }
        if let m = item.minutes ?? item.plannedMinutes { parts.append((item.minutesEstimated ?? false) ? "~\(m) min" : "\(m) min") }
        if item.state == "moved", let to = item.movedTo { parts.append(String(localized: "Moved to \(TrainDates.format(to, .dateTime.weekday(.abbreviated)))")) }
        if let from = item.movedFrom { parts.append(String(localized: "Moved from \(TrainDates.format(from, .dateTime.weekday(.abbreviated)))")) }
        if let label = item.weekLabel { parts.append(label) }
        if let r = item.replacedBy { parts.append(String(localized: "Replaced by \(r)")) }
        return parts.joined(separator: " · ")
    }
}

/// Occurrence actions shared by the context menu and the session page.
private struct TrainPlanActions: View {
    let item: TrainCalendarItem
    var onDone: (() -> Void)? = nil
    @Environment(\.trainMarkMissed) private var markMissed

    private var logged: Bool {
        item.workoutId != nil || (item.hoopsSessionId != nil && (item.source != "hoops" || !["planned", "missed", "skipped", "moved"].contains(item.state)))
    }
    private var editable: Bool { item.source == "schedule" && !item.isRest && item.entryId != nil }
    private var canChange: Bool { editable && !logged && (item.state == "planned" || item.state == "missed") }

    var body: some View {
        if editable {
            if canChange && (item.flexible ?? false) {
                Button { run("unschedule") } label: { Label("Not this day", systemImage: "calendar.badge.minus") }
                Button { run("skip") } label: { Label("Cancel this week", systemImage: "minus.circle") }
            } else if canChange {
                if let target = item.missTarget, let markMissed {
                    Button { markMissed(target) } label: { Label("Missed", systemImage: "xmark.circle") }
                }
                Button { run("skip") } label: { Label("Skip", systemImage: "minus.circle") }
                Menu {
                    ForEach(moveDays, id: \.self) { d in
                        Button(TrainDates.format(d, .dateTime.weekday(.wide).day().month(.abbreviated))) { run("move", date: d) }
                            .disabled(d == item.date)
                    }
                } label: { Label("Move to…", systemImage: "arrow.left.arrow.right") }
                Button { run("complete") } label: { Label("Mark done", systemImage: "checkmark.circle") }
            }
            if item.manuallyCompleted == true {
                Button { run("uncomplete") } label: { Label("Mark not done", systemImage: "circle") }
            }
            if item.state == "skipped" && !logged {
                Button { run(item.flexible == true ? "restore" : "reset") } label: {
                    if item.missReason != nil {
                        Label("Undo missed", systemImage: "arrow.uturn.backward")
                    } else {
                        Label("Undo skip", systemImage: "arrow.uturn.backward")
                    }
                }
            }
            if (item.movedFrom != nil || item.state == "moved") && !logged {
                Button { run("reset") } label: {
                    Label("Move back to \(TrainDates.format(item.plannedFor, .dateTime.weekday(.abbreviated)))", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    private var moveDays: [String] {
        let start = TrainDates.weekStart(item.plannedFor)
        return (0..<14).map { TrainDates.addDays(start, $0) }
    }

    private func run(_ action: String, date: String? = nil) {
        Task { if await TrainCalendarAPI.act(item, action, date: date) { onDone?() } }
    }
}

/// A planned session's page: details, the primary action (start, resume, view) and plan changes.
struct TrainPlanItemView: View {
    let item: TrainCalendarItem
    @Environment(\.dismiss) private var dismiss
    @State private var coachSession: CoachSessionRef?

    private var isDone: Bool { item.isDone }
    private var logged: Bool { item.workoutId != nil || item.hoopsSessionId != nil && !["planned", "missed", "skipped", "moved"].contains(item.state) }
    private var canStart: Bool { !item.isRest && !logged && ["planned", "missed"].contains(item.state) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if !item.isRest { StatusPill(text: TrainText.planState(item.state), color: TrainText.planStateColor(item.state)) }
                        Text(TrainDates.format(item.date, .dateTime.weekday(.wide).day().month(.abbreviated))).foregroundStyle(.secondary)
                    }
                    if let m = item.minutes ?? item.plannedMinutes {
                        Label((item.minutesEstimated ?? false) ? "About \(m) min" : "\(m) min", systemImage: "clock")
                    }
                    if item.state == "skipped", let r = TrainRescheduleText.missReason(item.missReason) {
                        Label(item.isExcused ? String(localized: "Missed: \(r) (excused)") : String(localized: "Missed: \(r)"),
                              systemImage: item.isExcused ? "cross.case" : "xmark.circle")
                    }
                    if let from = item.movedFrom {
                        Label(String(localized: "Moved from \(TrainDates.format(from, .dateTime.weekday(.wide).day()))"), systemImage: "arrow.right")
                    }
                    if let s = item.scheduleName { Label(s, systemImage: "calendar") }
                    if let w = item.week { Label(item.weekLabel.map { "Week \(w) · \($0)" } ?? "Week \(w)", systemImage: "number") }
                    if item.deload == true { Label("Deload week", systemImage: "arrow.down.right") }
                    if item.manuallyCompleted == true { Text("Ticked off without logging.").font(.caption).foregroundStyle(.secondary) }
                    if let g = item.goal { Text("Goal: \(g)").font(.subheadline) }
                    if let n = item.notes { Text(n).font(.subheadline).foregroundStyle(.secondary) }
                }
            }

            Section { primary }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

            // Coach plan sessions: the full content, why it's there, and move / skip / ask the coach.
            if item.source == "plan", let sid = item.sessionId {
                Section {
                    Button { coachSession = CoachSessionRef(id: sid, date: item.date) } label: {
                        Label(CoachL10n.pick("Session details and coach", "פרטי האימון והמאמן"), systemImage: "sparkles")
                    }
                }
            }

            Section { TrainPlanActions(item: item) { dismiss() } }

            Section {
                if item.source == "schedule", let id = item.scheduleId {
                    NavigationLink { TrainScheduleEditorLoader(id: id) } label: { Label("Edit schedule", systemImage: "pencil") }
                }
                if let t = item.templateId, item.type != "Basketball", item.source != "log" {
                    NavigationLink { TrainTemplateLoaderView(id: t) } label: { Label("Open routine", systemImage: "dumbbell") }
                }
                if item.type == "Basketball" {
                    NavigationLink { HoopsHomeView() } label: { Label("Open in Hoops", systemImage: "basketball") }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(item.isRest ? (item.name.isEmpty ? String(localized: "Recovery day") : item.name) : item.name)
        .navigationBarTitleDisplayMode(.inline)
        .trainRescheduleHost()
        .sheet(item: $coachSession) { r in CoachSessionLoaderSheet(id: r.id, date: r.date) }
    }

    @ViewBuilder
    private var primary: some View {
        if item.state == "inProgress" {
            NavigationLink { TrainActiveWorkoutView() } label: { primaryLabel("Resume", "play.fill") }
        } else if let w = item.workoutId {
            NavigationLink { TrainWorkoutDetailView(id: w) } label: { primaryLabel("View workout", "list.bullet.clipboard") }
        } else if item.type == "Basketball" {
            NavigationLink { HoopsHomeView() } label: { primaryLabel(isDone ? "View session" : "Open in Hoops", "basketball.fill") }
        } else if item.type == "Running" || item.source == "coach" {
            NavigationLink { RunHomeView() } label: { primaryLabel(isDone ? "View run" : "Open in Run", "figure.run") }
        } else if canStart {
            NavigationLink {
                TrainStartView(request: TrainStartBody(templateId: item.templateId, name: item.templateId == nil ? item.name : nil,
                                                       scheduleEntryId: item.source == "schedule" ? item.entryId : nil,
                                                       plannedFor: item.source == "schedule" ? item.plannedFor : nil,
                                                       coachSessionId: item.source == "plan" ? item.sessionId : nil))
            } label: { primaryLabel("Start", "play.fill") }
        }
    }

    private func primaryLabel(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(TrainText.sportColor(item.type).gradient, in: .capsule)
    }
}

/// This week on the Train home: strip, the selected day's sessions and progress (web: training/week-plan.tsx).
struct TrainWeekPlanSection: View {
    @State private var items: Resource<[TrainCalendarItem]>
    @State private var selected = DateOnly.today
    private let weekStart: String

    init() {
        let start = TrainDates.weekStart(DateOnly.today)
        weekStart = start
        _items = State(initialValue: Resource(TrainCalendarAPI.path(from: start, to: TrainDates.addDays(start, 6))))
    }

    var body: some View {
        let list = items.value ?? []
        let counted = list.filter(\.counts)
        let done = counted.filter(\.isDone).count
        Section {
            // The strip is always there, so it carries the loader (modifiers on a Section reach every row).
            TrainWeekStrip(days: (0..<7).map { TrainDates.addDays(weekStart, $0) }, items: list, selected: selected) { selected = $0 }
                .live(items, every: 60)
            if items.value != nil {
                let dayItems = list.filter { $0.date == selected && !$0.isUnplaced }.sorted { $0.position < $1.position }
                if dayItems.isEmpty {
                    Text("Nothing planned").foregroundStyle(.secondary)
                } else {
                    ForEach(dayItems) { TrainPlanRow(item: $0) }
                }
                // Flexible sessions are keyed by the server's Sunday "flex week", not the Monday display week.
                ForEach(list.filter { $0.isUnplaced && $0.plannedFor == TrainDates.flexWeek(DateOnly.today) }) { TrainPlanRow(item: $0) }
            } else if let e = items.error {
                Text(e).font(.footnote).foregroundStyle(Theme.urgent)
            }
            NavigationLink { TrainCalendarView() } label: {
                Label("Calendar", systemImage: "calendar").foregroundStyle(Theme.strength)
            }
        } header: {
            Label("This week", systemImage: "calendar")
        } footer: {
            if !counted.isEmpty { Text("\(done) of \(counted.count) done") }
        }
    }
}
