import Charts
import SwiftUI

/// Training plan (web: app/(app)/run/coach/page.tsx): progress, week picker with sessions and rest days, weekly
/// volume, AI review that adapts the coming weeks, pace zones, and end plan.
struct RunCoachView: View {
    @State private var plan = Resource<RunPlan?>("/api/coach/plans/active")

    var body: some View {
        Group {
            if let wrapped = plan.value {
                if let p = wrapped {
                    RunPlanBody(plan: p)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            EmptyState(symbol: "calendar.badge.plus", title: "Train with a plan",
                                       detail: "A personalised plan with structured workouts and paces matched to your fitness.")
                            NavigationLink { RunCoachNewView() } label: {
                                Label("Create plan", systemImage: "sparkles").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .buttonStyle(.glassProminent).tint(Theme.run)
                        }
                        .padding(16)
                    }
                }
            } else if let e = plan.error {
                ScrollView { ErrorBanner(text: e).padding(16) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Plan")
        .live(plan, every: 60)
    }
}

private struct RunPlanBody: View {
    let plan: RunPlan
    @State private var selected: Int?
    @State private var review: RunPlanReview?
    @State private var reviewing = false
    @State private var confirmEnd = false
    @State private var chartSelection: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = RunPlanMath.currentWeekIndex(plan.weeks)
        let sel = min(selected ?? current, max(plan.weeks.count - 1, 0))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(RunCopy.planTitle(plan)).font(.largeTitle.weight(.bold))
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                progressCard(current: current)
                RunPaceSuggestionCard(planId: plan.id)
                if !plan.weeks.isEmpty {
                    weekPicker(selected: sel, current: current)
                    weekBody(plan.weeks[sel], index: sel)
                }
                volumeChart(selected: sel)
                RunPlanAdaptations(plan: plan)
                tools
                Label(RunCopy.safetyNote, systemImage: "checkmark.shield").font(.footnote).foregroundStyle(.secondary)
                Button(role: .destructive) { confirmEnd = true } label: { Text("End plan").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { RunCoachNewView() } label: { Image(systemName: "plus") }.accessibilityLabel("New plan")
            }
        }
        .onChange(of: chartSelection) { _, v in
            if let v, let n = Int(v), let i = plan.weeks.firstIndex(where: { $0.weekNumber == n }) { selected = i }
        }
        .confirmationDialog("End this plan? Logged runs stay, but the schedule is removed.", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End plan", role: .destructive) {
                Task { await Toaster.shared.run("Plan ended") { try await API.shared.delete("/api/coach/plans/\(plan.id)") } }
            }
        }
    }

    private var subtitle: String {
        var parts = [RunCopy.goalName(plan.goal == "Race" ? plan.goalDistance : plan.goal)]
        if let d = plan.raceDate { parts.append(RunFmt.day(d, .dateTime.day().month(.abbreviated).year())) }
        if let t = plan.targetTimeSeconds { parts.append(Durations.clock(t)) }
        if let d = plan.difficulty, d != "standard" { parts.append(RunCopy2.difficulty(d)) }
        if let t = plan.terrain, t != "flat" { parts.append(RunCopy2.terrain(t)) }
        return parts.joined(separator: " · ")
    }

    private func progressCard(current: Int) -> some View {
        let week = current < plan.weeks.count ? plan.weeks[current] : nil
        let weekProgress = week.map { $0.plannedKm > 0 ? min($0.completedKm / $0.plannedKm, 1) : 0 } ?? 0
        let progress = (Double(current) + weekProgress) / Double(max(plan.weeks.count, 1))
        let block = week?.block ?? "Base"
        let daysToRace: Int? = plan.raceDate.flatMap { DateOnly.parse($0) }.flatMap { d in
            Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: d)).day
        }
        return Card {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Theme.run.opacity(0.15), lineWidth: 8)
                    Circle().trim(from: 0, to: progress).stroke(Theme.run, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(current + 1)").font(.title3.weight(.bold).monospacedDigit())
                        Text("/\(plan.weeks.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(block).font(.footnote.weight(.semibold)).foregroundStyle(Theme.run)
                    Text(RunCopy.blockHint(block)).font(.subheadline)
                    if let d = daysToRace, d >= 0 {
                        Text(d == 0 ? "Race day!" : "\(d) days to go").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func weekPicker(selected sel: Int, current: Int) -> some View {
        HStack(spacing: 4) {
            Button { selected = max(0, sel - 1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 44) }
                .disabled(sel == 0).accessibilityLabel("Previous week")
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(plan.weeks.enumerated()), id: \.offset) { i, w in
                            Button { selected = i } label: {
                                VStack(spacing: 2) {
                                    Text("W\(w.weekNumber)").font(.footnote.weight(.semibold).monospacedDigit())
                                    Circle().fill(i == current ? (i == sel ? Color.white : Theme.run) : .clear).frame(width: 4, height: 4)
                                }
                                .frame(minWidth: 44, minHeight: 44)
                                .foregroundStyle(i == sel ? Color.white : (i < current ? Color.secondary : Color.primary))
                                .background(i == sel ? Theme.run : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear { proxy.scrollTo(sel, anchor: .center) }
                .onChange(of: sel) { _, v in withAnimation { proxy.scrollTo(v, anchor: .center) } }
            }
            Button { selected = min(plan.weeks.count - 1, sel + 1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 44) }
                .disabled(sel >= plan.weeks.count - 1).accessibilityLabel("Next week")
        }
        .tint(Theme.run)
    }

    private func weekBody(_ week: RunPlanWeek, index: Int) -> some View {
        let optional = RunPlanMath.optionalDays(plan, week)
        let progress = week.plannedKm > 0 ? min(week.completedKm / week.plannedKm, 1) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Week \(week.weekNumber)").font(.title3.weight(.bold))
                    Text("\(week.block)\(RunPlanMath.isCutback(plan.weeks, index) ? " · Recovery week" : "") · \(RunFmt.day(week.weekStart, .dateTime.day().month(.abbreviated)))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(RunFmt.dist(week.completedKm, 1))/\(RunFmt.dist(week.plannedKm, 1)) \(RunFmt.distUnit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            ProgressBar(value: progress, total: 1, tint: Theme.run).frame(height: 6)
            VStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    let date = RunFmt.addDays(week.weekStart, i)
                    let sessions = week.sessions.filter { $0.date == date }
                    if sessions.isEmpty {
                        if date >= plan.startDate { RunRestDayRow(date: date, optional: optional[date]) }
                    } else {
                        ForEach(sessions) { s in
                            NavigationLink { RunWorkoutView(sessionId: s.id) } label: {
                                RunSessionCard(session: s)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
                                    .overlay {
                                        if s.date == DateOnly.today && s.status == "Planned" {
                                            RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.run, lineWidth: 2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func volumeChart(selected sel: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Weekly volume")
            Card {
                HStack(spacing: 14) {
                    Label { Text("Planned") } icon: { RoundedRectangle(cornerRadius: 2).fill(Theme.run.opacity(0.25)).frame(width: 10, height: 10) }
                    Label { Text("Completed") } icon: { RoundedRectangle(cornerRadius: 2).fill(Theme.run).frame(width: 10, height: 10) }
                }
                .font(.caption).foregroundStyle(.secondary)
                Chart {
                    ForEach(Array(plan.weeks.enumerated()), id: \.offset) { i, w in
                        BarMark(x: .value("Week", "\(w.weekNumber)"), y: .value("Planned", RunFmt.toUnit(w.plannedKm)), width: .fixed(10), stacking: .unstacked)
                            .foregroundStyle(Theme.run.opacity(i == sel ? 0.45 : 0.2))
                            .cornerRadius(3)
                        BarMark(x: .value("Week", "\(w.weekNumber)"), y: .value("Completed", RunFmt.toUnit(w.completedKm)), width: .fixed(10), stacking: .unstacked)
                            .foregroundStyle(Theme.run)
                            .cornerRadius(3)
                    }
                }
                .chartXSelection(value: $chartSelection)
                .chartYAxis(.hidden)
                .frame(height: 140)
            }
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Plan tools")
            Card {
                Label("Review my training", systemImage: "sparkles").font(.headline).foregroundStyle(Color(light: 0xbf5af2, dark: 0xda8fff))
                Text("Adapts the coming weeks to how training is going, and updates your paces as you get fitter.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let r = review {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(RunCopy.reviewCode(r.code, fallback: r.message))
                        if let a = r.vdotAfter, let b = r.vdotBefore, a != b {
                            Text("Paces updated: VDOT \(Units.trim(b, 1)) → \(Units.trim(a, 1)).").fontWeight(.semibold)
                        }
                    }
                    .font(.subheadline)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
                    .transition(.opacity)
                }
                Button { Task { await runReview() } } label: {
                    Group { if reviewing { ProgressView() } else { Text("Review my training") } }.frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glass)
                .disabled(reviewing)
            }
            if let z = plan.zones {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        RunZonesList(zones: z)
                        Text("A single number for your current running fitness (Jack Daniels). Every target pace comes from it.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                } label: {
                    HStack {
                        Label("Pace zones", systemImage: "gauge.with.dots.needle.67percent")
                        Spacer()
                        if let v = plan.vdot { Text("VDOT \(Units.trim(v, 1))").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .padding(16)
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
                .tint(Theme.run)
            }
        }
    }

    private func runReview() async {
        reviewing = true
        defer { reviewing = false }
        do {
            let r = try await API.shared.post("/api/coach/plans/\(plan.id)/review", EmptyBody(), as: RunPlanReview.self)
            withAnimation { review = r }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

/// Rest day row with optional runner strength / mobility suggestions.
struct RunRestDayRow: View {
    let date: String
    let optional: String?

    var body: some View {
        let today = date == DateOnly.today
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(RunFmt.day(date, .dateTime.weekday(.abbreviated))).font(.caption.weight(.semibold)).textCase(.uppercase)
                    .foregroundStyle(today ? Theme.run : .secondary)
                Text(RunFmt.dayNumber(date)).font(.headline.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text("Rest").font(.subheadline).foregroundStyle(.secondary)
                if let o = optional {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(o == "strength" ? "20 minutes of strength that makes you faster and more injury-resistant."
                                 : "10–15 minutes for hips, calves and hamstrings. Great after a long run.")
                            ForEach(o == "strength" ? Self.strength : Self.mobility, id: \.self) { Text("• \($0)") }
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                    } label: {
                        HStack(spacing: 6) {
                            Label(o == "strength" ? "Runner strength" : "Mobility", systemImage: "dumbbell.fill")
                                .font(.footnote.weight(.medium)).foregroundStyle(Theme.strength)
                            StatusPill(text: "Optional")
                        }
                    }
                    .tint(Theme.strength)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    static let strength = ["Squats · 3 × 12", "Reverse lunges · 3 × 8 each leg", "Glute bridges · 3 × 12",
                           "Single-leg calf raises · 3 × 12", "Side plank · 3 × 30 s each side", "Dead bugs · 3 × 10"]
    static let mobility = ["Leg swings · 10 each direction", "Hip flexor stretch · 45 s each side", "Calf stretch · 45 s each side",
                           "Hamstring stretch · 45 s each side", "Pigeon pose · 60 s each side", "Foam roll quads and calves · 3 min"]
}
