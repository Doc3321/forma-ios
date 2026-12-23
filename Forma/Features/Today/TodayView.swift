import SwiftUI
import UIKit

/// Where Today can send you. Only other areas' entry screens are linked (by their public names).
enum TodayRoute: String, Hashable, Identifiable {
    case move, food, run, hoops, body, steps, photos, notifications, coach
    var id: String { rawValue }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .move: MoveView()
        case .food: FoodView()
        case .run: RunHomeView()
        case .hoops: HoopsHomeView()
        case .body: BodyView()
        case .steps: BodyStepsView()
        case .photos: BodyPhotosView()
        case .notifications: TodayNotificationsView()
        case .coach: CoachView()
        }
    }

    /// An app path from the web (notification links) to the closest native screen.
    static func from(link: String?) -> TodayRoute? {
        guard let link, link.hasPrefix("/"), !link.hasPrefix("//") else { return nil }
        let path = link.split(separator: "?").first.map(String.init) ?? link
        if path.hasPrefix("/body/steps") { return .steps }
        if path.hasPrefix("/body/photos") { return .photos }
        if path.hasPrefix("/body") { return .body }
        if path.hasPrefix("/notifications") { return .notifications }
        if path.hasPrefix("/coach") { return .coach }
        if path.hasPrefix("/food") { return .food }
        if path.hasPrefix("/run") { return .run }
        if path.hasPrefix("/hoops") { return .hoops }
        if path.hasPrefix("/train") || path.hasPrefix("/move") || path.hasPrefix("/ride") { return .move }
        return nil
    }
}

private struct TodayStartWorkout: Encodable {
    let templateId: String?
    let scheduleEntryId: String?
    let plannedFor: String?
    let name: String?
    let coachSessionId: String?
}

/// Today: one screen, one decision. The session that matters today with a single primary button, quick starts,
/// protein / steps / check-in, training weather, the week at a glance, and food in one line.
struct TodayView: View {
    @State private var dashboard = Resource<TodayDashboard>("/api/dashboard")
    @State private var unread = Resource<TodayUnreadCount>("/api/notifications/unread-count")
    @State private var calendar = Resource<[TodayPlanItem]>(TodayView.calendarPath())
    @State private var diary = Resource<TodayDiaryDay>("/api/nutrition/diary?date=\(DateOnly.today)")
    @State private var steps = Resource<BodyStepsResponse>(TodayView.stepsPath())
    @State private var checkIns = BodyCheckInStore()
    @State private var session = Session.shared
    @State private var pushed: TodayRoute?
    @State private var pushRouter = PushRouter.shared
    @State private var starting = false
    @State private var activeConflict = false
    /// A coach session (calendar source "plan") whose detail sheet is open.
    @State private var coachSession: CoachSessionRef?

    static func calendarPath() -> String {
        let today = DateOnly.today
        let tz = TimeZone.current.secondsFromGMT() / 60
        return "/api/training/calendar?from=\(today)&to=\(today)&tz=\(tz)&today=\(today)"
    }

    static func stepsPath() -> String {
        let today = DateOnly.today
        return "/api/body/steps?from=\(TodayDay.add(today, -13))&to=\(today)"
    }

    private var today: String { DateOnly.today }

    private var items: [TodayPlanItem] {
        (calendar.value ?? []).filter { $0.date == today && !["unscheduled", "replaced", "moved"].contains($0.state) }
    }
    private var pending: [TodayPlanItem] { items.filter { !$0.rest && $0.isPending } }
    private var done: [TodayPlanItem] { items.filter { !$0.rest && $0.isDone } }
    private var isRestDay: Bool { !items.isEmpty && items.allSatisfy(\.rest) }

    private var heroSport: TodaySport? {
        if dashboard.value?.today.hasActiveWorkout == true { return .gym }
        return pending.first?.sport
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let base = hour < 12 ? String(localized: "Good morning") : hour < 18 ? String(localized: "Good afternoon") : String(localized: "Good evening")
        if let name = session.me?.displayName.split(separator: " ").first, !name.isEmpty { return "\(base), \(name)" }
        return base
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.top, -8)

                if let error = dashboard.error, dashboard.value == nil {
                    ErrorBanner(text: error)
                    Button("Try again") { Task { await dashboard.load() } }.buttonStyle(.glass)
                } else if let data = dashboard.value {
                    // "Finish setting up your plan" until the setup is done, then the active goal's countdown.
                    CoachPlanCards()
                    hero(data)
                    TodayQuickActions()
                    TodayTrackers(diary: diary.value, steps: steps.value, checkIns: checkIns.all)
                    TodayWeatherCard(sport: heroSport ?? .run)
                    TodayWeekStrip(week: data.week ?? [], today: today, trainingWeek: data.trainingWeek)
                    TodayFoodLine(nutrition: data.nutrition)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(greeting)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { TodayNotificationsView() } label: {
                    Image(systemName: "bell")
                        .overlay(alignment: .topTrailing) {
                            if let n = unread.value?.count, n > 0 {
                                Text(n > 99 ? "99+" : "\(n)")
                                    .font(.caption2.weight(.bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                    .background(Theme.urgent, in: .capsule)
                                    .offset(x: 9, y: -8)
                            }
                        }
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityIdentifier("today.notifications")
            }
        }
        .navigationDestination(item: $pushed) { route in route.view }
        // A tapped push notification: open the screen its link points at.
        .task(id: pushRouter.pending) {
            guard let route = pushRouter.pending else { return }
            pushRouter.pending = nil
            pushed = route
        }
        .trainRescheduleHost()
        .sheet(item: $coachSession) { r in CoachSessionLoaderSheet(id: r.id, date: r.date) }
        .alert("A workout is in progress", isPresented: $activeConflict) {
            Button("Open it") { pushed = .move }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Finish or discard it before starting another.")
        }
        .live(every: 30) {
            // A day change while the app stays open moves every "today" query along.
            calendar.path = TodayView.calendarPath()
            diary.path = "/api/nutrition/diary?date=\(DateOnly.today)"
            steps.path = TodayView.stepsPath()
            await dashboard.load()
            await calendar.load()
            await unread.load()
            await diary.load()
            await steps.load()
            await checkIns.load()
        }
    }

    // MARK: hero

    @ViewBuilder private func hero(_ data: TodayDashboard) -> some View {
        if data.today.hasActiveWorkout {
            TodayHeroShell(sport: .gym, eyebrow: String(localized: "Gym"), title: String(localized: "Workout in progress"), meta: nil) {
                NavigationLink { MoveView() } label: { heroButtonLabel(String(localized: "Resume")) }
                    .buttonStyle(.glass)
            }
        } else if let item = pending.first {
            let sport = item.sport
            let minutes = item.minutes ?? item.plannedMinutes
            TodayHeroShell(sport: sport, eyebrow: String(localized: "Today's plan") + " · " + sport.label, title: item.name,
                           meta: minutes.map { String(localized: "\(Int($0.rounded())) min") }, openPlan: { TodayPlanLink.open() }) {
                HStack(spacing: 10) {
                    Button { start(item) } label: {
                        heroButtonLabel(item.state == "inProgress" ? String(localized: "Resume") : sport.startLabel)
                    }
                    .buttonStyle(.glass)
                    .disabled(starting)
                    if let target = missTarget(item) {
                        TrainMarkMissedButton(target: target, compact: true)
                            .foregroundStyle(.white)
                    }
                }
                if item.source == "plan", let sid = item.sessionId {
                    // The coach's session: what's in it, why, move / skip / swap.
                    Button { coachSession = CoachSessionRef(id: sid, date: item.date) } label: {
                        Label(CoachL10n.pick("Details", "פרטים"), systemImage: "info.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(CoachL10n.pick("Details: \(item.name)", "פרטים: \(item.name)")))
                }
                if pending.count > 1 {
                    Text("+\(pending.count - 1) more today").font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                }
            }
        } else if !done.isEmpty {
            Card {
                planLink {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark").font(.title3.weight(.heavy)).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(Theme.ok, in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Done for today").font(.title3.weight(.bold))
                            Text("Nice work. Everything planned for today is complete.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(done) { i in
                    if i.source == "plan", let sid = i.sessionId {
                        // A coach session done today: the sheet shows what it was and why.
                        Button { coachSession = CoachSessionRef(id: sid, date: i.date) } label: {
                            HStack(spacing: 8) {
                                Label { Text(i.name).lineLimit(1) } icon: { Image(systemName: i.sport.symbol).foregroundStyle(i.sport.color) }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            .font(.subheadline)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(CoachL10n.pick("Details: \(i.name)", "פרטים: \(i.name)")))
                    } else {
                        Label { Text(i.name).lineLimit(1) } icon: { Image(systemName: i.sport.symbol).foregroundStyle(i.sport.color) }
                            .font(.subheadline)
                    }
                }
            }
        } else {
            Card {
                planLink {
                    HStack(alignment: .top, spacing: 12) {
                        if isRestDay {
                            Image(systemName: "moon.fill").foregroundStyle(.secondary)
                                .frame(width: 44, height: 44).background(Color(.tertiarySystemFill), in: .circle)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isRestDay ? "Rest day" : "What are we doing today?").font(.title2.weight(.bold))
                            Text(isRestDay ? "Recovery counts too. Or pick something light." : "Nothing planned. Pick a sport and go.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    /// A card header that opens the Plan tab (the week's calendar), with a small glass calendar glyph as the cue.
    private func planLink<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        Button { TodayPlanLink.open() } label: {
            HStack(alignment: .top, spacing: 8) {
                label()
                Spacer(minLength: 0)
                Image(systemName: "calendar").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(8).glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(TodayPlanLink.hint))
        .accessibilityAction(named: Text(TodayPlanLink.actionName)) { TodayPlanLink.open() }
    }

    /// A planned (or missed) schedule session not started yet can be marked missed in one tap.
    private func missTarget(_ item: TodayPlanItem) -> TrainMissTarget? {
        guard item.source == "schedule", let entryId = item.entryId, item.workoutId == nil,
              item.state == "planned" || item.state == "missed" else { return nil }
        return TrainMissTarget(entryId: entryId, plannedFor: item.plannedFor ?? item.date, name: item.name)
    }

    private func heroButtonLabel(_ text: String) -> some View {
        Label(text, systemImage: "play.fill")
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }

    /// The plan's primary action: start the routine (gym), or open the sport's own screen for runs and hoops.
    private func start(_ item: TodayPlanItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if item.state == "inProgress" || item.source == "log" || item.isDone {
            pushed = item.sport == .run ? .run : item.sport == .hoops ? .hoops : .move
            return
        }
        switch item.sport {
        case .hoops: pushed = .hoops
        case .run: pushed = .run
        case .ride: pushed = .move
        case .gym:
            let coachSession = item.source == "plan" ? item.sessionId : nil
            guard item.templateId != nil || coachSession != nil else { pushed = .move; return }
            starting = true
            let schedule = item.source == "schedule" ? item.entryId : nil
            Task {
                do {
                    try await API.shared.post("/api/workouts/", TodayStartWorkout(templateId: item.templateId, scheduleEntryId: schedule,
                                                                                  plannedFor: schedule == nil ? nil : item.plannedFor,
                                                                                  name: item.templateId == nil ? item.name : nil, coachSessionId: coachSession))
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    Refresh.shared.bump()
                    pushed = .move
                } catch let e as APIError where e.code == "workout_active" {
                    // Another workout is already running: offer to open it instead.
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    activeConflict = true
                } catch {
                    Toaster.shared.show(error.localizedDescription, error: true)
                }
                starting = false
            }
        }
    }
}

// MARK: - Hero shell

private struct TodayHeroShell<Content: View>: View {
    let sport: TodaySport
    let eyebrow: String
    let title: String
    let meta: String?
    /// When set, the eyebrow / title / meta block is a button that opens the week plan (the inner buttons keep their own actions).
    var openPlan: (() -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let openPlan {
                Button(action: openPlan) {
                    HStack(alignment: .top, spacing: 8) {
                        header
                        Spacer(minLength: 0)
                        Image(systemName: "calendar").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                            .padding(8).glassEffect(.regular.interactive(), in: .circle)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text(TodayPlanLink.hint))
                .accessibilityAction(named: Text(TodayPlanLink.actionName), openPlan)
            } else {
                header
            }
            VStack(spacing: 10) { content }.padding(.top, 14)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [sport.color, sport.color.mix(with: .black, by: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: sport.symbol).font(.system(size: 120)).foregroundStyle(.white.opacity(0.14)).offset(x: 24, y: -20)
            }
        }
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .shadow(color: sport.color.opacity(0.3), radius: 12, y: 6)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
            Text(title).font(.title.weight(.bold)).foregroundStyle(.white).lineLimit(2)
            if let meta { Text(meta).font(.subheadline).foregroundStyle(.white.opacity(0.85)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Today → the Plan tab (the week's calendar).
@MainActor
enum TodayPlanLink {
    static func open() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        AppTabs.shared.selected = "plan"
    }
    static var hint: String { CoachL10n.pick("Opens this week's plan", "פותח את התוכנית של השבוע") }
    static var actionName: String { CoachL10n.pick("Week plan", "תוכנית השבוע") }
}

// MARK: - Quick actions

/// Start something in one tap, always within thumb reach.
private struct TodayQuickActions: View {
    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                action("Workout", symbol: "dumbbell.fill", tint: Theme.strength) { MoveView() }
                action("Run", symbol: "figure.run", tint: Theme.run) { RunHomeView() }
                action("Hoops", symbol: "basketball.fill", tint: Theme.hoops) { HoopsHomeView() }
                action("Log food", symbol: "fork.knife", tint: Theme.food) { FoodView() }
            }
        }
    }

    private func action<D: View>(_ title: LocalizedStringKey, symbol: String, tint: Color, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(tint)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glass)
    }
}

// MARK: - Week at a glance

private struct TodayWeekStrip: View {
    let week: [TodayDashboard.WeekDay]
    let today: String
    let trainingWeek: TodayDashboard.TrainingWeek?

    var body: some View {
        // Opens the Plan tab: the whole week, day by day.
        Button { TodayPlanLink.open() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if let t = trainingWeek {
                        Text(t.weeklyGoal.map { "\(t.workoutsThisWeek)/\($0)" } ?? "\(t.workoutsThisWeek)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    ForEach(week) { day in dayView(day) }
                }
                .frame(maxWidth: .infinity)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            .contentShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(TodayPlanLink.hint))
    }

    private func colors(_ d: TodayDashboard.WeekDay) -> [Color] {
        var c: [Color] = []
        if d.strength { c.append(Theme.strength) }
        if d.run { c.append(Theme.run) }
        if d.ride == true { c.append(Theme.ride) }
        if d.hoops == true { c.append(Theme.hoops) }
        return c
    }

    private func dayView(_ d: TodayDashboard.WeekDay) -> some View {
        let c = colors(d)
        let isToday = d.date == today
        return VStack(spacing: 4) {
            Text(TodayDay.date(d.date).formatted(.dateTime.weekday(.narrow)))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
            ZStack {
                if c.isEmpty {
                    Circle().fill(Color(.tertiarySystemFill))
                    if d.plannedRun { Circle().strokeBorder(Theme.run, lineWidth: 2).frame(width: 9, height: 9) }
                } else if c.count == 1 {
                    Circle().fill(c[0])
                } else {
                    Circle().fill(AngularGradient(stops: Self.stops(c), center: .center))
                }
            }
            .frame(width: 24, height: 24)
            .overlay { if isToday { Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 2).padding(-3) } }
        }
        .frame(maxWidth: .infinity)
    }

    /// Hard color stops so a multi-sport day reads as slices, not a blur.
    private static func stops(_ c: [Color]) -> [Gradient.Stop] {
        let step = 1.0 / Double(c.count)
        var out: [Gradient.Stop] = []
        for (i, color) in c.enumerated() {
            out.append(Gradient.Stop(color: color, location: Double(i) * step))
            out.append(Gradient.Stop(color: color, location: Double(i + 1) * step))
        }
        return out
    }
}

// MARK: - Food in one line

private struct TodayFoodLine: View {
    let nutrition: TodayDashboard.Nutrition

    var body: some View {
        let n = nutrition
        let showCalories = n.showCalories != false
        let value = showCalories ? n.calories : n.proteinG
        let target = showCalories ? n.targetCalories : n.targetProteinG
        let fmt = { (v: Double) in Int(v.rounded()).formatted() }
        let text: String = {
            if showCalories {
                if let lo = n.caloriesMin, let hi = n.caloriesMax { return String(localized: "\(fmt(n.calories)) of \(fmt(lo))–\(fmt(hi)) kcal") }
                return String(localized: "\(fmt(n.calories)) kcal")
            }
            return String(localized: "\(fmt(n.proteinG)) g protein")
        }()
        return NavigationLink { FoodView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "fork.knife").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Theme.food, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Food today").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                ProgressBar(value: min(value, max(target, 0)), total: target, tint: Theme.food).frame(width: 64)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
