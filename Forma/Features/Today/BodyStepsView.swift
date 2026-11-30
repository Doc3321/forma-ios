import Charts
import SwiftUI

private struct BodyStepsGoalBody: Encodable { let goal: Int? }

/// Which day the steps sheet edits.
private struct BodyStepsTarget: Identifiable {
    let date: String
    var id: String { date }
}

/// Daily steps: today against the goal, the last two weeks, the goal, and where the number comes from. With Apple
/// Health connected the count syncs automatically; manual entry stays as the fallback.
struct BodyStepsView: View {
    @State private var steps = Resource<BodyStepsResponse>(BodyStepsView.path())
    @State private var health = HealthSync.shared
    @State private var editing: BodyStepsTarget?
    @State private var connecting = false
    @State private var syncing = false

    private static let goals = [6000, 7000, 8000, 9000, 10_000, 12_000, 15_000]

    static func path() -> String {
        let today = DateOnly.today
        return "/api/body/steps?from=\(TodayDay.add(today, -13))&to=\(today)"
    }

    private var today: String { DateOnly.today }
    private var goal: Int { steps.value?.goal ?? 10_000 }
    private var days: [BodyStepsDay] { steps.value?.days ?? [] }
    private func entry(_ date: String) -> BodyStepsDay? { days.first { $0.date == date } }

    /// Newest first, one row per day; a day without an entry is unknown, never zero.
    private var series: [String] { (0..<14).map { TodayDay.add(today, -$0) } }

    var body: some View {
        List {
            if let error = steps.error, steps.value == nil {
                Section { ErrorBanner(text: error) }
            }
            Section { todayCard }
            Section { healthCard } header: { Text("Apple Health") }
            if !days.isEmpty {
                Section { chart }
            }
            Section {
                ForEach(series, id: \.self) { date in row(date) }
            } header: {
                Text("Last 14 days")
            } footer: {
                Text("Unknown until it's entered or synced. FORMA never counts a missing day as zero.")
            }
            Section { goalPicker }
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Prefer iPhone over Garmin").font(.subheadline.weight(.semibold))
                        Text("In the Health app: Browse → Activity → Steps → Data Sources & Access → Edit, then drag iPhone above Garmin Connect. Health uses the top source when two overlap.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "iphone").foregroundStyle(Theme.run) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Steps")
        .sheet(item: $editing) { t in BodyStepsSheet(date: t.date, entry: entry(t.date)) }
        .live(every: 60) {
            steps.path = BodyStepsView.path()
            await steps.load()
        }
    }

    // MARK: today

    private var todayCard: some View {
        let e = entry(today)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Steps today").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            if let e {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(e.steps.formatted()).font(.system(size: 34, weight: .bold).monospacedDigit())
                    Text("/ \(goal.formatted())").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                ProgressBar(value: Double(min(e.steps, goal)), total: Double(goal), tint: Theme.run)
            } else {
                Text("Not entered").font(.title.weight(.bold)).foregroundStyle(.secondary)
            }
            Text(freshness(e)).font(.footnote).foregroundStyle(.secondary)
            Button { editing = BodyStepsTarget(date: today) } label: {
                Label(e == nil ? "Enter steps" : "Update steps", systemImage: "figure.walk").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.run)
            .controlSize(.large)
        }
        .padding(.vertical, 4)
    }

    private func freshness(_ e: BodyStepsDay?) -> String {
        guard let e else { return String(localized: "Unknown until it's entered or synced. FORMA never counts a missing day as zero.") }
        guard let at = e.updatedAt else { return "" }
        if health.enabled { return String(localized: "Updated \(at.ago)") }
        if Date().timeIntervalSince(at) > 3 * 3600 {
            return String(localized: "Entered \(at.clock). Update it for the latest count.")
        }
        return String(localized: "Entered \(at.clock)")
    }

    // MARK: Apple Health

    @ViewBuilder private var healthCard: some View {
        if !health.available {
            Label("Apple Health isn't available on this device. Enter your steps by hand.", systemImage: "heart.slash")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if health.enabled {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").foregroundStyle(.white).frame(width: 36, height: 36).background(.pink, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Syncing from Apple Health").font(.subheadline.weight(.semibold))
                    Text(health.lastSync.map { String(localized: "Last sync \($0.ago)") } ?? String(localized: "Steps sync automatically when you open FORMA."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(text: String(localized: "On"), color: Theme.ok)
            }
            Button {
                syncing = true
                Task {
                    await health.syncIfAllowed(force: true)
                    syncing = false
                    Refresh.shared.bump()
                }
            } label: {
                if syncing { ProgressView() } else { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }
            }
            .disabled(syncing)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Connect Apple Health").font(.subheadline.weight(.semibold))
                        Text("FORMA reads your daily steps from Health, which already merges iPhone and Apple Watch, so nothing counts twice.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                Button {
                    connecting = true
                    Task {
                        let on = await health.enable()
                        connecting = false
                        if on {
                            Toaster.shared.show(String(localized: "Apple Health connected"))
                            Refresh.shared.bump()
                        } else {
                            Toaster.shared.show(String(localized: "Couldn't connect Apple Health."), error: true)
                        }
                    }
                } label: {
                    Group { if connecting { ProgressView() } else { Text("Connect Apple Health").font(.headline) } }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.pink)
                .disabled(connecting)
                .accessibilityIdentifier("steps.connectHealth")
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: chart + rows

    private var chart: some View {
        Chart {
            ForEach(days) { d in
                BarMark(x: .value("Day", TodayDay.date(d.date), unit: .day), y: .value("Steps", d.steps))
                    .foregroundStyle(d.steps >= goal ? Theme.run : Theme.run.opacity(0.45))
                    .cornerRadius(4)
            }
            RuleMark(y: .value("Goal", goal))
                .foregroundStyle(Theme.ok)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Goal \(goal.formatted())").font(.caption2.weight(.semibold)).foregroundStyle(Theme.ok)
                }
        }
        .chartXScale(domain: TodayDay.date(TodayDay.add(today, -13)).addingTimeInterval(-43_200)...TodayDay.date(today).addingTimeInterval(43_200))
        .frame(height: 170)
        .padding(.vertical, 6)
    }

    private func row(_ date: String) -> some View {
        let e = entry(date)
        let maxSteps = max(goal, days.map(\.steps).max() ?? 0)
        return Button { editing = BodyStepsTarget(date: date) } label: {
            HStack(spacing: 12) {
                Text(date == today ? String(localized: "Today") : TodayDay.weekdayShort(date))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    .frame(width: 100, alignment: .leading)
                if let e {
                    ProgressBar(value: Double(e.steps), total: Double(maxSteps), tint: e.steps >= goal ? Theme.run : Theme.run.opacity(0.5))
                } else {
                    Capsule().fill(Color(.tertiarySystemFill)).frame(height: 8)
                }
                Text(e.map { $0.steps.formatted() } ?? "—")
                    .font(.subheadline.weight(e == nil ? .regular : .semibold).monospacedDigit())
                    .foregroundStyle(e == nil ? Color.secondary : Color.primary)
                    .frame(width: 64, alignment: .trailing)
            }
        }
    }

    // MARK: goal

    private var goalPicker: some View {
        let isDefault = steps.value?.isDefaultGoal ?? true
        var options = Self.goals.filter { $0 != 10_000 || !isDefault }
        if !isDefault && !options.contains(goal) { options.append(goal) }
        let selection = Binding<Int?>(
            get: { isDefault ? nil : goal },
            set: { newValue in
                Task { await Toaster.shared.run(String(localized: "Goal saved")) { try await API.shared.put("/api/body/steps-goal", BodyStepsGoalBody(goal: newValue)) } }
            })
        return Picker("Daily step goal", selection: selection) {
            Text("Default (10,000)").tag(Int?.none)
            ForEach(options.sorted(), id: \.self) { g in Text(g.formatted()).tag(Int?.some(g)) }
        }
    }
}
