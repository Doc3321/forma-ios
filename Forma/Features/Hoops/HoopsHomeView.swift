import SwiftUI
import Charts

/// Hoops home (web: /hoops): the running session, today's plan, the week, quick start, last-30-day shooting,
/// consistency, insights, goals, recent sessions and everything else in the area.
struct HoopsHomeView: View {
    @State private var overview = Resource<HoopsOverview>("")
    @State private var library = HoopsLibrary.shared
    @State private var store = HoopsSessionStore.shared
    @State private var route: HoopsSessionRoute?
    @State private var outcome: HoopsPlanOutcome?
    @State private var acting: HoopsCalendarItem?
    @State private var push: HoopsHomeDestination?

    enum HoopsHomeDestination: Hashable { case lab, create, importer, log, practice, game }

    private var templates: [HoopsTemplate] { library.templates ?? [] }
    private var baseline: HoopsTemplate? { templates.first { $0.isAssessment && !$0.isCustom } }
    /// Starred workouts, then the most recently done, one tap from home.
    private var favorites: [HoopsTemplate] {
        let favs = templates.filter(\.favorite)
        let recent = templates.filter { !$0.favorite && $0.lastDoneOn != nil }
            .sorted { ($0.lastDoneOn ?? "") > ($1.lastDoneOn ?? "") }.prefix(3)
        return Array((favs + recent).prefix(4))
    }

    var body: some View {
        List {
            if let running = store.running {
                Section {
                    Button { route = HoopsSessionRoute(id: running.doc.id) } label: { runningBanner(running) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Theme.hoops)
                }
            }

            if let o = overview.value {
                content(o)
            } else if let e = overview.error {
                Section { ErrorBanner(text: e) }
                quickStart
            } else {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                quickStart
            }
        }
        .navigationTitle("Hoops")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CoachAskButton() }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button { push = .lab } label: { Label("Start a saved workout", systemImage: "play.circle") }
                    Button { route = HoopsSessionRoute(id: HoopsStarter.start(nil, HoopsStartOptions(title: String(localized: "Free shooting"), kind: "Shooting"))) } label: {
                        Label("Free shooting", systemImage: "basketball")
                    }
                    Button { push = .create } label: { Label("Create a workout", systemImage: "plus.square") }
                    Button { push = .importer } label: { Label("Import workout", systemImage: "square.and.arrow.down") }
                    Divider()
                    Button { push = .log } label: { Label("Log a session by hand", systemImage: "square.and.pencil") }
                    Button { push = .practice } label: { Label("Log team practice", systemImage: "person.3") }
                    Button { push = .game } label: { Label("Log a pickup game", systemImage: "trophy") }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Basketball")
                NavigationLink { HoopsProfileView() } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityLabel("Athlete profile")
            }
        }
        .hoopsSessionDestination($route)
        .navigationDestination(item: $push) { p in
            switch p {
            case .lab: HoopsLabView()
            case .create: HoopsWorkoutEditorView(template: nil)
            case .importer: HoopsImportView()
            case .log: HoopsLogView()
            case .practice: HoopsPracticeView(prefill: HoopsPracticePrefill())
            case .game: HoopsPracticeView(prefill: HoopsPracticePrefill(kind: "Game"))
            }
        }
        .modifier(HoopsPlanOutcomeModifier(outcome: $outcome))
        .sheet(item: $acting) { item in
            HoopsPlanItemSheet(item: item) { outcome = $0 }
                .presentationDetents([.medium, .large])
        }
        .live(every: 60) {
            overview.path = "/api/hoops/overview?today=\(DateOnly.today)&tz=\(HoopsDay.tz)"
            await overview.load()
            await library.load()
            store.syncPending()
        }
    }

    // MARK: sections

    @ViewBuilder
    private func content(_ o: HoopsOverview) -> some View {
        if !o.hasPlan {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "basketball.fill").font(.largeTitle).foregroundStyle(Theme.hoops)
                    Text("Plan your basketball + gym week").font(.title3.weight(.bold))
                    Text("Set up a weekly schedule in Train and your basketball days, practices and gym days show up here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    NavigationLink { HoopsPlanView() } label: { Text("Open the planner").font(.headline) }
                        .tint(Theme.hoops)
                }
                .padding(.vertical, 6)
            }
        } else if o.legacyPlan {
            Section {
                Label("Your older Hoops plan still has sessions. Combine it into one schedule from the web app.", systemImage: "info.circle")
                    .font(.subheadline)
            }
        }

        if o.hasPlan {
            Section {
                if o.today.isEmpty {
                    Text("Nothing planned today. Rest, or start something below.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(o.today.enumerated()), id: \.offset) { _, item in
                        HoopsPlanRow(item: item, onSelect: { acting = item }, onAction: { outcome = HoopsPlanActions.start(item) })
                    }
                }
                if let next = o.next {
                    Text("Next up: \(Text(next.title).bold()) · \(HoopsDay.weekday(next.date))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text("Today")
                    Spacer()
                    Text(HoopsDay.long(DateOnly.today))
                }
            }

            ForEach(Array(o.week.filter(\.unplaced).enumerated()), id: \.offset) { _, item in
                Section("This week, any day") {
                    HoopsPlanRow(item: item, onSelect: { acting = item }, onAction: { outcome = HoopsPlanActions.start(item) })
                }
            }

            Section {
                NavigationLink { HoopsPlanView() } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HoopsWeekStrip(days: (0..<7).map { HoopsDay.add(o.weekStart, days: $0) }, items: o.week) { _ in }
                            .allowsHitTesting(false)
                        Text(HoopsText.fmt(String(localized: "{done} of {planned} done"), ["done": "\(o.weekDone)", "planned": "\(o.weekPlanned)"]))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("This week") }
        }

        quickStart

        Section {
            if o.attempts30 == 0 {
                Text("No shots logged yet. Your first shooting session sets the starting point.").foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top) {
                    ForEach(HoopsConst.distances, id: \.self) { key in
                        let b = o.shooting30.first { $0.key == key }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HoopsText.distance(key)).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                            HoopsPct(makes: b?.makes ?? 0, attempts: b?.attempts ?? 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text(HoopsText.fmt(String(localized: "{n} shots in 30 days"), ["n": "\(o.attempts30)"])).font(.footnote).foregroundStyle(.secondary)
            }
            NavigationLink { HoopsStatsView() } label: { Text("Shot chart & stats") }
        } header: { Text("Shooting · last 30 days") }

        let weeks = o.consistency.filter { $0.planned > 0 }
        if o.hasPlan && weeks.count >= 2 {
            Section {
                Chart(weeks, id: \.weekStart) { w in
                    BarMark(x: .value("Week", HoopsDay.dayMonth(w.weekStart)), y: .value("Done", w.planned > 0 ? Double(w.done) / Double(w.planned) * 100 : 0))
                        .foregroundStyle(Theme.hoops)
                        .annotation(position: .top) { Text("\(w.done)/\(w.planned)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                }
                .chartYScale(domain: 0...110)
                .chartYAxis(.hidden)
                .frame(height: 140)
                Text("Planned sessions completed per week (up to today)").font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Consistency") }
        }

        let insights = o.insights.prefix(4).compactMap { i in HoopsText.insight(i).map { (i.kind, $0) } }
        if !insights.isEmpty {
            Section("Insights") {
                ForEach(Array(insights.enumerated()), id: \.offset) { _, pair in
                    let suggestion = pair.0 == "suggestion"
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion ? "Suggestion" : "Observation").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            Text(pair.1).font(.subheadline)
                        }
                    } icon: {
                        Image(systemName: suggestion ? "lightbulb.fill" : "eye.fill").foregroundStyle(suggestion ? Color.yellow : Theme.run)
                    }
                }
            }
        }

        Section {
            if o.goals.isEmpty {
                Text("No goals yet. Pick one thing to improve, like free-throw accuracy or weekly shot volume.").foregroundStyle(.secondary)
            } else {
                ForEach(o.goals) { g in HoopsGoalRow(goal: g) }
            }
            NavigationLink { HoopsGoalsView() } label: { Text(o.goals.isEmpty ? "Add goal" : "See all goals") }
        } header: { Text("Goals") }

        if !o.recent.isEmpty {
            Section {
                ForEach(o.recent) { s in
                    Button { route = HoopsSessionRoute(id: s.id) } label: { HoopsSummaryRow(summary: s) }
                        .buttonStyle(.plain)
                }
                NavigationLink { HoopsHistoryView() } label: { Text("See all") }
            } header: { Text("Recent sessions") }
        }

        Section("More") {
            exploreLink("Planner", "calendar", Theme.hoops) { HoopsPlanView() }
            exploreLink("Shooting Lab", "scope", Theme.hoops) { HoopsLabView() }
            exploreLink("Shot chart & stats", "chart.bar.fill", Theme.run) { HoopsStatsView() }
            exploreLink("Baseline assessments", "list.clipboard.fill", .indigo) { HoopsAssessmentsView() }
            exploreLink("Athletic tests", "gauge.with.dots.needle.67percent", .indigo) { HoopsAthleticView() }
            exploreLink("Team practice", "person.3.fill", Theme.run) { HoopsPracticeView(prefill: HoopsPracticePrefill()) }
            exploreLink("Film Room", "film.fill", .pink) { HoopsFilmView() }
            exploreLink("Goals", "trophy.fill", .yellow) { HoopsGoalsView() }
            exploreLink("History", "clock.arrow.circlepath", .gray) { HoopsHistoryView() }
            exploreLink("Drill library", "book.fill", .gray) { HoopsLabView(startOnDrills: true) }
        }
    }

    private var quickStart: some View {
        Section {
            HStack(spacing: 10) {
                Button { push = .lab } label: { tile(fundamentalsExist ? "Shooting workout" : "Free shooting", kind: "Shooting") }
                    .buttonStyle(.borderless)
                Button { push = .practice } label: { tile("Log team practice", kind: "TeamPractice") }
                    .buttonStyle(.borderless)
                Button { push = .game } label: { tile("Log a pickup game", kind: "Game") }
                    .buttonStyle(.borderless)
            }
            .foregroundStyle(.primary)
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            .listRowBackground(Color.clear)

            DisclosureGroup("More") {
                Button {
                    if let b = baseline { route = HoopsSessionRoute(id: HoopsStarter.start(b)) }
                } label: { Label("100-shot baseline", systemImage: "list.clipboard") }
                .disabled(baseline == nil)
                Button {
                    route = HoopsSessionRoute(id: HoopsStarter.start(nil, HoopsStartOptions(title: String(localized: "Free shooting"), kind: "Shooting")))
                } label: { Label("Free shooting", systemImage: "basketball") }
                NavigationLink { HoopsLogView() } label: { Label("Log a session by hand", systemImage: "square.and.pencil") }
            }

            ForEach(favorites) { t in
                Button { route = HoopsSessionRoute(id: HoopsStarter.start(t)) } label: {
                    HStack(spacing: 12) {
                        HoopsKindIcon(kind: t.kind, size: 30)
                        Text(t.name).font(.body.weight(.semibold)).lineLimit(1)
                        Spacer()
                        Image(systemName: "play.fill").foregroundStyle(Theme.hoops)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start \(t.name)")
            }
        } header: { Text("Quick start") }
    }

    private var fundamentalsExist: Bool { templates.contains { $0.level != nil } }

    private func tile(_ title: LocalizedStringKey, kind: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HoopsKindIcon(kind: kind, size: 34)
            Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func runningBanner(_ r: HoopsLocalRecord) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 12) {
                Image(systemName: r.doc.pausedAt == nil ? "play.fill" : "pause.fill")
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.2), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Session in progress").font(.caption.weight(.semibold)).textCase(.uppercase).opacity(0.85)
                    Text(r.doc.title).font(.headline).lineLimit(1)
                    Text("\(Durations.clock(Double(r.doc.elapsedSeconds(now: ctx.date)))) · \(r.doc.makes)/\(r.doc.attempts)")
                        .font(.subheadline.monospacedDigit()).opacity(0.9)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(.white)
            .padding(14)
        }
    }

    private func exploreLink<D: View>(_ title: LocalizedStringKey, _ symbol: String, _ color: Color, @ViewBuilder _ destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: {
            Label { Text(title) } icon: {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(color, in: .rect(cornerRadius: 7))
            }
        }
    }
}

/// A logged session in a list: kind, title, date and its shooting.
struct HoopsSummaryRow: View {
    let summary: HoopsSessionSummary
    var showStatus = false

    var body: some View {
        HStack(spacing: 12) {
            HoopsKindIcon(kind: summary.kind, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(summary.title).font(.body.weight(.semibold)).lineLimit(1)
                    if let s = summary.source { StatusPill(text: s == "strava" ? "Strava" : s.uppercased()) }
                }
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if summary.attempts > 0 { HoopsPct(makes: summary.makes, attempts: summary.attempts, alignment: .trailing) }
        }
        .contentShape(.rect)
    }

    private var subtitle: String {
        let status: String? = showStatus && summary.status != "Completed" ? HoopsText.status(summary.status) : nil
        let minutes: String? = summary.actualMinutes.map { "\($0) \(String(localized: "min"))" }
        let parts: [String?] = [HoopsDay.short(summary.localDate), status, minutes]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}
