import SwiftUI

/// Planned workout (web: app/(app)/run/workout/[id]/page.tsx): targets, step profile, guided start, mark done by
/// linking a run, move, swap for an easy run, skip / restore, and treadmill speeds.
struct RunWorkoutView: View {
    let sessionId: String
    @State private var detail: Resource<RunSessionDetail>
    @State private var treadmill = false
    @State private var moving = false
    @State private var linking = false
    @State private var confirmEasier = false
    @State private var record: RunRecordTarget?

    private static let swappable = ["Tempo", "Threshold", "Interval", "Long"]

    init(sessionId: String) {
        self.sessionId = sessionId
        _detail = State(initialValue: Resource<RunSessionDetail>("/api/coach/sessions/\(sessionId)"))
    }

    var body: some View {
        ScrollView {
            if let d = detail.value {
                content(d)
            } else if let e = detail.error {
                ErrorBanner(text: e).padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let s = detail.value?.session {
                ToolbarItem(placement: .topBarTrailing) {
                    CoachAskButton(context: CoachChatContext(sessionId: s.id, label: "\(dayLabel(s.date)) · \(s.isRun ? RunCopy.sessionTitle(workout: s.workout, title: s.title) : s.title)"))
                }
            }
        }
        .live(detail, every: 60)
        .fullScreenCover(item: $record) { t in RunRecordView(sessionId: t.sessionId) }
        .sheet(isPresented: $moving) {
            if let s = detail.value?.session { RunMoveSheet(session: s) }
        }
        .sheet(isPresented: $linking) {
            if let s = detail.value?.session { RunLinkRunSheet(session: s) }
        }
        .confirmationDialog("Replace this workout with an easy run of similar distance?", isPresented: $confirmEasier, titleVisibility: .visible) {
            Button("Swap for easy run") {
                Task { await Toaster.shared.run("Swapped for an easy run.") { try await API.shared.post("/api/coach/sessions/\(sessionId)/easier") } }
            }
        }
    }

    @ViewBuilder private func content(_ d: RunSessionDetail) -> some View {
        let s = d.session
        let color = RunColors.type(s.type)
        let flat = RunWorkout.flatten(s.stepList)
        let main = RunWorkout.main(flat)
        let zonesUsed = flat.map { RunWorkout.zone($0.step) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Week \(s.weekNumber) · \(s.block) · \(dayLabel(s.date))").font(.subheadline.weight(.semibold)).foregroundStyle(color)
                Text(s.isRun ? RunCopy.sessionTitle(workout: s.workout, title: s.title) : s.title).font(.largeTitle.weight(.bold))
                if let a = s.adjustment { StatusPill(text: RunCopy2.adjustment(a), color: RunColors.purple) }
                Text(s.workout.flatMap { RunCopy.workoutDescs[$0] } ?? s.description ?? "").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 8)

            Card {
                HStack(alignment: .top) {
                    RunMetric(label: "Distance", value: RunFmt.dist(s.targetDistanceKm, 1), unit: RunFmt.distUnit)
                    RunMetric(label: "Time", value: RunFmt.shortDuration(s.estimatedSeconds))
                    if let m = main {
                        RunMetric(label: "Target",
                                  value: treadmill ? (m.paceSlow.map { RunFmt.speed(secondsPerKm: $0) } ?? "–") : (m.paceFast.map { RunFmt.pace($0) } ?? "–"),
                                  unit: treadmill ? RunFmt.speedUnit : RunFmt.paceUnit,
                                  color: RunColors.zone(RunWorkout.zone(m)))
                    }
                }
                if !s.stepList.isEmpty { RunStepBar(steps: s.stepList, height: 60) }
                HStack(spacing: 12) {
                    ForEach(zonesUsed, id: \.self) { z in
                        HStack(spacing: 5) {
                            Circle().fill(RunColors.zone(z)).frame(width: 8, height: 8)
                            Text(RunCopy.zoneName(z))
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }

            if s.status == "Completed", let run = d.completedRun {
                NavigationLink { RunDetailView(runId: run.id) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(RunColors.green)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Completed · \(RunFmt.dist(run.distanceKm)) \(RunFmt.distUnit) · \(Durations.clock(run.durationSeconds))")
                                .font(.subheadline.weight(.semibold))
                            if let f = run.feedback { RunFeedbackBadge(feedback: f) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let a = d.analysis { RunAnalysisCard(analysis: a, treadmill: treadmill) }

            if s.status == "Skipped" {
                Card {
                    HStack {
                        Text("You skipped this workout.").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            Task { await Toaster.shared.run("Restored") { try await API.shared.post("/api/coach/sessions/\(s.id)/restore") } }
                        } label: { Label("Restore", systemImage: "arrow.counterclockwise") }
                            .buttonStyle(.glass)
                    }
                }
            }

            if s.status == "Planned" && s.isRun {
                Button { record = RunRecordTarget(sessionId: s.id) } label: {
                    Label("Start guided run", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent).tint(Theme.run)
                RunSendToWatch(session: s)

                VStack(spacing: 0) {
                    actionRow("checkmark.circle.fill", RunColors.green, "Mark as done") { linking = true }
                    Divider().padding(.leading, 58)
                    actionRow("calendar.badge.clock", Theme.run, "Move") { moving = true }
                    if Self.swappable.contains(s.type) {
                        Divider().padding(.leading, 58)
                        actionRow("leaf.fill", Color(light: 0x30b0c7, dark: 0x40c8e0), "Swap for easy run") { confirmEasier = true }
                    }
                    Divider().padding(.leading, 58)
                    actionRow("forward.end.fill", .secondary, "Skip") {
                        Task { await Toaster.shared.run("Skipped") { try await API.shared.post("/api/coach/sessions/\(s.id)/skip") } }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            }
            if s.status == "Planned" && !s.isRun {
                VStack(spacing: 0) {
                    actionRow("calendar.badge.clock", Theme.run, "Move") { moving = true }
                    Divider().padding(.leading, 58)
                    actionRow("forward.end.fill", .secondary, "Skip") {
                        Task { await Toaster.shared.run("Skipped") { try await API.shared.post("/api/coach/sessions/\(s.id)/skip") } }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Steps")
                Card { RunStepList(steps: s.stepList, treadmill: treadmill) }
                Card {
                    Toggle(isOn: $treadmill) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Treadmill mode")
                            Text("Shows speeds instead of paces. Set the incline to 1%.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.run)
                }
                if let m = main, !treadmill {
                    let z = RunWorkout.zone(m)
                    Text("\(RunCopy.zoneName(z)): \(RunWorkout.target(m)) · \(RunCopy.zoneHint(z))").font(.footnote).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
    }

    private func dayLabel(_ date: String) -> String {
        if date == DateOnly.today { return "Today" }
        if date == RunFmt.addDays(DateOnly.today, 1) { return "Tomorrow" }
        return RunFmt.day(date, .dateTime.weekday(.wide).day().month(.wide))
    }

    private func actionRow(_ symbol: String, _ color: Color, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                    .frame(width: 32, height: 32).background(color.opacity(0.15), in: .circle)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Move a session: nearby days or any date; a workout already on that day swaps.
private struct RunMoveSheet: View {
    let session: RunSession
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(options, id: \.self) { d in
                            Button { Task { await save(d) } } label: {
                                VStack(spacing: 2) {
                                    Text(RunFmt.day(d, .dateTime.weekday(.abbreviated))).font(.subheadline.weight(.semibold))
                                    Text(RunFmt.day(d, .dateTime.day().month(.abbreviated))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                Section {
                    DatePicker("New date", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                } footer: {
                    Text("If another workout is on that day, the two swap. Keep a rest or easy day between hard sessions.")
                }
                if let error { Section { ErrorBanner(text: error) } }
            }
            .navigationTitle("Move workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save(DateOnly.string(date)) } }
                        .disabled(busy || DateOnly.string(date) == session.date)
                }
            }
            .onAppear { date = DateOnly.parse(session.date) ?? Date() }
        }
        .presentationDetents([.medium, .large])
    }

    private var options: [String] {
        [-3, -2, -1, 1, 2, 3].map { RunFmt.addDays(session.date, $0) }.filter { $0 >= DateOnly.today }
    }

    private func save(_ target: String) async {
        busy = true
        defer { busy = false }
        struct ReqBody: Encodable { let date: String }
        do {
            let r = try await API.shared.post("/api/coach/sessions/\(session.id)/reschedule", ReqBody(date: target), as: RunRescheduleResult.self)
            Toaster.shared.show(r.swapped == true ? "Swapped with the workout on that day." : "Workout moved.")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// "Which run was it?": links a recent unlinked run to the session and marks it done.
private struct RunLinkRunSheet: View {
    let session: RunSession
    @Environment(\.dismiss) private var dismiss
    @State private var runs = Resource<[RunActivity]>("/api/runs/?page=1&pageSize=20")
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Group {
                if let list = runs.value {
                    let candidates = Array(list.filter { $0.plannedSessionId == nil || $0.plannedSessionId == session.id }.prefix(10))
                    if candidates.isEmpty {
                        ContentUnavailableView("No runs to link", systemImage: "figure.run", description: Text("No recent runs to link. Record or log one first."))
                    } else {
                        List(candidates) { r in
                            Button { Task { await link(r) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(RunFmt.dist(r.distanceKm)) \(RunFmt.distUnit)").font(.headline.monospacedDigit())
                                        Text("\(r.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(Durations.clock(r.durationSeconds))")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(RunCopy.typeName(r.type)).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .disabled(busy)
                        }
                    }
                } else if let e = runs.error {
                    ErrorBanner(text: e).padding()
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Which run was it?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await runs.load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func link(_ r: RunActivity) async {
        busy = true
        defer { busy = false }
        struct ReqBody: Encodable { let runId: String }
        var ok = false
        await Toaster.shared.run("Marked as done.") {
            try await API.shared.post("/api/coach/sessions/\(session.id)/complete", ReqBody(runId: r.id))
            ok = true
        }
        if ok { dismiss() }
    }
}
