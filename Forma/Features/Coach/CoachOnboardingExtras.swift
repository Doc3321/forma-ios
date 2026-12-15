import SwiftUI
import UIKit
import UserNotifications

// First-run onboarding additions: the animated FORMA intro, the progress bar,
// the activities / lead / session-length / connect questions, the notification pre-prompt, the "building your plan" payoff and
// the plan summary on the reveal. Shared pieces (OBHeader, OBCard, …) live in CoachOnboardingFlow.swift.

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Per-account gate

/// Whether the first-run setup opens by itself. The server knows per account (onboarded / onboardingSkipped), so a second
/// account signed in on the same phone gets its own setup; an older server without `onboardingSkipped` falls back to a
/// per-account key on this device (never a device-wide one).
@MainActor
enum OnboardingGate {
    private static func key(_ suffix: String) -> String? {
        guard let id = Session.shared.me?.id, !id.isEmpty else { return nil }
        return "coach.setup.\(id).\(suffix)"
    }
    static var locallySkipped: Bool { key("skipped").map { UserDefaults.standard.bool(forKey: $0) } ?? false }
    static func markSkipped() { if let k = key("skipped") { UserDefaults.standard.set(true, forKey: k) } }
    static func markDone() { if let k = key("skipped") { UserDefaults.standard.removeObject(forKey: k) } }

    static func shouldOpen(_ s: CoachSettingsValues) -> Bool {
        if s.onboarded { return false }
        if let skipped = s.onboardingSkipped { return !skipped }
        return !locallySkipped
    }
}

// MARK: - Hebrew-aware counts

/// Counted phrases with real plural forms: Hebrew has a dual for days and weeks ("יומיים", "שבועיים") and "one" after the noun.
@MainActor
enum OBPlural {
    static func days(_ n: Int) -> String {
        L(n == 1 ? "1 day a week" : "\(n) days a week", n == 1 ? "יום אחד בשבוע" : n == 2 ? "יומיים בשבוע" : "\(n) ימים בשבוע")
    }
    static func sessions(_ n: Int) -> String {
        L(n == 1 ? "1 session" : "\(n) sessions", n == 1 ? "אימון אחד" : "\(n) אימונים")
    }
    static func sessionsAWeek(_ n: Int) -> String {
        L(n == 1 ? "1 session a week" : "\(n) sessions a week", n == 1 ? "אימון אחד בשבוע" : "\(n) אימונים בשבוע")
    }
    static func weeks(_ n: Int) -> String {
        L(n == 1 ? "1 week" : "\(n) weeks", n == 1 ? "שבוע אחד" : n == 2 ? "שבועיים" : "\(n) שבועות")
    }
    static func weeksAway(_ n: Int) -> String {
        L(n == 1 ? "1 week away" : "\(n) weeks away", n == 1 ? "בעוד שבוע" : n == 2 ? "בעוד שבועיים" : "בעוד \(n) שבועות")
    }
    static func daysLeft(_ n: Int) -> String {
        if n == 0 { return L("Today's the day", "היום זה היום") }
        return L(n == 1 ? "1 day left" : "\(n) days left", n == 1 ? "נשאר יום אחד" : n == 2 ? "נשארו יומיים" : "נשארו \(n) ימים")
    }
    static func hardDays(_ n: Int) -> String {
        L(n == 1 ? "1 hard day" : "\(n) hard days", n == 1 ? "יום קשה אחד" : n == 2 ? "יומיים קשים" : "\(n) ימים קשים")
    }
}

/// Names of the coach goals (goal_stack keys), shared by the onboarding and the goal screens.
@MainActor
enum OBText {
    static func goal(_ g: String) -> String {
        switch g {
        case "race": L("Run a race", "תחרות ריצה")
        case "basketball_performance": L("Play better basketball", "לשחק כדורסל טוב יותר")
        case "jump_higher": L("Jump higher", "לקפוץ גבוה יותר")
        case "general_fitness": L("Get fit", "להיכנס לכושר")
        case "body_comp": L("Lose weight", "לרדת במשקל")
        case "strength": L("Build muscle & strength", "לבנות שריר וכוח")
        case "return_from_injury": L("Come back from injury", "לחזור מפציעה")
        default: g
        }
    }
}

// MARK: - Brand intro

/// The welcome hero: the FORMA mark lands with a spring, rings pulse out from it, the wordmark fades up and the athlete's
/// sports orbit in one by one. Reduce Motion shows the finished frame.
struct OBBrandIntro: View {
    var sports: [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent, Theme.run, CoachStyle.accent], startPoint: .topLeading, endPoint: .bottomTrailing)
                .hueRotation(.degrees(pulse && !reduceMotion ? 12 : 0))
            // Soft light blobs for depth.
            Circle().fill(.white.opacity(0.18)).frame(width: 220).blur(radius: 40).offset(x: -110, y: -70)
            Circle().fill(Theme.strength.opacity(0.35)).frame(width: 180).blur(radius: 50).offset(x: 130, y: 80)
            ForEach(0..<3, id: \.self) { i in
                Circle().strokeBorder(.white.opacity(0.35 - Double(i) * 0.1), lineWidth: 1.5)
                    .frame(width: 96 + CGFloat(i) * 46)
                    .scaleEffect(shown ? (pulse && !reduceMotion ? 1.08 : 1) : 0.4)
                    .opacity(shown ? 1 : 0)
            }
            VStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .glassEffect(.regular.tint(.white.opacity(0.15)), in: .circle)
                    .scaleEffect(shown ? 1 : 0.3)
                    .rotationEffect(.degrees(shown ? 0 : -30))
                Text("FORMA").font(.system(.title, design: .rounded, weight: .heavy)).foregroundStyle(.white)
                    .kerning(shown ? 4 : 14)
                    .opacity(shown ? 1 : 0)
            }
            HStack(spacing: 0) {
                ForEach(Array(sports.enumerated()), id: \.offset) { i, s in
                    Image(systemName: CoachSport.symbol(s)).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 38, height: 38).background(.white.opacity(0.2), in: .circle)
                        .offset(y: shown ? 0 : 20).opacity(shown ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.4).delay(0.5 + Double(i) * 0.12), value: shown)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 14)
        }
        .frame(height: 240)
        .clipShape(.rect(cornerRadius: 30, style: .continuous))
        .shadow(color: Theme.accent.opacity(0.3), radius: 24, y: 14)
        .accessibilityElement()
        .accessibilityLabel(Text("FORMA"))
        .accessibilityAddTraits(.isImage)
        .onAppear {
            if reduceMotion { shown = true; return }
            withAnimation(.spring(duration: 0.8, bounce: 0.35)) { shown = true }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true).delay(0.8)) { pulse = true }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: shown)
    }
}

// MARK: - Progress bar

/// A slim capsule that fills step by step (spring), with "3 / 12" for sighted users and "Step 3 of 12" for VoiceOver.
struct OBProgressBar: View {
    var index: Int
    var count: Int
    var body: some View {
        let total = max(1, count)
        let fraction = min(1, Double(index + 1) / Double(total))
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemFill))
                    Capsule().fill(LinearGradient(colors: [Theme.accent, CoachStyle.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * fraction))
                }
            }
            .frame(width: 150, height: 6)
            .animation(.spring(duration: 0.5, bounce: 0.2), value: fraction)
            Text("\(index + 1)/\(total)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(L("Step \(index + 1) of \(total)", "שלב \(index + 1) מתוך \(total)")))
    }
}

// MARK: - Activities

/// "What do you do?": big tappable tiles, several allowed. Gym and home workouts are both strength (told apart by where).
struct OBActivities: View {
    var model: CoachOnboardingModel
    private struct Item: Identifiable { let id: String; let symbol: String; let tint: Color; let title: String; let detail: String }
    private var items: [Item] {
        [Item(id: "run", symbol: "figure.run", tint: Theme.run, title: L("Running", "ריצה"), detail: L("Road, trail or treadmill", "כביש, שטח או הליכון")),
         Item(id: "gym", symbol: "dumbbell.fill", tint: Theme.strength, title: L("Gym & strength", "חדר כושר וכוח"), detail: L("Weights and machines", "משקולות ומכונות")),
         Item(id: "basketball", symbol: "basketball.fill", tint: Theme.hoops, title: L("Basketball", "כדורסל"), detail: L("Games, practice, pickup", "משחקים, אימונים, שכונה")),
         Item(id: "ride", symbol: "figure.outdoor.cycle", tint: Theme.ride, title: L("Cycling", "רכיבה"), detail: L("Road, gravel or indoor", "כביש, שטח או טריינר")),
         Item(id: "home", symbol: "house.fill", tint: Color(light: 0x8e5cf7, dark: 0xa78bfa), title: L("Home workouts", "אימונים בבית"), detail: L("Bodyweight or a little kit", "משקל גוף או מעט ציוד")),
         Item(id: "mobility", symbol: "figure.mind.and.body", tint: CoachSport.color("mobility"), title: L("Mobility & yoga", "מוביליטי ויוגה"), detail: L("Stretch, move, recover", "מתיחות, תנועה, התאוששות"))]
    }

    private func isOn(_ id: String) -> Bool {
        let loc = model.a.string("training_location")
        switch id {
        case "gym": return model.a.sessions("strength") > 0 && (loc == "gym" || loc == "both")
        case "home": return model.a.sessions("strength") > 0 && (loc == "home" || loc == "both" || loc == "none")
        default: return model.a.sessions(id) > 0
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("What do you like to do?", "מה אתם אוהבים לעשות?"),
                     subtitle: L("Pick everything you do or want to start. Your plan only uses these.", "בוחרים כל מה שאתם עושים או רוצים להתחיל. התוכנית משתמשת רק בהם."))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    let on = isOn(item.id)
                    Button { withAnimation(.snappy) { model.toggleActivity(item.id) } } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: item.symbol).font(.title2.weight(.semibold))
                                    .foregroundStyle(on ? .white : item.tint)
                                    .frame(width: 52, height: 52)
                                    .background(on ? item.tint : item.tint.opacity(0.14), in: .rect(cornerRadius: 16, style: .continuous))
                                    .symbolEffect(.bounce, value: on)
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                                    .foregroundStyle(on ? item.tint : Color(.tertiaryLabel))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            Text(item.title).font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                            Text(item.detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(on ? item.tint : .clear, lineWidth: 2))
                        .scaleEffect(on ? 1 : 0.98)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(item.title))
                    .accessibilityHint(Text(item.detail))
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            let n = model.a.totalSessions
            if n > 0 {
                Label(L("Starting point: \(OBPlural.sessionsAWeek(n)). You fine-tune it in a moment.", "נקודת התחלה: \(OBPlural.sessionsAWeek(n)). מכווננים את זה עוד רגע."), systemImage: "slider.horizontal.3")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary).padding(.top, 14)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// "Which one matters most?" — only shown with two or more activities.
struct OBLead: View {
    var model: CoachOnboardingModel
    var body: some View {
        let chosen = OnboardingAnswers.sports.filter { model.a.sessions($0) > 0 }
        let lead = model.a.leadSport
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(title: L("Which one matters most?", "מה הכי חשוב לכם?"),
                     subtitle: L("When a week gets tight, your lead activity keeps its sessions and the rest fit around it.", "כשהשבוע נהיה צפוף, הפעילות המובילה שומרת על האימונים שלה והשאר מסתדרים סביבה."))
            ForEach(chosen, id: \.self) { s in
                OBCard(selected: lead == s, title: sportName(s), detail: lead == s ? L("Leads your plan", "מובילה את התוכנית") : nil,
                       symbol: CoachSport.symbol(s), tint: sportColor(s)) {
                    withAnimation(.snappy) { model.a.setLead(s) }
                }
            }
        }
    }
}

/// "How long can a session be?" — sets the most minutes on every training day.
struct OBSessionLength: View {
    var model: CoachOnboardingModel
    private static let options: [(Int, String)] = [(30, "bolt.fill"), (45, "timer"), (60, "clock.fill"), (75, "clock.badge.checkmark.fill"), (90, "hourglass"), (120, "infinity")]
    var body: some View {
        let current = Int(OnboardingAnswers.weekdays.compactMap { model.a.v["available_days"]?[$0]?["maxMinutes"]?.number }.max() ?? 60)
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("How long can a session be?", "כמה זמן יכול להיות אימון?"),
                     subtitle: L("The longest you usually have. Shorter days still get shorter sessions.", "הזמן הכי ארוך שבדרך כלל יש לכם. בימים קצרים יותר האימונים יהיו קצרים יותר."))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Self.options, id: \.0) { minutes, symbol in
                    let on = current == minutes
                    Button {
                        withAnimation(.snappy) {
                            for d in OnboardingAnswers.weekdays { model.a.setIn("available_days", [d, "maxMinutes"], .number(Double(minutes))) }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: symbol).font(.title2).foregroundStyle(on ? .white : CoachStyle.accent)
                            Text(minutes >= 120 ? "2h+" : "\(minutes)").font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(on ? .white : .primary)
                            Text(minutes >= 120 ? L("or more", "ויותר") : L("min", "דק׳")).font(.caption.weight(.semibold)).foregroundStyle(on ? .white.opacity(0.85) : .secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 110)
                        .background(on ? CoachStyle.accent : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
                        .scaleEffect(on ? 1.03 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(minutes >= 120 ? L("2 hours or more", "שעתיים ויותר") : L("\(minutes) minutes", "\(minutes) דקות")))
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            Text(lengthHint(current)).font(.subheadline).foregroundStyle(.secondary).padding(.top, 16)
        }
    }
    private func lengthHint(_ m: Int) -> String {
        switch m {
        case ..<40: L("Short and sharp: efficient full-body and interval sessions.", "קצר וחד: אימוני כל הגוף ואינטרוולים יעילים.")
        case ..<70: L("The sweet spot for most plans.", "הנקודה המתוקה לרוב התוכניות.")
        default: L("Room for long runs, rides and full gym sessions.", "יש מקום לריצות ורכיבות ארוכות ואימוני כוח מלאים.")
        }
    }
}

// MARK: - Notifications pre-prompt

/// Explains what the notifications are before iOS asks (asked once; denied → a link to Settings). The prompt isn't shown at
/// launch while the setup is open, so this is where a new account sees it.
struct OBNotificationPermission: View {
    @State private var status: UNAuthorizationStatus?
    @State private var asking = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: status == .authorized || status == .provisional ? "bell.badge.fill" : "bell.fill")
                .font(.title3).foregroundStyle(.white)
                .frame(width: 46, height: 46).background(Theme.urgent, in: .rect(cornerRadius: 14, style: .continuous))
                .symbolEffect(.wiggle, value: status)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                switch status ?? .notDetermined {
                case .authorized, .provisional, .ephemeral:
                    Label(L("Notifications are on", "ההתראות פעילות"), systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
                case .denied:
                    Text(L("Notifications are off", "ההתראות כבויות")).font(.headline)
                    Button(L("Turn on in Settings", "להפעיל בהגדרות")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.subheadline.weight(.semibold))
                default:
                    Text(L("Get reminders from your coach", "לקבל תזכורות מהמאמן")).font(.headline)
                    Button {
                        asking = true
                        Task {
                            await PushRegistrar.shared.start()
                            await refresh()
                            asking = false
                        }
                    } label: {
                        if asking { ProgressView() } else { Text(L("Turn on notifications", "להפעיל התראות")) }
                    }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.small)
                    .accessibilityIdentifier("onboarding.notifications")
                }
            }
            Spacer(minLength: 0)
        }
        .obCard(22)
        .animation(.snappy, value: status)
        .task { await refresh() }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

// MARK: - Connect

/// Optional: Apple Health (steps, workouts, weight, sleep) and the other connections. Skippable, nothing blocks.
struct OBConnect: View {
    var model: CoachOnboardingModel
    @State private var health = HealthSync.shared
    @State private var enabling = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OBHeader(title: L("Connect your data", "חיבור הנתונים שלך"),
                     subtitle: L("Optional. The more your coach sees, the better it adapts — you can connect later in More → Connections.",
                                 "לא חובה. ככל שהמאמן רואה יותר, הוא מתאים את עצמו טוב יותר — אפשר לחבר אחר כך בעוד ← חיבורים."))
            HStack(spacing: 14) {
                Image(systemName: "heart.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 46, height: 46).background(Color(red: 1, green: 0.18, blue: 0.33), in: .rect(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Apple Health").font(.headline)
                    Text(L("Steps, workouts, weight and sleep from your iPhone and Apple Watch.", "צעדים, אימונים, משקל ושינה מהאייפון וה-Apple Watch."))
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !health.available {
                        Text(L("Not available on this device.", "לא זמין במכשיר הזה.")).font(.footnote).foregroundStyle(.secondary)
                    } else if health.enabled {
                        Label(L("Connected", "מחובר"), systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    } else {
                        Button {
                            enabling = true
                            Task { _ = await health.enable(); enabling = false }
                        } label: {
                            if enabling { ProgressView() } else { Text(L("Connect Apple Health", "חיבור Apple Health")) }
                        }
                        .buttonStyle(.glassProminent).tint(Color(red: 1, green: 0.18, blue: 0.33)).controlSize(.small).padding(.top, 4)
                        .accessibilityIdentifier("onboarding.health")
                    }
                }
                Spacer(minLength: 0)
            }
            .obCard(22)
            .animation(.snappy, value: health.enabled)

            NavigationLink { MoreConnectionsView() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "applewatch.watchface").font(.title3).foregroundStyle(.white)
                        .frame(width: 46, height: 46).background(Color.primary.opacity(0.85), in: .rect(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Garmin, Strava and more", "Garmin, Strava ועוד")).font(.headline).foregroundStyle(.primary)
                        Text(model.found?.garminConnected == true ? L("Garmin is connected.", "Garmin מחובר.")
                             : L("Import runs and rides from your watch apps.", "ייבוא ריצות ורכיבות מאפליקציות השעון."))
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .obCard(22)
            }
            .buttonStyle(.plain)
            Label(L("Your data stays yours: only you and your coach see it.", "הנתונים שלכם נשארים שלכם: רק אתם והמאמן רואים אותם."), systemImage: "lock.shield")
                .font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
        }
    }
}

// MARK: - Building your plan

/// The payoff before the reveal: a ring fills while the coach's real steps tick off (the actual preview request runs
/// meanwhile). Calls `onDone` once every step has shown; the reveal waits for both this and the preview.
struct OBBuilding: View {
    var games = false
    var model: CoachOnboardingModel
    var onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var done = 0
    @State private var spin = false

    private var steps: [(String, String)] {
        let a = model.a
        let goal = a.goalStack.first.map(OBText.goal) ?? OBText.goal("general_fitness")
        let days = OnboardingAnswers.weekdays.filter(a.dayOn).count
        var out: [(String, String)] = [("target", L("Aiming at your goal: \(goal)", "מכוונים למטרה: \(goal)"))]
        if games {
            out.append(("lock.fill", L("Locking your game days", "נועלים את ימי המשחק")))
            out.append(("bed.double.fill", L("Placing recovery after games", "מציבים התאוששות אחרי משחקים")))
        } else {
            out.append(("waveform.path.ecg", L("Balancing hard and easy days", "מאזנים בין ימים קשים לקלים")))
        }
        out.append(("calendar", L("Fitting \(OBPlural.sessions(a.totalSessions)) into \(OBPlural.days(days))", "משבצים \(OBPlural.sessions(a.totalSessions)) ב\(OBPlural.days(days))")))
        if a.sessions("run") > 0 || a.sessions("ride") > 0 {
            out.append(("stopwatch", L("Setting your paces and zones", "קובעים קצבים ואזורים")))
        }
        if a.sessions("strength") > 0 {
            out.append(("dumbbell.fill", L("Choosing exercises for your equipment", "בוחרים תרגילים לפי הציוד שלך")))
        }
        out.append(("checkmark.shield.fill", L("Checking 25 safety rules", "בודקים 25 כללי בטיחות")))
        return out
    }

    var body: some View {
        let list = steps
        VStack(spacing: 26) {
            ZStack {
                Circle().stroke(Color(.tertiarySystemFill), lineWidth: 10)
                Circle().trim(from: 0, to: Double(done) / Double(max(1, list.count)))
                    .stroke(AngularGradient(colors: [Theme.accent, Theme.run, CoachStyle.accent, Theme.accent], center: .center),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: done >= list.count ? "checkmark" : "sparkles")
                    .font(.system(size: 40, weight: .semibold)).foregroundStyle(CoachStyle.accent)
                    .contentTransition(.symbolEffect(.replace))
                    .rotationEffect(.degrees(spin && !reduceMotion && done < list.count ? 8 : -8))
            }
            .frame(width: 128, height: 128)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(L("Building your plan…", "בונים את התוכנית שלך…")).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(L("Your coach is putting your answers together.", "המאמן מחבר את התשובות שלך.")).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(list.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(i < done ? Theme.accent : Color(.tertiarySystemFill)).frame(width: 28, height: 28)
                            Image(systemName: i < done ? "checkmark" : s.0).font(.caption.weight(.bold))
                                .foregroundStyle(i < done ? .white : .secondary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        Text(s.1).font(.subheadline.weight(i < done ? .semibold : .regular)).fixedSize(horizontal: false, vertical: true)
                    }
                    .opacity(i <= done ? 1 : 0.35)
                    .offset(x: i <= done || reduceMotion ? 0 : 8)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30)
        .animation(reduceMotion ? nil : Animation.spring(duration: 0.45, bounce: 0.3), value: done)
        .sensoryFeedback(.selection, trigger: done)
        .accessibilityElement(children: .combine)
        .task {
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { spin = true } }
            let count = list.count
            while done < count {
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 250 : 520))
                if Task.isCancelled { return }
                done += 1
            }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { onDone() }
        }
    }
}

// MARK: - Reveal pieces

/// A seal that pops in above "Here's your first week".
struct OBRevealBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    var body: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 46, weight: .semibold))
            .foregroundStyle(.white, Theme.accent)
            .scaleEffect(shown ? 1 : 0.2)
            .opacity(shown ? 1 : 0)
            .symbolEffect(.bounce, value: shown)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
            .onAppear {
                if reduceMotion { shown = true } else { withAnimation(.spring(duration: 0.6, bounce: 0.5)) { shown = true } }
            }
    }
}

/// "Your plan at a glance": the answers that shaped it, in four tiles plus the activities.
struct OBPlanSummary: View {
    var model: CoachOnboardingModel
    var sessions: Int
    var body: some View {
        let a = model.a
        let days = OnboardingAnswers.weekdays.filter(a.dayOn).count
        let minutes = Int(OnboardingAnswers.weekdays.compactMap { a.v["available_days"]?[$0]?["maxMinutes"]?.number }.max() ?? 60)
        let chosen = OnboardingAnswers.sports.filter { a.sessions($0) > 0 }
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                tile("target", Theme.accent, L("Goal", "מטרה"), a.goalStack.first.map(OBText.goal) ?? OBText.goal("general_fitness"))
                tile("figure.mixed.cardio", CoachStyle.accent, L("Week 1", "שבוע 1"), OBPlural.sessions(sessions))
                tile("calendar", Theme.run, L("Training days", "ימי אימון"), OBPlural.days(days))
                tile("clock.fill", Theme.strength, L("Sessions up to", "אימונים עד"), minutes >= 120 ? L("2h+", "שעתיים+") : L("\(minutes) min", "\(minutes) דק׳"))
            }
            if !chosen.isEmpty {
                OBFlow {
                    ForEach(chosen, id: \.self) { s in
                        Label("\(sportName(s)) · \(a.sessions(s))×", systemImage: CoachSport.symbol(s))
                            .font(.subheadline.weight(.semibold)).labelStyle(OBTintedLabel(tint: sportColor(s)))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(sportColor(s).opacity(0.12), in: .capsule)
                    }
                }
            }
        }
        .padding(.bottom, 4)
    }
    private func tile(_ symbol: String, _ tint: Color, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary).labelStyle(OBTintedLabel(tint: tint))
            Text(value).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
