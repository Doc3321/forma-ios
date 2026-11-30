import SwiftUI

/// The training log on its own: every finished session of every sport (web: /train/history).
struct TrainHistoryView: View {
    var body: some View {
        List { TrainLogSections() }
            .listStyle(.insetGrouped)
            .navigationTitle("History")
    }
}

/// Every completed session (gym, runs, rides, basketball) newest first, grouped by month.
/// Meant to sit inside a List (web: components/train/training-log.tsx).
struct TrainLogSections: View {
    private enum Sport: String, CaseIterable { case all, gym, run, ride, hoops }

    private struct Row: Identifiable {
        let sport: Sport
        let id: String
        let day: String
        let at: Date
        let title: String
        let detail: String
        let stats: String
        var key: String { "\(sport.rawValue)-\(id)" }
    }

    @State private var sport: Sport = .all
    @State private var pages = 1
    @State private var gym = Resource<[TrainWorkoutSummary]>("/api/workouts/?page=1&pageSize=20")
    @State private var runs = Resource<[TrainLogRun]>("/api/runs/?page=1&pageSize=20")
    @State private var rides = Resource<[TrainLogRide]>("/api/rides/?page=1&pageSize=20")
    @State private var hoops = Resource<[TrainLogHoops]>("/api/hoops/sessions?limit=20")

    private var size: Int { min(20 * pages, 100) }

    var body: some View {
        let merged = merge()
        Group {
            Section {
                NavigationLink { TrainCalendarView() } label: {
                    HStack(spacing: 12) {
                        TrainIconChip(symbol: "calendar")
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Calendar").font(.headline)
                            Text("Planned and done, week by week").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Sport.allCases, id: \.self) { s in
                            TrainChip(text: label(s), selected: sport == s, tint: tint(s)) { sport = s }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .live(every: 120) { await reload() }
            }

            if let e = gym.error, gym.value == nil { Section { ErrorBanner(text: e) } }

            if loading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else if merged.rows.isEmpty {
                Section {
                    EmptyState(symbol: "clock.arrow.circlepath", title: String(localized: "Nothing logged yet"),
                               detail: sport == .all
                                   ? String(localized: "Finished workouts, runs, rides and basketball sessions show up here.")
                                   : String(localized: "Nothing logged here yet."))
                }
            } else {
                ForEach(months(merged.rows), id: \.key) { month in
                    Section(month.title) {
                        ForEach(month.rows) { row in rowView(row) }
                    }
                }
                if merged.hasMore && pages < 5 {
                    Section {
                        Button("Show older") {
                            pages += 1
                            Task { await reload() }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private var loading: Bool {
        (gym.value == nil && gym.error == nil) && (runs.value == nil && runs.error == nil)
    }

    private func reload() async {
        gym.path = "/api/workouts/?page=1&pageSize=\(size)"
        runs.path = "/api/runs/?page=1&pageSize=\(size)"
        rides.path = "/api/rides/?page=1&pageSize=\(size)"
        hoops.path = "/api/hoops/sessions?limit=\(size)"
        await gym.load()
        await runs.load()
        await rides.load()
        await hoops.load()
    }

    private func label(_ s: Sport) -> String {
        switch s {
        case .all: String(localized: "All")
        case .gym: String(localized: "Gym")
        case .run: String(localized: "Runs")
        case .ride: String(localized: "Rides")
        case .hoops: String(localized: "Basketball")
        }
    }

    private func tint(_ s: Sport) -> Color {
        switch s {
        case .all, .gym: Theme.strength
        case .run: Theme.run
        case .ride: Theme.ride
        case .hoops: Theme.hoops
        }
    }

    private func merge() -> (rows: [Row], hasMore: Bool) {
        var sources: [(rows: [Row], truncated: Bool)] = []
        if sport == .all || sport == .gym {
            let list = gym.value ?? []
            sources.append((list.map { w in
                let start = TrainDates.parse(w.startedAt) ?? Date()
                let duration = TrainDates.parse(w.completedAt).map { $0.timeIntervalSince(start) } ?? 0
                let stats = (duration > 0 ? "\(Durations.clock(duration)) · " : "")
                    + "\(TrainFormat.compactWeight(w.totalVolumeKg)) \(Units.weightUnit) · \(TrainText.setCount(w.completedSets))"
                return Row(sport: .gym, id: w.id, day: TrainDates.localDay(w.startedAt), at: start, title: w.name,
                           detail: w.exerciseNames.joined(separator: " · "), stats: stats)
            }, list.count >= size))
        }
        if sport == .all || sport == .run {
            let list = runs.value ?? []
            sources.append((list.map { r in
                Row(sport: .run, id: r.id, day: TrainDates.localDay(r.startedAt), at: TrainDates.parse(r.startedAt) ?? Date(),
                    title: r.type ?? String(localized: "Run"), detail: "",
                    stats: "\(Units.distance((r.distanceKm ?? 0) * 1000)) · \(Durations.clock(r.durationSeconds))"
                        + paceText(km: r.distanceKm, seconds: r.durationSeconds))
            }, list.count >= size))
        }
        if sport == .all || sport == .ride {
            let list = rides.value ?? []
            sources.append((list.map { r in
                Row(sport: .ride, id: r.id, day: TrainDates.localDay(r.startedAt), at: TrainDates.parse(r.startedAt) ?? Date(),
                    title: String(localized: "Ride"), detail: "",
                    stats: "\(Units.distance((r.distanceKm ?? 0) * 1000)) · \(Durations.clock(r.durationSeconds))")
            }, list.count >= size))
        }
        if sport == .all || sport == .hoops {
            let list = hoops.value ?? []
            // History is what was done: planned or skipped sessions belong to the calendar.
            let done = list.filter { $0.status == "Completed" || $0.status == "Partial" }
            sources.append((done.map { s in
                var stats: [String] = []
                if let m = s.actualMinutes { stats.append("\(m) min") }
                if let a = s.attempts, a > 0 { stats.append("\(s.makes ?? 0)/\(a)") }
                return Row(sport: .hoops, id: s.id, day: s.localDate, at: TrainDates.parse(s.completedAt) ?? DateOnly.parse(s.localDate) ?? Date(),
                           title: s.title, detail: s.kind ?? "", stats: stats.joined(separator: " · "))
            }, list.count >= size))
        }
        var rows = sources.flatMap { $0.rows }.sorted { $0.at > $1.at }
        // A truncated source might hide older sessions: cut there so the merged list has no gaps.
        let cutoffs = sources.filter { $0.truncated }.compactMap { source in source.rows.map { $0.at }.min() }
        if let cutoff = cutoffs.max() { rows = rows.filter { $0.at >= cutoff } }
        return (rows, !cutoffs.isEmpty)
    }

    private func paceText(km: Double?, seconds: Double?) -> String {
        guard let km, km > 0, let seconds, seconds > 0 else { return "" }
        return " · " + Units.pace(secondsPerKm: seconds / km)
    }

    private struct Month { let key: String; let title: String; let rows: [Row] }

    private func months(_ rows: [Row]) -> [Month] {
        var order: [String] = []
        var groups: [String: [Row]] = [:]
        for r in rows {
            let key = String(r.day.prefix(7))
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(r)
        }
        return order.map { key in
            let title = DateOnly.parse(key + "-01")?.formatted(.dateTime.month(.wide).year()) ?? key
            return Month(key: key, title: title, rows: groups[key] ?? [])
        }
    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {
        let content = HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(TrainDates.format(row.day, .dateTime.weekday(.abbreviated)))
                    .font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(tint(row.sport))
                Text(TrainDates.format(row.day, .dateTime.day())).font(.title3.weight(.bold).monospacedDigit())
            }
            .frame(width: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.headline).lineLimit(2)
                (Text(label(row.sport)).foregroundColor(tint(row.sport)).bold()
                 + Text(verbatim: row.detail.isEmpty ? "" : " · " + row.detail).foregroundColor(.secondary))
                    .font(.caption)
                    .lineLimit(1)
                if !row.stats.isEmpty {
                    Text(row.stats).font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        switch row.sport {
        case .gym: NavigationLink { TrainWorkoutDetailView(id: row.id) } label: { content }
        case .run: NavigationLink { RunHomeView() } label: { content }
        case .ride: NavigationLink { RideHomeView() } label: { content }
        case .hoops: NavigationLink { HoopsHomeView() } label: { content }
        case .all: content
        }
    }
}
