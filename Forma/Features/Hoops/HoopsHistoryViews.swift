import SwiftUI

// History (web: /hoops/history), drill history (/hoops/drills/[id]) and baseline assessments (/hoops/assessments).

struct HoopsHistoryView: View {
    @State private var kind = "all"
    @State private var history = Resource<[HoopsSessionSummary]>("/api/hoops/sessions?limit=60")
    @State private var route: HoopsSessionRoute?
    @State private var store = HoopsSessionStore.shared

    private let filters = ["all", "Shooting", "Skills", "TeamPractice", "Game", "Athletic", "Assessment"]

    /// Sessions grouped by month, newest first (the list already arrives newest first).
    private struct Month: Identifiable {
        let key: String
        var items: [HoopsSessionSummary]
        var id: String { key }
    }

    private var months: [Month] {
        var out: [Month] = []
        for s in history.value ?? [] {
            let key = String(s.localDate.prefix(7))
            if out.last?.key == key { out[out.count - 1].items.append(s) } else { out.append(Month(key: key, items: [s])) }
        }
        return out
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(filters, id: \.self) { f in
                            HoopsChip(title: f == "all" ? String(localized: "All") : HoopsText.kind(f), isOn: kind == f) { kind = f }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            if let e = history.error { Section { ErrorBanner(text: e) } }
            if history.value == nil && history.error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else if months.isEmpty {
                ContentUnavailableView {
                    Label("No sessions yet.", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("Sessions you log or finish show up here.")
                } actions: {
                    NavigationLink("Log a session") { HoopsLogView() }.buttonStyle(.glassProminent).tint(Theme.hoops)
                }
            }
            ForEach(months) { m in
                Section(HoopsDay.monthYear("\(m.key)-15")) {
                    ForEach(m.items) { s in
                        Button { route = HoopsSessionRoute(id: s.id) } label: { HoopsSummaryRow(summary: s, showStatus: true) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { delete(s) } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                }
            }
        }
        .navigationTitle("History")
        .hoopsSessionDestination($route)
        .live(history, every: 60)
        .onChange(of: kind) {
            history.path = "/api/hoops/sessions?limit=60\(kind == "all" ? "" : "&kind=\(kind)")"
            Task { await history.load() }
        }
    }

    private func delete(_ s: HoopsSessionSummary) {
        Task {
            await Toaster.shared.run(String(localized: "Session deleted")) {
                try await API.shared.delete("/api/hoops/sessions/\(s.id)")
                store.remove(s.id)
            }
        }
    }
}

/// One drill over time: accuracy (or sessions for non-shooting drills), left against right, its best session with
/// a fair sample, and the latest sessions with how they started and the notes.
struct HoopsDrillHistoryView: View {
    let drillId: String
    var name: String = ""
    @State private var data: Resource<HoopsDrillHistory>

    init(drillId: String, name: String = "") {
        self.drillId = drillId
        self.name = name
        _data = State(initialValue: Resource<HoopsDrillHistory>("/api/hoops/drills/\(drillId)/history"))
    }

    var body: some View {
        List {
            if let e = data.error { Section { ErrorBanner(text: e) } }
            if let d = data.value {
                if d.sessions == 0 {
                    ContentUnavailableView("No sessions with this drill yet.", systemImage: "clock.arrow.circlepath")
                } else {
                    content(d)
                }
            } else if data.error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .navigationTitle(data.value?.name ?? name)
        .live(data, every: 120)
    }

    @ViewBuilder
    private func content(_ d: HoopsDrillHistory) -> some View {
        let shots = d.measure == "Shots"
        let summary = "\(HoopsText.fmt(String(localized: "{n} sessions"), ["n": "\(d.sessions)"])) · \(HoopsText.fmt(String(localized: "{n} sets"), ["n": "\(d.sets)"]))"
        Section {
            if shots {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Accuracy").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HoopsPct(makes: d.makes, attempts: d.attempts, big: true)
                    Text(summary).font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                StatTile(value: "\(d.sessions)", label: summary, tint: Theme.hoops)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        } header: { Text("Drill history") }

        if shots && (d.left != nil || d.right != nil) {
            Section("Left vs right") {
                HoopsBarRow(label: HoopsText.side("Left"), makes: d.left?.makes ?? 0, attempts: d.left?.attempts ?? 0)
                HoopsBarRow(label: HoopsText.side("Right"), makes: d.right?.makes ?? 0, attempts: d.right?.attempts ?? 0)
            }
        }

        if shots, let best = d.best {
            Section(HoopsText.fmt(String(localized: "Best session (≥{n} shots)"), ["n": "\(d.minAttempts)"])) {
                row(best, shots: true, icon: true)
            }
        }

        Section("Recent sessions") {
            ForEach(d.recent, id: \.sessionId) { r in row(r, shots: shots, icon: false) }
        }
    }

    private func row(_ r: HoopsDrillSessionRow, shots: Bool, icon: Bool) -> some View {
        NavigationLink { HoopsSessionView(id: r.sessionId) } label: {
            HStack(spacing: 12) {
                if icon { Image(systemName: "trophy.fill").foregroundStyle(.yellow) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).font(.body.weight(.semibold)).lineLimit(1)
                    Text(subtitle(r)).font(.footnote).foregroundStyle(.secondary)
                    if let n = r.notes, !n.isEmpty { Text(n).font(.footnote).italic().lineLimit(2) }
                }
                Spacer()
                if shots { HoopsPct(makes: r.makes, attempts: r.attempts, alignment: .trailing) }
            }
        }
    }

    private func subtitle(_ r: HoopsDrillSessionRow) -> String {
        let sets: String = r.skipped ? String(localized: "Skipped")
            : r.extraSets > 0 ? HoopsText.fmt(String(localized: "{planned} planned + {extra} extra"), ["planned": "\(r.sets)", "extra": "\(r.extraSets)"])
            : HoopsText.fmt(String(localized: "{n} sets"), ["n": "\(r.sets)"])
        let parts: [String?] = [HoopsDay.dayMonth(r.date), r.context.map { HoopsText.context($0) }, sets]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// The same 100 shots from the same spots every 2–4 weeks: when the next test is, the latest result by shot type
/// against the previous one, earlier results and your own tests.
struct HoopsAssessmentsView: View {
    @State private var data = Resource<[HoopsAssessment]>("/api/hoops/assessments")
    @State private var library = HoopsLibrary.shared
    @State private var route: HoopsSessionRoute?

    private static let order = ["FreeThrow", "Close", "MidRange", "ThreePoint"]

    private func categories(_ a: HoopsAssessment) -> [String] {
        Self.order.filter { c in a.byCategory.contains { $0.key == c } } + a.byCategory.map(\.key).filter { !Self.order.contains($0) }
    }

    var body: some View {
        let list = data.value ?? []
        let last = list.first
        let previous = list.count > 1 ? list[1] : nil
        let nextDate = last.map { HoopsDay.add($0.date, days: 21) }
        let due = nextDate.map { $0 <= DateOnly.today } ?? true
        let templates = library.templates ?? []
        let baseline = templates.first { $0.isAssessment && !$0.isCustom }
        let mine = templates.filter { $0.isAssessment && $0.isCustom }

        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(Theme.hoops)
                        .frame(width: 44, height: 44).background(Theme.hoops.opacity(0.14), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        if last != nil {
                            Text("Next re-test").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            Text(due ? String(localized: "Re-test due") : HoopsDay.long(nextDate ?? DateOnly.today))
                                .font(.title3.weight(.bold)).foregroundStyle(due ? Theme.hoops : Color.primary)
                        } else {
                            Text("Take your first baseline").font(.headline)
                            Text("No assessments yet. The first one is your starting point.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if let baseline {
                    Button { route = HoopsSessionRoute(id: HoopsStarter.start(baseline)) } label: {
                        Label("Start baseline", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent).tint(Theme.hoops)
                }
            } footer: { Text("The same 100 shots, from the same spots, every 2–4 weeks.") }

            if let e = data.error { Section { ErrorBanner(text: e) } }

            if let last {
                Section("Latest result") {
                    NavigationLink { HoopsSessionView(id: last.sessionId) } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(HoopsDay.full(last.date)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            HoopsPct(makes: last.makes, attempts: last.attempts, big: true)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                                ForEach(categories(last), id: \.self) { c in
                                    categoryCell(c, last, previous)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if list.count > 1 {
                Section("Earlier") {
                    ForEach(list.dropFirst()) { r in
                        NavigationLink { HoopsSessionView(id: r.sessionId) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(HoopsDay.full(r.date)).font(.body.weight(.semibold))
                                    Text(categories(r).prefix(4).compactMap { c in r.byCategory.first { $0.key == c }.map { "\(HoopsText.category(c)) \(HoopsText.pct($0.makes, $0.attempts))" } }.joined(separator: " · "))
                                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer()
                                HoopsPct(makes: r.makes, attempts: r.attempts, alignment: .trailing)
                            }
                        }
                    }
                }
            }

            if !mine.isEmpty {
                Section("Your tests") {
                    ForEach(mine) { t in
                        Button { route = HoopsSessionRoute(id: HoopsStarter.start(t)) } label: {
                            HStack { Text(t.name).foregroundStyle(.primary); Spacer(); Image(systemName: "play.fill").foregroundStyle(Theme.hoops) }
                        }
                    }
                }
            }

            Section {
                DisclosureGroup("What's in the test") {
                    Text("20 free throws · 20 close · 30 open mid-range · 30 open threes. Keep the spots the same so results compare.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Baseline assessments")
        .hoopsSessionDestination($route)
        .live(every: 120) {
            await data.load()
            if library.templates == nil { await library.load() }
        }
    }

    private func categoryCell(_ c: String, _ last: HoopsAssessment, _ previous: HoopsAssessment?) -> some View {
        let b = last.byCategory.first { $0.key == c }
        let p = previous?.byCategory.first { $0.key == c }
        var delta: Int?
        // A change is only shown when both tests had a real sample of this shot.
        if let b, let p, b.attempts >= 10, p.attempts >= 10 {
            delta = Int(((Double(b.makes) / Double(b.attempts) - Double(p.makes) / Double(p.attempts)) * 100).rounded())
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(HoopsText.category(c)).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(HoopsText.pct(b?.makes ?? 0, b?.attempts ?? 0)).font(.title3.weight(.bold).monospacedDigit())
                Text("\(b?.makes ?? 0)/\(b?.attempts ?? 0)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let delta {
                Text("\(delta > 0 ? "+\(delta)" : "\(delta)") \(String(localized: "vs previous"))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(delta > 0 ? Theme.ok : delta < 0 ? Theme.urgent : Color.secondary)
            }
        }
    }
}
