import Charts
import SwiftUI
import UniformTypeIdentifiers

/// What the full-screen recorder opens with: an open run or a guided plan session.
struct RunRecordTarget: Identifiable {
    let sessionId: String?
    var id: String { sessionId ?? "open" }
}

/// Run home (web: app/(app)/run/page.tsx): today's workout or Start run, this week of the plan, weekly load,
/// shortcuts (plan, progress, log, Garmin import), recent runs and shoes.
struct RunHomeView: View {
    @State private var plan = Resource<RunPlan?>("/api/coach/plans/active")
    @State private var runs = Resource<[RunActivity]>("/api/runs/?page=1&pageSize=20")
    @State private var weekly = Resource<[RunWeek]>("/api/runs/weekly?weeks=8")
    @State private var garmin = Resource<GarminStatus>("/api/garmin/status")
    @State private var recorder = RunRecorder.run
    @State private var record: RunRecordTarget?
    @State private var importing = false
    @State private var howTo = false
    @State private var importBusy = false

    private var activePlan: RunPlan? { plan.value ?? nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if recorder.isActive { inProgressBanner }
                hero
                if let p = activePlan {
                    NavigationLink { RunCoachView() } label: { RunWeekStrip(plan: p) }.buttonStyle(.plain)
                } else if plan.value != nil {
                    NavigationLink { RunCoachNewView() } label: { noPlanHero }.buttonStyle(.plain)
                }
                weeklyLoad
                shortcuts
                recentRuns
                RunGearSection()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Run")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CoachAskButton() }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { RunToolsView() } label: { Image(systemName: "function") }
                    .accessibilityLabel("Pace tools")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { RunLogView(editing: nil) } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Log manually")
            }
        }
        .live(every: 30) {
            await plan.load()
            await runs.load()
            await weekly.load()
            await garmin.load()
        }
        .fullScreenCover(item: $record) { t in RunRecordView(sessionId: t.sessionId) }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.importTypes) { result in
            if case .success(let url) = result { Task { await importFile(url) } }
        }
        .sheet(isPresented: $howTo) { howToSheet }
    }

    // MARK: sections

    private var inProgressBanner: some View {
        Button { record = RunRecordTarget(sessionId: recorder.rec?.sessionId) } label: {
            HStack(spacing: 12) {
                Image(systemName: recorder.rec?.status == .running ? "record.circle" : "pause.circle.fill")
                    .font(.title2).foregroundStyle(recorder.rec?.status == .running ? Theme.urgent : Theme.waiting)
                    .symbolEffect(.pulse, isActive: recorder.rec?.status == .running)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recorder.rec?.status == .finished ? "Run waiting to be saved" : "Run in progress").font(.headline)
                    Text("\(RunFmt.dist(recorder.rec?.distanceKm ?? 0)) \(RunFmt.distUnit) · \(Durations.clock(recorder.elapsed))")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var hero: some View {
        let sessions = activePlan?.allSessions ?? []
        let today = DateOnly.today
        let todaySession = sessions.first(where: { $0.date == today && $0.status == "Planned" }) ?? sessions.first(where: { $0.date == today })
        let next = sessions.first(where: { $0.date > today && $0.status == "Planned" })

        if let s = todaySession, s.status == "Planned" {
            let color = RunColors.type(s.type)
            Card {
                NavigationLink { RunWorkoutView(sessionId: s.id) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Today's workout").font(.footnote.weight(.semibold)).textCase(.uppercase).foregroundStyle(color)
                        HStack {
                            Text(RunCopy.sessionTitle(workout: s.workout, title: s.title)).font(.title2.weight(.bold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        Text("\(RunFmt.dist(s.targetDistanceKm, 1)) \(RunFmt.distUnit) · \(RunFmt.shortDuration(s.estimatedSeconds))")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        if !s.stepList.isEmpty { RunStepBar(steps: s.stepList, height: 40).padding(.top, 6) }
                    }
                }
                .buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button { record = RunRecordTarget(sessionId: s.id) } label: {
                        Label("Start workout", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent).tint(Theme.run)
                    Button { record = RunRecordTarget(sessionId: nil) } label: {
                        Image(systemName: "map").font(.headline).frame(width: 34, height: 34)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Open run")
                }
                .padding(.top, 4)
            }
        } else {
            VStack(spacing: 12) {
                Button { record = RunRecordTarget(sessionId: nil) } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "play.fill").font(.system(size: 28, weight: .bold))
                            .frame(width: 64, height: 64).background(Color.white.opacity(0.2), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Start run").font(.title2.weight(.bold))
                            Text("Track any run with GPS").font(.subheadline).opacity(0.85)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(20)
                    .background(LinearGradient(colors: [Color(light: 0x0a84ff, dark: 0x0a84ff), Color(light: 0x0060df, dark: 0x0050c0)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 26, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("run.start")

                if activePlan != nil {
                    Card {
                        if todaySession?.status != "Completed" {
                            Text("Rest day").font(.headline)
                            Text("Recovery is training too. Walk, stretch and sleep well.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if let n = next {
                            if todaySession?.status != "Completed" { Divider() }
                            NavigationLink { RunWorkoutView(sessionId: n.id) } label: {
                                HStack(spacing: 12) {
                                    Capsule().fill(RunColors.type(n.type)).frame(width: 4, height: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Next up · \(n.date == RunFmt.addDays(DateOnly.today, 1) ? "Tomorrow" : RunFmt.day(n.date, .dateTime.weekday(.wide)))")
                                            .font(.footnote).foregroundStyle(.secondary)
                                        Text(RunCopy.sessionTitle(workout: n.workout, title: n.title)).font(.headline).lineLimit(1)
                                    }
                                    Spacer()
                                    Text("\(RunFmt.dist(n.targetDistanceKm, 1)) \(RunFmt.distUnit)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var noPlanHero: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar").font(.title3).foregroundStyle(Theme.run)
                .frame(width: 44, height: 44).background(Theme.run.opacity(0.12), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("Train with a plan").font(.headline)
                Text("A personalised plan with structured workouts and paces matched to your fitness.")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            StatusPill(text: "Create plan", color: Theme.run)
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private var weeklyLoad: some View {
        if let weeks = weekly.value, !weeks.isEmpty {
            let current = weeks.last(where: { $0.weekStart >= Self.mondayString() })
            NavigationLink { RunProgressView() } label: {
                Card {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Weekly load").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(RunFmt.dist(current?.distanceKm ?? 0, 1)).font(.title.weight(.bold).monospacedDigit())
                                Text(RunFmt.distUnit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            Text("\(current?.runs ?? 0) runs · load \(Int((current?.trainingLoad ?? 0).rounded()))")
                                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Chart(weeks) { w in
                            BarMark(x: .value("Week", w.weekStart), y: .value("Distance", RunFmt.toUnit(w.distanceKm)))
                                .foregroundStyle(Theme.run.opacity(w.id == current?.id ? 1 : 0.35))
                                .cornerRadius(3)
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(width: 130, height: 56)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var shortcuts: some View {
        VStack(spacing: 0) {
            if garmin.value?.available == true {
                NavigationLink { CoachView() } label: { shortcutRow("heart.text.square.fill", CoachStyle.accent, String(localized: "Personal coach"), String(localized: "Readiness, goals and insights from your Garmin")) }
                Divider().padding(.leading, 58)
            }
            if let p = activePlan {
                NavigationLink { RunCoachView() } label: { shortcutRow("calendar", RunColors.purple, "Your plan", RunCopy.planTitle(p)) }
                Divider().padding(.leading, 58)
            }
            NavigationLink { RunProgressView() } label: { shortcutRow("chart.bar.fill", Color(light: 0xff9f0a, dark: 0xff9f0a), "Progress", nil) }
            Divider().padding(.leading, 58)
            NavigationLink { RunTrainingLogView() } label: { shortcutRow("calendar.day.timeline.left", RunColors.green, "Training log", "Calendar, totals and goals") }
            Divider().padding(.leading, 58)
            NavigationLink { RunSegmentsView() } label: { shortcutRow("point.topleft.down.to.point.bottomright.curvepath", RunColors.pink, "Segments", "Your stretches and friends' times") }
            Divider().padding(.leading, 58)
            NavigationLink { RunRoutesView() } label: { shortcutRow("map.fill", Theme.run, "Routes", "Build, save and send to your watch") }
            Divider().padding(.leading, 58)
            NavigationLink { RunLogView(editing: nil) } label: { shortcutRow("square.and.pencil", Color(light: 0x30b0c7, dark: 0x40c8e0), "Log manually", nil) }
            Divider().padding(.leading, 58)
            Button { importing = true } label: {
                shortcutRow("square.and.arrow.down", RunColors.green, "Import from Garmin", "GPX or TCX file from any watch")
            }
            .disabled(importBusy)
            Divider().padding(.leading, 58)
            Button { howTo = true } label: {
                Label("How do I get my Garmin runs in?", systemImage: "questionmark.circle").font(.subheadline)
                    .foregroundStyle(Theme.run).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 16)
            }
        }
        .buttonStyle(.plain)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func shortcutRow(_ symbol: String, _ color: Color, _ title: String, _ subtitle: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .frame(width: 32, height: 32).background(color.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).frame(minHeight: 56)
        .contentShape(.rect)
    }

    @ViewBuilder private var recentRuns: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Recent runs")
            if let e = runs.error, runs.value == nil {
                ErrorBanner(text: e)
            } else if let list = runs.value {
                if list.isEmpty {
                    EmptyState(symbol: "figure.run", title: "No runs yet", detail: "No runs yet. Your first one is a tap away.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(list.prefix(15))) { r in
                            NavigationLink { RunDetailView(runId: r.id) } label: { RunListRow(run: r) }.buttonStyle(.plain)
                            if r.id != list.prefix(15).last?.id { Divider().padding(.leading, 66) }
                        }
                    }
                    .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    private var howToSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(Self.garminSteps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(i + 1)").font(.footnote.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 26, height: 26).background(Theme.run, in: .circle)
                            Text(step).font(.subheadline)
                        }
                    }
                } footer: {
                    Text("The file carries your watch's heart rate, so FORMA counts every second in each zone, just like Garmin does. Distance from the watch is used too, so treadmill runs work.")
                }
                Section {
                    Button {
                        howTo = false
                        importing = true
                    } label: { Label("Import from Garmin", systemImage: "square.and.arrow.down") }
                }
            }
            .navigationTitle("Garmin import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { howTo = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: actions

    private func importFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            Toaster.shared.show("Couldn't read that file.", error: true)
            return
        }
        importBusy = true
        let name = url.lastPathComponent
        let mime = name.lowercased().hasSuffix(".tcx") ? "application/vnd.garmin.tcx+xml" : "application/gpx+xml"
        await Toaster.shared.run("Run imported.") {
            let _: JSONValue = try await API.shared.upload("/api/runs/import/gpx", fileName: name, mimeType: mime, data: data,
                                                           fields: ["type": "Easy"], as: JSONValue.self)
        }
        importBusy = false
    }

    static let importTypes: [UTType] = {
        var t: [UTType] = [.xml]
        for ext in ["gpx", "tcx"] { if let u = UTType(filenameExtension: ext) { t.append(u) } }
        return t
    }()

    static let garminSteps = [
        "Open connect.garmin.com in your browser (the Garmin Connect app can't export files).",
        "Open the run, tap the ⚙ gear icon and choose “Export to TCX” (or GPX).",
        "Back in FORMA: Run → Import from Garmin, and pick the downloaded file.",
    ]

    static func mondayString() -> String {
        let cal = Calendar.current
        let d = Date()
        let weekday = cal.component(.weekday, from: d) // 1 = Sunday
        let back = (weekday + 5) % 7
        return DateOnly.string(cal.date(byAdding: .day, value: -back, to: d) ?? d)
    }
}

/// One run in a list: icon by type, distance, date · type, time and pace.
struct RunListRow: View {
    let run: RunActivity

    var body: some View {
        let color = RunColors.type(run.type)
        HStack(spacing: 12) {
            Image(systemName: run.hasTrack == true ? "map" : "figure.run").foregroundStyle(color)
                .frame(width: 40, height: 40).background(color.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(RunFmt.dist(run.distanceKm)).font(.headline.monospacedDigit())
                    Text(RunFmt.distUnit).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    if let s = run.source, ["Strava", "Garmin", "Provider"].contains(s) { StatusPill(text: RunCopy.source(s)) }
                }
                Text("\(run.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(RunCopy.typeName(run.type))")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Durations.clock(run.durationSeconds)).font(.subheadline.weight(.semibold).monospacedDigit())
                Text("\(RunFmt.pace(run.secondsPerKm)) \(RunFmt.paceUnit)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// Mon–Sun strip of the current plan week with session dots, plus distance done vs planned.
struct RunWeekStrip: View {
    let plan: RunPlan

    var body: some View {
        let index = RunPlanMath.currentWeekIndex(plan.weeks)
        if index < plan.weeks.count {
            let week = plan.weeks[index]
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("This week").font(.headline)
                    Spacer()
                    Text("Week \(week.weekNumber) of \(plan.weeksTotal) · \(week.block)").font(.footnote).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(RunFmt.dist(week.completedKm, 1)).font(.title.weight(.bold).monospacedDigit())
                    Text("of \(RunFmt.dist(week.plannedKm, 1)) \(RunFmt.distUnit) planned").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                ProgressBar(value: min(week.completedKm, week.plannedKm), total: max(week.plannedKm, 0.001), tint: Theme.run).frame(height: 6)
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        let date = RunFmt.addDays(week.weekStart, i)
                        let session = week.sessions.first(where: { $0.date == date })
                        let isToday = date == DateOnly.today
                        VStack(spacing: 6) {
                            Text(RunFmt.day(date, .dateTime.weekday(.narrow))).font(.caption2.weight(.semibold))
                                .foregroundStyle(isToday ? Theme.run : .secondary)
                            dayDot(date: date, session: session, isToday: isToday)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    @ViewBuilder private func dayDot(date: String, session: RunSession?, isToday: Bool) -> some View {
        let label = Text(RunFmt.dayNumber(date)).font(.footnote.weight(.semibold).monospacedDigit())
        if let s = session {
            let c = RunColors.type(s.type)
            if s.status == "Completed" {
                label.foregroundStyle(.white).frame(width: 32, height: 32).background(c, in: .circle)
            } else {
                label.frame(width: 32, height: 32).overlay(Circle().stroke(c, lineWidth: 2)).opacity(s.status == "Skipped" ? 0.35 : 1)
            }
        } else {
            label.frame(width: 32, height: 32).background(isToday ? Color(.tertiarySystemFill) : .clear, in: .circle)
        }
    }
}
