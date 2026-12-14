import Charts
import SwiftUI

/// New AI coach plan (web: app/(app)/run/coach/new/page.tsx): goal → when → current ability → experience →
/// schedule → preview built by the server, then start.
struct RunCoachNewView: View {
    private enum Step: Int, CaseIterable { case goal, when, ability, experience, schedule, preview }

    /// Monday-first, matching the Monday-based training week.
    private static let weekOrder = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    private static let planLengths = [6, 8, 10, 12, 16, 20]
    private static let abilityDistances: [(key: String, km: Double)] = [("FiveK", 5), ("TenK", 10), ("HalfMarathon", 21.0975), ("Marathon", 42.195)]
    private static let goals = ["FiveK", "TenK", "HalfMarathon", "Marathon", "Custom", "GetFaster", "RunFurther", "BuildBase", "ReturnToRunning", "Maintain"]
    private static let nonRaceGoals: Set<String> = ["GetFaster", "BuildBase", "RunFurther", "ReturnToRunning", "Maintain"]

    @Environment(\.dismiss) private var dismiss
    @State private var active = Resource<RunPlan?>("/api/coach/plans/active")
    @State private var step = Step.goal
    @State private var goal = "TenK"
    @State private var fasterAt = "FiveK"
    @State private var customDistance = ""
    @State private var furtherDistance = ""
    @State private var longestRun = ""
    @State private var difficulty = "standard"
    @State private var terrain = "flat"
    @State private var strengthBlocks = false
    @State private var hasRaceDate = true
    @State private var raceDate = Calendar.current.date(byAdding: .day, value: 70, to: Date()) ?? Date()
    @State private var planWeeks = 10
    @State private var targetTime = ""
    @State private var abilityMode = "race"
    @State private var abilityDistance = "FiveK"
    @State private var abilityTime = ""
    @State private var easyPace = ""
    @State private var weeklyDistance = ""
    @State private var experience = "Intermediate"
    @State private var runningDays: Set<String> = ["Tuesday", "Thursday", "Saturday"]
    @State private var longRunDay = "Saturday"
    @State private var strengthDays: Set<String> = []
    @State private var preview: RunPlanPreview?
    @State private var error: String?
    @State private var busy = false

    private var isRaceGoal: Bool { !Self.nonRaceGoals.contains(goal) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count)).tint(Theme.run)
                switch step {
                case .goal: goalStep
                case .when: whenStep
                case .ability: abilityStep
                case .experience: experienceStep
                case .schedule: scheduleStep
                case .preview: if let p = preview { RunPlanPreviewView(preview: p, replacing: (active.value ?? nil) != nil) }
                }
                if let error { ErrorBanner(text: error) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .animation(.snappy, value: step)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("New plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("\(step.rawValue + 1) of \(Step.allCases.count)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            GlassEffectContainer {
                HStack(spacing: 10) {
                    if step != .goal {
                        Button { back() } label: { Text("Back").frame(minWidth: 70, minHeight: 34) }
                            .buttonStyle(.glass)
                    }
                    Button { Task { await next() } } label: {
                        Group {
                            if busy { Text("Building your plan…") } else { Text(step == .preview ? "Start this plan" : "Continue") }
                        }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent).tint(Theme.run)
                    .disabled(busy)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .task { await active.load() }
    }

    // MARK: steps

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("What's your goal?", "Pick a race, or train without one.")
            ForEach(Self.goals, id: \.self) { g in
                option(selected: goal == g, title: RunCopy.goalName(g), detail: goalDesc(g), symbol: goalSymbol(g), color: goalColor(g)) { goal = g }
            }
            if goal == "GetFaster" {
                Picker("Get faster at", selection: $fasterAt) {
                    Text("5K").tag("FiveK")
                    Text("10K").tag("TenK")
                }
                .pickerStyle(.segmented)
            }
            if goal == "Custom" {
                field("Race distance (\(RunFmt.distUnit))", text: $customDistance, prompt: "15", keyboard: .decimalPad)
                Text("Race plans go up to 50 km.").font(.footnote).foregroundStyle(.secondary)
            }
            if goal == "RunFurther" {
                field("Distance to build up to (\(RunFmt.distUnit))", text: $furtherDistance, prompt: "15", keyboard: .decimalPad)
                Text("Between 5 and 42 km. Your long run grows safely towards it.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var whenStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(isRaceGoal ? "When is the race?" : "How long should the plan be?", nil)
            if isRaceGoal {
                Picker("", selection: $hasRaceDate) {
                    Text("Race date").tag(true)
                    Text("No race date yet").tag(false)
                }
                .pickerStyle(.segmented)
            }
            if isRaceGoal && hasRaceDate {
                let cal = Calendar.current
                let lo = cal.date(byAdding: .day, value: 21, to: Date()) ?? Date()
                let hi = cal.date(byAdding: .day, value: 24 * 7, to: Date()) ?? Date()
                DatePicker("Race date", selection: $raceDate, in: lo...hi, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(8)
                    .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            } else {
                Text("Plan length").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Self.planLengths, id: \.self) { w in
                        chip("\(w) weeks", selected: planWeeks == w) { planWeeks = w }
                    }
                }
            }
            if isRaceGoal {
                field("Goal time", text: $targetTime, prompt: "0:50:00", keyboard: .numbersAndPunctuation)
                Text("Optional. Goal paces are capped to what's safe from your current fitness.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var abilityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("How fit are you right now?", "This sets your paces. A recent race is the most accurate.")
            Picker("", selection: $abilityMode) {
                Text("Recent race").tag("race")
                Text("Easy pace").tag("easy")
                Text("My runs").tag("runs")
            }
            .pickerStyle(.segmented)
            switch abilityMode {
            case "race":
                Text("Distance").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Self.abilityDistances, id: \.key) { d in
                        chip(RunCopy.goalName(d.key), selected: abilityDistance == d.key) { abilityDistance = d.key }
                    }
                }
                field("Finish time", text: $abilityTime, prompt: "0:27:30", keyboard: .numbersAndPunctuation)
            case "easy":
                field("Typical easy pace (\(RunFmt.paceUnit))", text: $easyPace, prompt: RunFmt.imperial ? "10:30" : "6:30", keyboard: .numbersAndPunctuation)
            default:
                Card {
                    Text("We'll estimate your fitness from runs logged in the last 90 days, or your experience level.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            field("Current weekly distance (\(RunFmt.distUnit))", text: $weeklyDistance, prompt: "15", keyboard: .decimalPad)
            Text("Roughly what you've averaged over the last month. Leave empty to use your logged runs.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var experienceStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("How would you describe yourself?", nil)
            option(selected: experience == "Beginner", title: "New to running", detail: "Running less than a year or getting back into it.",
                   symbol: "1.circle.fill", color: RunColors.green) { experience = "Beginner" }
            option(selected: experience == "Intermediate", title: "Regular runner", detail: "Running a few times a week, maybe a race or two.",
                   symbol: "2.circle.fill", color: Theme.run) { experience = "Intermediate" }
            option(selected: experience == "Advanced", title: "Experienced", detail: "Years of consistent training and structured workouts.",
                   symbol: "3.circle.fill", color: RunColors.purple) { experience = "Advanced" }
            field("Longest run in the last month (\(RunFmt.distUnit))", text: $longestRun, prompt: "8", keyboard: .decimalPad)
            Text("Optional. Long runs start from here and grow gradually.").font(.footnote).foregroundStyle(.secondary)
            Text("How hard should the plan push?").font(.subheadline.weight(.semibold)).padding(.top, 4)
            Picker("Difficulty", selection: $difficulty) {
                Text("Easier").tag("easier")
                Text("Standard").tag("standard")
                Text("Harder").tag("harder")
            }
            .pickerStyle(.segmented)
            Text(difficulty == "easier" ? "Slower build-up and one hard session a week." : difficulty == "harder" ? "More volume, within safe limits." : "A balanced build-up.")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Where do you usually run?").font(.subheadline.weight(.semibold)).padding(.top, 4)
            Picker("Terrain", selection: $terrain) {
                Text("Flat").tag("flat")
                Text("Rolling").tag("rolling")
                Text("Hilly").tag("hilly")
            }
            .pickerStyle(.segmented)
            Text("Hilly routes get a little more room on easy paces.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var scheduleStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("When can you run?", nil)
            dayToggles(title: "Running days · \(runningDays.count)", hint: "Pick 2–7 days. Spread them out if you can.", selection: $runningDays, tint: Theme.run)
            if !runningDays.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Long run day").font(.subheadline.weight(.semibold))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Self.weekOrder.filter { runningDays.contains($0) }, id: \.self) { d in
                                chip(String(d.prefix(3)), selected: longRunDay == d, tint: RunColors.purple) { longRunDay = d }
                                    .frame(minWidth: 56)
                            }
                        }
                    }
                }
            }
            dayToggles(title: "Strength days", hint: "Optional. Hard runs avoid these days.", selection: $strengthDays, tint: Theme.strength)
            Toggle(isOn: $strengthBlocks) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add runner strength & mobility")
                    Text("Short bodyweight sessions in your plan, kept away from hard runs.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .tint(Theme.strength)
        }
    }

    // MARK: building blocks

    private func heading(_ title: String, _ hint: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title.weight(.bold))
            if let hint { Text(hint).font(.subheadline).foregroundStyle(.secondary) }
        }
    }

    private func option(selected: Bool, title: String, detail: String?, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            action()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 40, height: 40).background(color.opacity(0.15), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(selected ? Theme.run : Color.secondary)
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
            .overlay { if selected { RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.run, lineWidth: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func chip(_ title: String, selected: Bool, tint: Color = Theme.run, action: @escaping () -> Void) -> some View {
        Button {
            action()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? tint : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold))
            TextField(prompt, text: text)
                .keyboardType(keyboard)
                .font(.title3.monospacedDigit())
                .padding(12)
                .background(.background.secondary, in: .rect(cornerRadius: 14, style: .continuous))
        }
    }

    private func dayToggles(title: String, hint: String, selection: Binding<Set<String>>, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(hint).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Self.weekOrder, id: \.self) { d in
                    chip(String(d.prefix(2)), selected: selection.wrappedValue.contains(d), tint: tint) {
                        if selection.wrappedValue.contains(d) { selection.wrappedValue.remove(d) } else { selection.wrappedValue.insert(d) }
                    }
                    .accessibilityLabel(d)
                }
            }
        }
    }

    private func goalDesc(_ g: String) -> String {
        switch g {
        case "FiveK": "5 km · 3.1 miles"
        case "TenK": "10 km · 6.2 miles"
        case "HalfMarathon": "21.1 km · 13.1 miles"
        case "Marathon": "42.2 km · 26.2 miles"
        case "Custom": "Any distance"
        case "GetFaster": "Improve your 5K or 10K"
        case "RunFurther": "Build up to a distance, no race"
        case "ReturnToRunning": "Walk-run your way to 5K"
        case "Maintain": "Keep your fitness ticking over"
        default: "Run more, comfortably"
        }
    }

    private func goalSymbol(_ g: String) -> String {
        switch g {
        case "Custom": "mountain.2.fill"
        case "GetFaster": "bolt.fill"
        case "BuildBase": "leaf.fill"
        case "RunFurther": "arrow.up.right"
        case "ReturnToRunning": "figure.walk"
        case "Maintain": "equal.circle.fill"
        default: "flag.fill"
        }
    }

    private func goalColor(_ g: String) -> Color {
        switch g {
        case "FiveK": Color(light: 0x30b0c7, dark: 0x40c8e0)
        case "TenK": Color(light: 0x0a84ff, dark: 0x409cff)
        case "HalfMarathon": RunColors.purple
        case "Marathon": Color(light: 0xbf5af2, dark: 0xda8fff)
        case "Custom": Color(light: 0x8e8e93, dark: 0x98989d)
        case "GetFaster": RunColors.pink
        case "RunFurther": Color(light: 0xff9f0a, dark: 0xffb340)
        case "ReturnToRunning": Color(light: 0x30b0c7, dark: 0x40c8e0)
        case "Maintain": Color(light: 0x8e8e93, dark: 0x98989d)
        default: RunColors.green
        }
    }

    // MARK: flow

    private func validate() -> String? {
        switch step {
        case .goal:
            if goal == "Custom" {
                let km = RunFmt.number(customDistance).map { RunFmt.fromUnit($0) } ?? 0
                if !(km >= 3 && km <= 50) { return "Race plans cover 3 to 50 km." }
            }
            if goal == "RunFurther" {
                let km = RunFmt.number(furtherDistance).map { RunFmt.fromUnit($0) } ?? 0
                if !(km >= 5 && km <= 42.2) { return "Pick a distance from 5 to 42 km." }
            }
        case .when:
            if isRaceGoal && !targetTime.trimmed.isEmpty && RunFmt.parseDuration(targetTime) == nil { return "Enter a time like 45:00 or 1:05:30." }
        case .ability:
            if abilityMode == "race" && !abilityTime.trimmed.isEmpty && RunFmt.parseDuration(abilityTime) == nil { return "Enter a time like 45:00 or 1:05:30." }
            if abilityMode == "easy" && !easyPace.trimmed.isEmpty && RunFmt.parsePace(easyPace) == nil { return "Enter a pace like 6:30." }
            if !weeklyDistance.trimmed.isEmpty && !((RunFmt.number(weeklyDistance) ?? -1) >= 0) { return "Enter a distance." }
        case .experience:
            if !longestRun.trimmed.isEmpty && !((RunFmt.number(longestRun) ?? -1) >= 0) { return "Enter a distance." }
        case .schedule:
            if runningDays.count < 2 { return "Pick at least two running days." }
        default: break
        }
        return nil
    }

    private func payload() -> RunCreatePlanPayload {
        let planGoal = isRaceGoal ? "Race" : goal
        let goalDistance = goal == "GetFaster" ? fasterAt : goal == "RunFurther" ? "Custom" : (isRaceGoal ? goal : "TenK")
        let further = RunFmt.number(furtherDistance).map { RunFmt.fromUnit($0) }
        let longest = RunFmt.number(longestRun).map { (RunFmt.fromUnit($0) * 10).rounded() / 10 }
        let abilityKm = Self.abilityDistances.first(where: { $0.key == abilityDistance })?.km ?? 5
        let raceSeconds = abilityMode == "race" ? RunFmt.parseDuration(abilityTime) : nil
        let easy = abilityMode == "easy" ? RunFmt.parsePace(easyPace) : nil
        let weekly = RunFmt.number(weeklyDistance).map { RunFmt.fromUnit($0) }
        let days = Self.weekOrder.filter { runningDays.contains($0) }
        let custom = RunFmt.number(customDistance).map { RunFmt.fromUnit($0) }
        return RunCreatePlanPayload(
            goal: planGoal,
            goalDistance: goalDistance,
            goalDistanceKm: goal == "Custom" ? custom : goal == "RunFurther" ? further : nil,
            raceDate: isRaceGoal && hasRaceDate ? DateOnly.string(raceDate) : nil,
            planWeeks: isRaceGoal && hasRaceDate ? nil : planWeeks,
            targetTimeSeconds: isRaceGoal && !targetTime.trimmed.isEmpty ? RunFmt.parseDuration(targetTime) : nil,
            daysPerWeek: days.count,
            runningDays: days,
            strengthDays: Self.weekOrder.filter { strengthDays.contains($0) },
            longRunDay: days.contains(longRunDay) ? longRunDay : days.last,
            baselineWeeklyKm: weekly.map { ($0 * 10).rounded() / 10 },
            experience: experience,
            recentRaceKm: raceSeconds != nil ? abilityKm : nil,
            recentRaceSeconds: raceSeconds,
            // Easy pace is typed per unit; the API wants seconds per km.
            easyPaceSecondsPerKm: easy.map { Int((RunFmt.imperial ? Double($0) / RunFmt.kmPerMile : Double($0)).rounded()) },
            longestRunKm: longest,
            difficulty: difficulty,
            terrain: terrain,
            strengthBlocks: strengthBlocks)
    }

    private func next() async {
        error = validate()
        if error != nil { return }
        if step == .preview {
            await start()
            return
        }
        guard let nextStep = Step(rawValue: step.rawValue + 1) else { return }
        if nextStep == .preview {
            busy = true
            defer { busy = false }
            do {
                preview = try await API.shared.post("/api/coach/plans/preview", payload(), as: RunPlanPreview.self)
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        step = nextStep
    }

    private func back() {
        error = nil
        if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
    }

    private func start() async {
        busy = true
        defer { busy = false }
        do {
            let _: JSONValue = try await API.shared.post("/api/coach/plans", payload(), as: JSONValue.self)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show("Plan created")
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

/// The server-built plan before starting it: shape, fitness, first two weeks and zones.
struct RunPlanPreviewView: View {
    let preview: RunPlanPreview
    let replacing: Bool

    var body: some View {
        let plan = preview.plan
        let fitness = preview.fitness
        let peak = plan.weeks.map(\.plannedKm).max() ?? 0
        let longest = plan.allSessions.filter { $0.type != "Race" }.map(\.targetDistanceKm).max() ?? 0
        let perWeek = Int((Double(plan.allSessions.count) / Double(max(plan.weeks.count, 1))).rounded())
        let prediction: RunPrediction? = plan.goal != "Race" && plan.goal != "GetFaster"
            ? (fitness.predictions.count > 1 ? fitness.predictions[1] : nil)
            : fitness.predictions.first(where: { abs($0.distanceKm - plan.goalDistanceKm) < 0.1 })
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your plan").font(.title.weight(.bold))
                Text("Here's how your training builds. Go back to change anything.").font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("\(plan.weeksTotal) weeks").font(.footnote.weight(.semibold)).textCase(.uppercase).opacity(0.8)
                Text(RunCopy.planTitle(plan)).font(.title2.weight(.bold))
                HStack {
                    stat("Runs a week", "\(perWeek)", nil)
                    stat("Peak week", RunFmt.dist(peak, 0), RunFmt.distUnit)
                    stat("Longest run", RunFmt.dist(longest, 0), RunFmt.distUnit)
                }
                Chart(plan.weeks) { w in
                    BarMark(x: .value("Week", "\(w.weekNumber)"), y: .value("km", w.plannedKm))
                        .foregroundStyle(Color.white.opacity(w.block == "Taper" ? 0.5 : 0.9))
                        .cornerRadius(3)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(height: 70)
                HStack(spacing: 12) {
                    ForEach(["Base", "Build", "Peak", "Taper"].filter { b in plan.weeks.contains { $0.block == b } }, id: \.self) { b in
                        HStack(spacing: 4) {
                            Circle().fill(RunColors.block[b] ?? .white).frame(width: 8, height: 8)
                            Text("\(b) · \(plan.weeks.filter { $0.block == b }.count)")
                        }
                    }
                }
                .font(.caption)
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(LinearGradient(colors: [Color(light: 0x0a84ff, dark: 0x0a84ff), Color(light: 0x5e5ce6, dark: 0x5e5ce6)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 26, style: .continuous))

            Card {
                HStack(spacing: 12) {
                    Image(systemName: "gauge.with.dots.needle.67percent").foregroundStyle(Theme.run)
                        .frame(width: 40, height: 40).background(Theme.run.opacity(0.12), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fitnessSource(fitness.source)).font(.footnote).foregroundStyle(.secondary)
                        Text("VDOT \(Units.trim(fitness.vdot, 1))").font(.headline)
                    }
                }
                Divider()
                HStack(alignment: .top) {
                    if let p = prediction {
                        RunMetric(label: "Today you could run", value: Durations.clock(p.seconds), unit: p.distance)
                    }
                    if plan.goal == "Race" || plan.goal == "GetFaster" {
                        RunMetric(label: "Goal pace", value: RunFmt.pace(fitness.racePace), unit: RunFmt.paceUnit)
                    }
                }
                if let g = fitness.goal {
                    Divider()
                    HStack(alignment: .top) {
                        RunMetric(label: "\(g.distance) today", value: Durations.clock(g.nowSeconds))
                        RunMetric(label: "At the end of the plan", value: Durations.clock(g.planEndSeconds), color: RunColors.green)
                        if let t = g.targetSeconds { RunMetric(label: "Your goal", value: Durations.clock(t)) }
                    }
                    Text(g.note).font(.caption).foregroundStyle(.secondary)
                }
            }

            ForEach(Array(plan.weeks.prefix(2))) { w in
                VStack(alignment: .leading, spacing: 8) {
                    Text("Week \(w.weekNumber) · \(w.block) · \(RunFmt.dist(w.plannedKm, 0)) \(RunFmt.distUnit)")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    ForEach(w.sessions) { s in
                        RunSessionCard(session: s)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Your pace zones")
                Card { RunZonesList(zones: fitness.zones) }
            }
            Label(RunCopy.safetyNote, systemImage: "checkmark.shield").font(.footnote).foregroundStyle(.secondary)
            if replacing {
                Text("This replaces your current plan.").font(.footnote.weight(.medium)).foregroundStyle(Theme.strength)
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).opacity(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title3.weight(.bold).monospacedDigit())
                if let unit { Text(unit).font(.caption.weight(.semibold)).opacity(0.8) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fitnessSource(_ s: String) -> String {
        switch s {
        case "race": "Based on your race result"
        case "easyPace": "Based on your easy pace"
        case "runs": "Based on your logged runs"
        default: "Based on your experience — record runs to refine it"
        }
    }
}
