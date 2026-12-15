import SwiftUI

// "New goal" (docs/coach-api.md §5b): a short animated flow — goal type → target → date — that saves the goal on the server
// (PUT /api/coach/me/goal). The server puts it first in the coach's goals and re-plans, so the plan adapts. Today shows the
// active goal with its countdown and progress, and a "Finish setting up your plan" card until the setup is done.

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Models + API

struct CoachActiveGoal: Decodable, Sendable, Hashable {
    struct Goal: Decodable, Sendable, Hashable {
        var kind: String            // run | weight | lift | jump | custom
        var title: String?
        var date: String
        var setOn: String
        var distanceKm: Double?
        var targetSeconds: Int?
        var targetKg: Double?
        var startKg: Double?
        var exerciseId: String?
        var exercise: String?
    }
    struct Progress: Decodable, Sendable, Hashable {
        var daysLeft: Int
        var totalDays: Int
        var timeFraction: Double
        var unit: String?
        var start: Double?
        var current: Double?
        var target: Double?
        var fraction: Double?
        var bestSeconds: Int?
        var currentSource: String?
    }
    var goal: Goal
    var progress: Progress
    /// The coach goal it leads with (race, body_comp, strength, jump_higher, general_fitness).
    var coachGoal: String
}

struct CoachGoalBody: Encodable, Sendable {
    var kind: String
    var title: String?
    var date: String
    var distanceKm: Double?
    var targetSeconds: Int?
    var targetKg: Double?
    var exercise: String?
    var replan: Bool = true
}

extension CoachAPI {
    private struct GoalEnvelope: Decodable, Sendable { var goal: CoachActiveGoal? }
    struct GoalSaved: Decodable, Sendable {
        var goal: CoachActiveGoal
        var onboarded: Bool
    }
    static func goal() async throws -> CoachActiveGoal? { try await API.shared.get("/api/coach/me/goal", as: GoalEnvelope.self).goal }
    static func setGoal(_ body: CoachGoalBody) async throws -> GoalSaved { try await API.shared.put("/api/coach/me/goal", body, as: GoalSaved.self) }
    static func deleteGoal() async throws { try await API.shared.delete("/api/coach/me/goal") }
    static func skipOnboarding() async throws { try await API.shared.post("/api/coach/me/onboarding/skip") }
}

/// The signed-in account's setup state and active goal, shared by Today, Plan and More.
@MainActor @Observable
final class CoachSetupStatus {
    static let shared = CoachSetupStatus()
    /// nil until loaded (or the coach isn't available to this account).
    var onboarded: Bool?
    var goal: CoachActiveGoal?

    func load() async {
        guard !Config.demo else { return }
        guard let s = try? await CoachAPI.settings() else { return }
        onboarded = s.onboarded
        goal = (try? await CoachAPI.goal()) ?? nil
    }
}

extension CoachActiveGoal {
    /// "Run 10K", "Lose 4 kg", "Bench press 100 kg", "Dunk" — the athlete's own title wins.
    @MainActor var displayTitle: String {
        if let t = goal.title, !t.isEmpty { return t }
        let imperial = Session.shared.me?.imperial ?? false
        switch goal.kind {
        case "run": return L("Run \(GoalFormat.distance(goal.distanceKm ?? 0))", "לרוץ \(GoalFormat.distance(goal.distanceKm ?? 0))")
        case "weight":
            if let s = goal.startKg, let t = goal.targetKg {
                let d = GoalFormat.weight(abs(s - t), imperial: imperial)
                return t < s ? L("Lose \(d)", "לרדת \(d)") : L("Gain \(d)", "לעלות \(d)")
            }
            return L("Reach \(GoalFormat.weight(goal.targetKg ?? 0, imperial: imperial))", "להגיע ל-\(GoalFormat.weight(goal.targetKg ?? 0, imperial: imperial))")
        case "lift": return "\(goal.exercise ?? L("Lift", "הרמה")) \(GoalFormat.weight(goal.targetKg ?? 0, imperial: imperial))"
        case "jump": return L("Dunk", "להטביע")
        default: return L("My goal", "המטרה שלי")
        }
    }
    var symbol: String { GoalKind.of(goal)?.symbol ?? "star.fill" }
    var tint: Color { GoalKind.of(goal)?.tint ?? CoachStyle.accent }
}

@MainActor
enum GoalFormat {
    static func distance(_ km: Double) -> String {
        switch km {
        case 5: return L("5K", "5 ק״מ")
        case 10: return L("10K", "10 ק״מ")
        case 21.0975: return L("a half marathon", "חצי מרתון")
        case 42.195: return L("a marathon", "מרתון")
        default: return L("\(km.clean) km", "\(km.clean) ק״מ")
        }
    }
    static func weight(_ kg: Double, imperial: Bool) -> String {
        imperial ? L("\((kg * 2.20462).rounded().clean) lb", "\((kg * 2.20462).rounded().clean) ליברות") : L("\(((kg * 10).rounded() / 10).clean) kg", "\(((kg * 10).rounded() / 10).clean) ק״ג")
    }
}

enum GoalKind: CaseIterable, Identifiable {
    case run, lose, gain, lift, jump, custom
    var id: Self { self }
    /// The server's kind (lose/gain are both weight goals, told apart by the target).
    var serverKind: String {
        switch self {
        case .run: "run"
        case .lose, .gain: "weight"
        case .lift: "lift"
        case .jump: "jump"
        case .custom: "custom"
        }
    }
    /// A stored goal's kind (a weight goal shows as "lose" or "gain" by its target).
    static func of(_ g: CoachActiveGoal.Goal) -> GoalKind? {
        switch g.kind {
        case "run": .run
        case "weight": (g.targetKg ?? 0) > (g.startKg ?? .infinity) ? .gain : .lose
        case "lift": .lift
        case "jump": .jump
        case "custom": .custom
        default: nil
        }
    }
    var symbol: String {
        switch self {
        case .run: "figure.run"
        case .lose: "scalemass.fill"
        case .gain: "figure.strengthtraining.traditional"
        case .lift: "dumbbell.fill"
        case .jump: "basketball.fill"
        case .custom: "star.fill"
        }
    }
    var tint: Color {
        switch self {
        case .run: Theme.run
        case .lose: Color(light: 0xe0457b, dark: 0xff6b9a)
        case .gain, .lift: Theme.strength
        case .jump: Theme.hoops
        case .custom: CoachStyle.accent
        }
    }
    @MainActor var title: String {
        switch self {
        case .run: L("Run a distance", "לרוץ מרחק")
        case .lose: L("Lose weight", "לרדת במשקל")
        case .gain: L("Build muscle", "לבנות שריר")
        case .lift: L("Lift a number", "להרים משקל יעד")
        case .jump: L("Dunk / jump higher", "להטביע / לקפוץ גבוה יותר")
        case .custom: L("Something else", "משהו אחר")
        }
    }
    @MainActor var example: String {
        switch self {
        case .run: L("e.g. a 10K in 8 weeks", "למשל 10 ק״מ בעוד 8 שבועות")
        case .lose: L("e.g. lose 4 kg", "למשל לרדת 4 ק״ג")
        case .gain: L("e.g. +3 kg of muscle", "למשל +3 ק״ג שריר")
        case .lift: L("e.g. bench 100 kg", "למשל לחיצת חזה 100 ק״ג")
        case .jump: L("Power, plyos and legs", "כוח מתפרץ, פליומטריקה ורגליים")
        case .custom: L("Name it, set a date", "נותנים שם וקובעים תאריך")
        }
    }
}

// MARK: - New goal flow

/// Goal type → target → date, one question per screen, with a progress bar, spring transitions and haptics.
struct NewGoalFlow: View {
    var onSaved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step: Int, CaseIterable { case kind, target, date, done }
    @State private var step: Step = .kind
    @State private var forward = true
    @State private var kind: GoalKind?
    @State private var distanceKm: Double = 10
    @State private var targetSeconds: Int?
    @State private var targetWeight: Double = 0      // in the athlete's units
    @State private var exercise = "Bench press"
    @State private var title = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 56, to: .now) ?? .now
    @State private var saving = false
    @State private var error: String?
    @State private var saved: CoachActiveGoal?
    @State private var savedOnboarded = true
    @State private var setup = false
    @FocusState private var focused: Bool

    private var imperial: Bool { Session.shared.me?.imperial ?? false }
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now }
    private var latest: Date { Calendar.current.date(byAdding: .year, value: 2, to: .now) ?? .now }
    private var weeks: Int { max(1, ((Calendar.current.dateComponents([.day], from: .now, to: date).day ?? 0) + 6) / 7) }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    switch step {
                    case .kind: kindStep
                    case .target: targetStep
                    case .date: dateStep
                    case .done: doneStep
                    }
                }
                .id(step)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { footer }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step != .done {
                        Button { if step == .kind { dismiss() } else { move(Step(rawValue: step.rawValue - 1)!, forward: false) } } label: {
                            Image(systemName: step == .kind ? "xmark" : "chevron.backward")
                        }
                        .accessibilityLabel(Text(step == .kind ? L("Close", "סגירה") : L("Back", "חזרה")))
                    }
                }
                ToolbarItem(placement: .principal) {
                    if step != .done { OBProgressBar(index: step.rawValue, count: 3) }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $setup, onDismiss: { onSaved(); dismiss() }) { CoachOnboardingView(redo: false) {} }
        }
        .interactiveDismissDisabled(saving)
        .sensoryFeedback(.impact(weight: .light), trigger: step)
        .task { await prefillWeight() }
    }

    // MARK: Steps

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            OBHeader(kicker: L("New goal", "מטרה חדשה"), title: L("What are you going for?", "על מה הולכים?"),
                     subtitle: L("Your plan adapts to it right away.", "התוכנית מתאימה את עצמה מיד."))
            ForEach(GoalKind.allCases) { k in
                OBCard(selected: kind == k, title: k.title, detail: k.example, symbol: k.symbol, tint: k.tint) {
                    kind = k
                    defaultsFor(k)
                    move(.target, forward: true)
                }
            }
        }
    }

    @ViewBuilder private var targetStep: some View {
        switch kind ?? .custom {
        case .run:
            VStack(alignment: .leading, spacing: 0) {
                OBHeader(title: L("How far?", "איזה מרחק?"), subtitle: L("And a target time if you have one.", "וזמן יעד, אם יש."))
                OBFlow {
                    ForEach([5.0, 10, 21.0975, 42.195], id: \.self) { d in
                        OBChip(title: GoalFormat.distance(d), selected: abs(distanceKm - d) < 0.001, tint: Theme.run) { distanceKm = d }
                    }
                }
                OBLabel(text: L("Target time (optional)", "זמן יעד (לא חובה)"))
                VStack(spacing: 6) {
                    OBTimeWheels(seconds: $targetSeconds)
                    if let s = targetSeconds, distanceKm > 0 {
                        Text(L("That's \(fmtPace(Int(Double(s) / distanceKm), imperial: imperial)) \(imperial ? "/mi" : "/km")",
                               "זה \(fmtPace(Int(Double(s) / distanceKm), imperial: imperial)) \(imperial ? "למייל" : "לק״מ")"))
                            .font(.headline).foregroundStyle(Theme.run).monospacedDigit()
                    } else {
                        Text(L("Just finish strong", "רק לסיים חזק")).font(.headline).foregroundStyle(.secondary)
                    }
                }
                .obCard(22)
            }
        case .lose, .gain:
            VStack(alignment: .leading, spacing: 0) {
                OBHeader(title: L("What's your target weight?", "מה משקל היעד?"),
                         subtitle: kind == .lose ? L("Aim for about 0.5 kg a week — steady beats fast.", "כדאי לכוון לבערך חצי ק״ג בשבוע — יציב עדיף על מהיר.")
                            : L("Muscle comes slowly: about 0.25 kg a week is realistic.", "שריר נבנה לאט: בערך רבע ק״ג בשבוע זה ריאלי."))
                numberCard(value: $targetWeight, step: imperial ? 1 : 0.5, unit: imperial ? L("lb", "ליברות") : L("kg", "ק״ג"), tint: kind!.tint)
            }
        case .lift:
            VStack(alignment: .leading, spacing: 0) {
                OBHeader(title: L("Which lift, and how much?", "איזו הרמה, וכמה?"))
                OBFlow {
                    ForEach(["Bench press", "Squat", "Deadlift", "Overhead press", "Pull-up"], id: \.self) { e in
                        OBChip(title: liftName(e), selected: exercise == e, tint: Theme.strength) { exercise = e }
                    }
                }
                TextField(L("Exercise", "תרגיל"), text: $exercise)
                    .textInputAutocapitalization(.words).focused($focused)
                    .padding(12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14, style: .continuous))
                    .padding(.top, 10)
                OBLabel(text: L("Target", "יעד"))
                numberCard(value: $targetWeight, step: imperial ? 5 : 2.5, unit: imperial ? L("lb", "ליברות") : L("kg", "ק״ג"), tint: Theme.strength)
            }
        case .jump:
            VStack(alignment: .leading, spacing: 10) {
                OBHeader(title: L("Name the goal", "איך לקרוא למטרה?"), subtitle: L("The plan adds power, plyos and leg strength.", "התוכנית מוסיפה כוח מתפרץ, פליומטריקה וכוח רגליים."))
                OBFlow {
                    ForEach([L("Dunk", "להטביע"), L("Touch the rim", "לגעת בטבעת"), L("Jump higher", "לקפוץ גבוה יותר")], id: \.self) { t in
                        OBChip(title: t, selected: title == t, tint: Theme.hoops) { title = t }
                    }
                }
            }
        case .custom:
            VStack(alignment: .leading, spacing: 10) {
                OBHeader(title: L("What's the goal?", "מה המטרה?"), subtitle: L("Anything that matters to you. The plan keeps you generally fit for it.", "כל דבר שחשוב לכם. התוכנית שומרת על כושר כללי בשבילו."))
                TextField(L("e.g. Hike Masada", "למשל לטפס למצדה"), text: $title)
                    .font(.title3).focused($focused)
                    .padding(14).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                    .onAppear { focused = true }
            }
        }
    }

    private var dateStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            OBHeader(title: L("By when?", "עד מתי?"), subtitle: L("A date makes it real — your plan counts down to it.", "תאריך הופך את זה לאמיתי — התוכנית סופרת אליו לאחור."))
            OBFlow {
                ForEach([4, 8, 12, 16, 24], id: \.self) { w in
                    let d = Calendar.current.date(byAdding: .day, value: w * 7, to: .now) ?? .now
                    OBChip(title: OBPlural.weeks(w), selected: Calendar.current.isDate(d, inSameDayAs: date), tint: kind?.tint ?? CoachStyle.accent) { date = d }
                }
            }
            DatePicker(L("Date", "תאריך"), selection: $date, in: tomorrow...latest, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(kind?.tint ?? CoachStyle.accent)
                .obCard(22)
                .padding(.top, 12)
            Text(OBPlural.weeksAway(weeks)).font(.headline).foregroundStyle(kind?.tint ?? CoachStyle.accent).padding(.top, 10)
                .contentTransition(.numericText()).animation(.snappy, value: weeks)
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent).padding(.top, 8) }
        }
    }

    private var doneStep: some View {
        VStack(spacing: 16) {
            OBRevealBadge().padding(.top, 30)
            Text(L("Goal set!", "המטרה נקבעה!")).font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
            if let g = saved {
                Label(g.displayTitle, systemImage: g.symbol).font(.title3.weight(.semibold)).foregroundStyle(g.tint)
                Text(OBPlural.daysLeft(g.progress.daysLeft)).font(.headline).foregroundStyle(.secondary)
            }
            Text(savedOnboarded ? L("Your coach re-planned the coming weeks around it. You can undo a re-planned week for 10 minutes from the plan.",
                                    "המאמן תכנן מחדש את השבועות הקרובים סביבה. אפשר לבטל שבוע שתוכנן מחדש במשך 10 דקות מהתוכנית.")
                 : L("Finish your setup and your coach builds a plan for it.", "מסיימים את ההגדרה והמאמן בונה תוכנית בשבילה."))
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        VStack(spacing: 8) {
            switch step {
            case .kind: EmptyView()
            case .target:
                Button { move(.date, forward: true) } label: { Text(L("Continue", "המשך")).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(kind?.tint ?? CoachStyle.accent).controlSize(.large)
                    .disabled(targetBlocker != nil)
                if let b = targetBlocker { Text(b).font(.footnote).foregroundStyle(.secondary) }
            case .date:
                Button { Task { await save() } } label: {
                    Group { if saving { ProgressView() } else { Text(L("Set goal", "לקבוע מטרה")) } }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(kind?.tint ?? CoachStyle.accent).controlSize(.large)
                .disabled(saving)
                .accessibilityIdentifier("goal.save")
            case .done:
                if savedOnboarded {
                    Button { onSaved(); dismiss() } label: { Text(L("See my plan", "לתוכנית שלי")).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.large)
                } else {
                    Button { setup = true } label: { Text(L("Finish setting up my plan", "לסיים להגדיר את התוכנית")).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).tint(CoachStyle.accent).controlSize(.large)
                    Button(L("Later", "אחר כך")) { onSaved(); dismiss() }.font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 640).frame(maxWidth: .infinity)
        .background(step == .kind ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Material.bar))
    }

    private var targetBlocker: String? {
        switch kind ?? .custom {
        case .run:
            if let s = targetSeconds, !OnboardingAnswers.paceOk(s, distanceKm) { return L("That time is off the charts — check it", "הזמן הזה לא הגיוני — כדאי לבדוק") }
            return nil
        case .lose, .gain:
            let kg = toKg(targetWeight)
            return kg < 30 || kg > 300 ? L("Enter a target weight", "צריך להזין משקל יעד") : nil
        case .lift:
            if exercise.trimmed.isEmpty { return L("Name the lift", "צריך לבחור תרגיל") }
            let kg = toKg(targetWeight)
            return kg < 1 || kg > 500 ? L("Enter a target weight", "צריך להזין משקל יעד") : nil
        case .jump: return nil
        case .custom: return title.trimmed.isEmpty ? L("Name the goal", "צריך לתת שם למטרה") : nil
        }
    }

    // MARK: Helpers

    private func move(_ to: Step, forward: Bool) {
        focused = false
        self.forward = forward
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.2)) { step = to }
    }

    private func defaultsFor(_ k: GoalKind) {
        error = nil
        switch k {
        case .run: date = Calendar.current.date(byAdding: .day, value: 56, to: .now) ?? date
        case .jump: if title.isEmpty { title = L("Dunk", "להטביע") }; date = Calendar.current.date(byAdding: .day, value: 168, to: .now) ?? date
        case .lift: targetWeight = imperial ? 225 : 100; date = Calendar.current.date(byAdding: .day, value: 84, to: .now) ?? date
        case .lose, .gain:
            date = Calendar.current.date(byAdding: .day, value: 84, to: .now) ?? date
            if let w = currentKg {
                let target = k == .lose ? w - 4 : w + 3
                targetWeight = imperial ? (target * 2.20462).rounded() : (target * 2).rounded() / 2
            } else if targetWeight == 0 { targetWeight = imperial ? 165 : 75 }
        case .custom: if [L("Dunk", "להטביע"), L("Touch the rim", "לגעת בטבעת"), L("Jump higher", "לקפוץ גבוה יותר")].contains(title) { title = "" }
        }
    }

    @State private var currentKg: Double?
    private func prefillWeight() async {
        struct Entry: Decodable { var value: Double }
        if let list = try? await API.shared.get("/api/body/measurements?type=Weight&from=\(TodayDay.add(DateOnly.today, -180))", as: [Entry].self), let w = list.first?.value { currentKg = w }
    }

    private func toKg(_ v: Double) -> Double { imperial ? v / 2.20462 : v }

    private func liftName(_ e: String) -> String {
        switch e {
        case "Bench press": L("Bench press", "לחיצת חזה")
        case "Squat": L("Squat", "סקוואט")
        case "Deadlift": L("Deadlift", "דדליפט")
        case "Overhead press": L("Overhead press", "לחיצת כתפיים")
        default: L("Pull-up", "מתח")
        }
    }

    private func save() async {
        guard let kind else { return }
        saving = true
        error = nil
        defer { saving = false }
        var body = CoachGoalBody(kind: kind.serverKind, title: title.trimmed.isEmpty ? nil : String(title.trimmed.prefix(80)), date: DateOnly.string(date))
        switch kind {
        case .run: body.distanceKm = distanceKm; body.targetSeconds = targetSeconds
        case .lose, .gain: body.targetKg = (toKg(targetWeight) * 10).rounded() / 10
        case .lift: body.targetKg = (toKg(targetWeight) * 10).rounded() / 10; body.exercise = String(exercise.trimmed.prefix(60))
        case .jump, .custom: break
        }
        do {
            let r = try await CoachAPI.setGoal(body)
            saved = r.goal
            savedOnboarded = r.onboarded
            CoachSetupStatus.shared.goal = r.goal
            Refresh.shared.bump()
            move(.done, forward: true)
        } catch let e as APIError {
            error = e.fields.values.first?.first ?? e.message
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func numberCard(value: Binding<Double>, step: Double, unit: String, tint: Color) -> some View {
        HStack(spacing: 16) {
            Button { value.wrappedValue = max(0, value.wrappedValue - step) } label: { Image(systemName: "minus").font(.title2.weight(.bold)).frame(width: 52, height: 52) }
                .buttonStyle(.glass).accessibilityLabel(Text(L("Less", "פחות")))
            VStack(spacing: 2) {
                TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.center)
                    .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(tint).focused($focused)
                    .contentTransition(.numericText())
                    .accessibilityLabel(Text(unit))
                Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                if let w = currentKg, kind == .lose || kind == .gain {
                    Text(L("Now: \(GoalFormat.weight(w, imperial: imperial))", "עכשיו: \(GoalFormat.weight(w, imperial: imperial))")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            Button { value.wrappedValue += step } label: { Image(systemName: "plus").font(.title2.weight(.bold)).frame(width: 52, height: 52) }
                .buttonStyle(.glass).accessibilityLabel(Text(L("More", "יותר")))
        }
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.selection, trigger: value.wrappedValue)
        .animation(.snappy, value: value.wrappedValue)
        .obCard(22)
        .padding(.top, 4)
    }
}

// MARK: - Today cards

/// Until the setup is done: "Finish setting up your plan". With a goal: its countdown and progress. Shown on Today.
struct CoachPlanCards: View {
    @State private var status = CoachSetupStatus.shared
    @State private var setupOpen = false
    @State private var newGoal = false
    @State private var confirmRemove = false

    var body: some View {
        VStack(spacing: 12) {
            if status.onboarded == false { resumeCard }
            if let g = status.goal { goalCard(g) }
        }
        .task { await status.load() }
        .onChange(of: Refresh.shared.tick) { _, _ in Task { await status.load() } }
        .fullScreenCover(isPresented: $setupOpen, onDismiss: { Task { await status.load() } }) { CoachOnboardingView(redo: false) {} }
        .sheet(isPresented: $newGoal) { NewGoalFlow { Task { await status.load() } } }
        .confirmationDialog(L("Remove this goal?", "להסיר את המטרה?"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(L("Remove goal", "הסרת המטרה"), role: .destructive) {
                Task { try? await CoachAPI.deleteGoal(); await status.load() }
            }
        } message: { Text(L("Your plan keeps its current settings.", "התוכנית שומרת על ההגדרות הנוכחיות.")) }
    }

    private var resumeCard: some View {
        Button { setupOpen = true } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Theme.accent, CoachStyle.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "sparkles").font(.title3.weight(.semibold)).foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Finish setting up your plan", "לסיים להגדיר את התוכנית")).font(.headline).foregroundStyle(.primary)
                    Text(L("A few taps: your goal, days and sports. Then your coach plans your week.", "כמה לחיצות: מטרה, ימים וענפים. ואז המאמן מתכנן לכם את השבוע."))
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(CoachStyle.accent.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.finishSetup")
    }

    private func goalCard(_ g: CoachActiveGoal) -> some View {
        let p = g.progress
        let fraction = p.fraction ?? p.timeFraction
        let imperial = Session.shared.me?.imperial ?? false
        return HStack(spacing: 14) {
            ZStack {
                Circle().stroke(g.tint.opacity(0.18), lineWidth: 7)
                Circle().trim(from: 0, to: max(0.02, fraction)).stroke(g.tint, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: g.symbol).font(.headline).foregroundStyle(g.tint)
            }
            .frame(width: 56, height: 56)
            .animation(.spring(duration: 0.8), value: fraction)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Your goal", "המטרה שלך").uppercased()).font(.caption2.weight(.bold)).foregroundStyle(g.tint)
                Text(g.displayTitle).font(.headline).lineLimit(2)
                Text(detail(g, imperial: imperial)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(L("\(Int((fraction * 100).rounded())) percent", "\(Int((fraction * 100).rounded())) אחוז")))
            Spacer(minLength: 0)
            Menu {
                Button { newGoal = true } label: { Label(L("New goal", "מטרה חדשה"), systemImage: "plus") }
                Button(role: .destructive) { confirmRemove = true } label: { Label(L("Remove goal", "הסרת המטרה"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.headline).foregroundStyle(.secondary).frame(width: 36, height: 36)
            }
            .accessibilityLabel(Text(L("Goal options", "אפשרויות המטרה")))
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("today.goal")
    }

    private func detail(_ g: CoachActiveGoal, imperial: Bool) -> String {
        let left = OBPlural.daysLeft(g.progress.daysLeft)
        let p = g.progress
        switch g.goal.kind {
        case "weight", "lift":
            if let c = p.current, let t = p.target {
                return "\(left) · \(GoalFormat.weight(c, imperial: imperial)) → \(GoalFormat.weight(t, imperial: imperial))"
            }
            return left
        case "run":
            if let best = p.bestSeconds { return "\(left) · " + L("best \(fmtDuration(best))", "שיא \(fmtDuration(best))") }
            if let c = p.current, let t = p.target {
                return "\(left) · " + L("longest run \(c.clean) of \(t.clean) km", "הריצה הארוכה \(c.clean) מתוך \(t.clean) ק״מ")
            }
            return left
        default: return left
        }
    }
}

/// A "New goal" button for toolbars (Plan tab).
struct NewGoalButton: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: { Image(systemName: "target") }
            .accessibilityLabel(Text(L("New goal", "מטרה חדשה")))
            .accessibilityIdentifier("plan.newGoal")
            .sheet(isPresented: $open) { NewGoalFlow { Task { await CoachSetupStatus.shared.load() } } }
    }
}
