import SwiftUI
import Charts

/// Shot chart & stats (web: /hoops/stats): range and filters, overall accuracy by distance, the shot map, weekly
/// accuracy per shot type, by type, fresh vs tired, left vs right, weekly volume, and the breakdowns.
/// GET /api/hoops/shooting/stats?from&to&drill&category&zone&assessments&context
struct HoopsStatsView: View {
    @State private var range = 90
    @State private var category = ""
    @State private var drill = ""
    @State private var context = ""
    @State private var assessments = true
    @State private var zone: String?
    @State private var trendCategory: String?
    @State private var stats = Resource<HoopsShootingStats>("")
    @State private var library = HoopsLibrary.shared

    private var filterKey: String { "\(range)|\(category)|\(drill)|\(context)|\(assessments)" }
    private var activeFilters: Int { [category, drill, context].filter { !$0.isEmpty }.count + (assessments ? 0 : 1) }

    var body: some View {
        List {
            Section {
                Picker("Range", selection: $range) {
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .pickerStyle(.segmented)
                DisclosureGroup {
                    Picker("Shot type", selection: $category) {
                        Text("All shot types").tag("")
                        ForEach(HoopsConst.categories, id: \.self) { Text(HoopsText.category($0)).tag($0) }
                    }
                    Picker("Drill", selection: $drill) {
                        Text("All drills").tag("")
                        ForEach((library.drills ?? []).filter { $0.measure == "Shots" }) { Text($0.name).tag($0.id) }
                    }
                    Picker("Compare", selection: $context) {
                        Text("All sessions").tag("")
                        ForEach(HoopsConst.contextGroups, id: \.self) { Text(HoopsText.contextGroup($0)).tag($0) }
                    }
                    Toggle("Include assessments", isOn: $assessments)
                } label: {
                    HStack {
                        Text("Filters")
                        Spacer()
                        Text(activeFilters > 0 ? HoopsText.fmt(String(localized: "{n} on"), ["n": "\(activeFilters)"]) : String(localized: "All shot types"))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let e = stats.error { Section { ErrorBanner(text: e) } }

            if let data = stats.value {
                if data.attempts == 0 {
                    Section {
                        ContentUnavailableView {
                            Label("No shots in this range yet.", systemImage: "chart.bar")
                        } description: {
                            Text("Log a shooting session and your shot chart fills in here.")
                        } actions: {
                            NavigationLink("Log a session") { HoopsLogView() }.buttonStyle(.glassProminent).tint(Theme.hoops)
                        }
                    }
                } else {
                    content(data)
                }
            } else if stats.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
            }
        }
        .navigationTitle("Shot chart & stats")
        .live(every: 120) { await load() }
        .onChange(of: filterKey) { Task { await load() } }
    }

    private func load() async {
        let today = DateOnly.today
        var q = "from=\(HoopsDay.add(today, days: -(range - 1)))&to=\(today)"
        if !category.isEmpty { q += "&category=\(category)" }
        if !drill.isEmpty { q += "&drill=\(drill)" }
        if !assessments { q += "&assessments=false" }
        if !context.isEmpty { q += "&context=\(context)" }
        stats.path = "/api/hoops/shooting/stats?\(q)"
        await stats.load()
        if library.drills == nil { await library.load() }
    }

    @ViewBuilder
    private func content(_ data: HoopsShootingStats) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(HoopsText.fmt(String(localized: "Accuracy · {range}"), ["range": range == 365 ? String(localized: "1 year") : "\(range) \(String(localized: "days"))"]))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HoopsPct(makes: data.makes, attempts: data.attempts, big: true)
            }
            HStack(alignment: .top) {
                ForEach(HoopsConst.distances, id: \.self) { key in
                    let b = data.byDistance.first { $0.key == key }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HoopsText.distance(key)).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                        HoopsPct(makes: b?.makes ?? 0, attempts: b?.attempts ?? 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text("Mixes very different shots; compare by type or spot below.").font(.footnote).foregroundStyle(.secondary)
        }

        Section {
            let map = Dictionary(data.byZone.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            HoopsCourtView(data: map, selected: zone) { z in zone = zone == z ? nil : z }
                .padding(.vertical, 4)
            if let zone {
                HStack {
                    Text(HoopsText.zone(zone)).font(.headline)
                    Spacer()
                    if let b = map[zone] { HoopsPct(makes: b.makes, attempts: b.attempts, alignment: .trailing) } else { Text("–").foregroundStyle(.secondary) }
                }
            } else {
                Text(HoopsText.fmt(String(localized: "Tap a zone for details. Grey zones have fewer than {n} shots, too few to read much into."), ["n": "\(HoopsConst.reliable)"]))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("Shot map") }

        let withData = HoopsConst.categories.filter { c in data.byCategory.contains { $0.key == c && $0.attempts > 0 } }
        let active = trendCategory.flatMap { withData.contains($0) ? $0 : nil } ?? withData.first
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(withData, id: \.self) { c in
                        HoopsChip(title: HoopsText.category(c), isOn: active == c) { trendCategory = c }
                    }
                }
            }
            let trend = data.weeklyByCategory.filter { $0.category == active && $0.attempts >= 10 }
            if trend.count >= 2 {
                Chart(trend, id: \.weekStart) { w in
                    LineMark(x: .value("Week", HoopsDay.date(w.weekStart) ?? Date()), y: .value("Accuracy", Double(w.makes) / Double(w.attempts) * 100))
                        .foregroundStyle(Theme.hoops)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Week", HoopsDay.date(w.weekStart) ?? Date()), y: .value("Accuracy", Double(w.makes) / Double(w.attempts) * 100))
                        .foregroundStyle(Theme.hoops)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0.0, 25.0, 50.0, 75.0, 100.0]) { v in
                        AxisGridLine()
                        AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0))%") }
                    }
                }
                .frame(height: 180)
            } else {
                Text("Not enough weekly data for this shot type yet.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
            Text("Only weeks with at least 10 shots of this type are shown.").font(.footnote).foregroundStyle(.secondary)
        } header: { Text("Weekly accuracy") }

        Section("By shot type") {
            ForEach(data.byCategory, id: \.key) { b in HoopsBarRow(label: HoopsText.category(b.key), makes: b.makes, attempts: b.attempts) }
        }

        if context.isEmpty, (data.byContext ?? []).contains(where: { $0.key != "unset" }) {
            Section("Fresh vs tired") {
                ForEach(["fresh", "tired", "recovery"], id: \.self) { g in
                    if let b = data.byContext?.first(where: { $0.key == g }) {
                        if b.attempts >= HoopsConst.reliable {
                            HoopsBarRow(label: HoopsText.contextGroup(g), makes: b.makes, attempts: b.attempts)
                        } else {
                            LabeledContent(HoopsText.contextGroup(g)) {
                                Text("\(HoopsText.fmt(String(localized: "Fewer than {n} shots — not enough to compare yet"), ["n": "\(HoopsConst.reliable)"])) · \(b.makes)/\(b.attempts)")
                                    .font(.footnote)
                            }
                        }
                    }
                }
            }
        }

        if let sides = data.bySide, !sides.isEmpty {
            Section("Left vs right") {
                ForEach(["Left", "Right"], id: \.self) { s in
                    let b = sides.first { $0.key == s }
                    HoopsBarRow(label: HoopsText.side(s), makes: b?.makes ?? 0, attempts: b?.attempts ?? 0)
                }
            }
        }

        Section("Weekly shots") {
            Chart(data.weekly, id: \.weekStart) { w in
                BarMark(x: .value("Week", HoopsDay.date(w.weekStart) ?? Date(), unit: .weekOfYear), y: .value("Shots", w.attempts))
                    .foregroundStyle(Theme.hoops.gradient)
            }
            .frame(height: 160)
        }

        let recent5 = Array(data.recentSessions.prefix(5))
        if !recent5.isEmpty {
            Section("Last 5 sessions") {
                ForEach(recent5, id: \.sessionId) { sessionRow($0) }
                let m = recent5.reduce(0) { $0 + $1.makes }
                let a = recent5.reduce(0) { $0 + $1.attempts }
                LabeledContent("Average") { HoopsPct(makes: m, attempts: a, alignment: .trailing) }
            }
            let best = data.recentSessions.filter { $0.attempts >= HoopsConst.reliable }
                .max { Double($0.makes) / Double($0.attempts) < Double($1.makes) / Double($1.attempts) }
            if let best {
                Section(HoopsText.fmt(String(localized: "Best session (≥{n} shots)"), ["n": "\(HoopsConst.reliable)"])) { sessionRow(best) }
            }
        }

        if !data.best.isEmpty {
            Section {
                ForEach(data.best, id: \.sessionId) { b in
                    NavigationLink { HoopsSessionView(id: b.sessionId) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(HoopsText.category(b.category)).font(.body.weight(.semibold))
                                Text(HoopsDay.full(b.date)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            HoopsPct(makes: b.makes, attempts: b.attempts, alignment: .trailing)
                        }
                    }
                }
            } header: { Text("Best sessions") } footer: { Text("Highest accuracy per shot type, sessions with 20+ shots of that type.") }
        }

        if !data.byDrill.isEmpty {
            Section("By drill") {
                ForEach(data.byDrill.prefix(12), id: \.key) { d in
                    let row = HStack {
                        VStack(alignment: .leading) {
                            Text(d.name).font(.body.weight(.semibold))
                            Text(HoopsText.fmt(String(localized: "{n} sessions"), ["n": "\(d.sessions)"])).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        HoopsPct(makes: d.makes, attempts: d.attempts, alignment: .trailing)
                    }
                    // Library and own drills open their history; free-typed names have none.
                    if UUID(uuidString: d.key) != nil {
                        NavigationLink { HoopsDrillHistoryView(drillId: d.key, name: d.name) } label: { row }
                    } else {
                        row
                    }
                }
            }
        }

        Section { Text("From your logged sets only. Every number shows how many shots it's based on.").font(.footnote).foregroundStyle(.secondary) }
    }

    private func sessionRow(_ s: HoopsSessionShots) -> some View {
        NavigationLink { HoopsSessionView(id: s.sessionId) } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(s.title).font(.body.weight(.semibold)).lineLimit(1)
                    Text([HoopsDay.dayMonth(s.date), s.context.map { HoopsText.context($0) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                HoopsPct(makes: s.makes, attempts: s.attempts, alignment: .trailing)
            }
        }
    }
}
