import Charts
import MapKit
import SwiftUI

// MARK: - Route map (MapKit, pace-colored like Apple Fitness)

struct RunRouteMap: View {
    let points: [RunTrackPoint]
    var height: CGFloat = 220
    var tint: Color = Theme.run
    var paceColored = true

    private struct Segment: Identifiable {
        let id: Int
        let coords: [CLLocationCoordinate2D]
        let color: Color
    }

    var body: some View {
        let segs = segments()
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            ForEach(segs) { s in
                MapPolyline(coordinates: s.coords)
                    .stroke(s.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let f = points.first {
                Annotation("Start", coordinate: CLLocationCoordinate2D(latitude: f.lat, longitude: f.lon), anchor: .center) {
                    Circle().fill(RunColors.green).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 3))
                }
            }
            if points.count > 1, let l = points.last {
                Annotation("Finish", coordinate: CLLocationCoordinate2D(latitude: l.lat, longitude: l.lon), anchor: .center) {
                    Circle().fill(Theme.urgent).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 3))
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .accessibilityLabel("Route")
    }

    private func segments() -> [Segment] {
        guard points.count >= 2 else { return [] }
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        guard paceColored else { return [Segment(id: 0, coords: coords, color: tint)] }
        let n = points.count
        let chunk = max(1, n / 80)
        let pad = max(0, Int(ceil(Double(10 - chunk) / 2)))
        var paces: [Double] = []
        var i = 0
        while i < n - 1 {
            let a = max(0, i - pad)
            let j = min(i + chunk + pad, n - 1)
            let dt = points[j].t - points[a].t
            var dx = 0.0
            if j > a {
                for m in (a + 1)...j { dx += RunTrack.haversineM(points[m - 1].lat, points[m - 1].lon, points[m].lat, points[m].lon) }
            }
            paces.append(dx > 0 ? dt / (dx / 1000) : .infinity)
            i += chunk
        }
        let finite = paces.filter(\.isFinite).sorted()
        let fast = finite.isEmpty ? 0 : finite[min(finite.count - 1, Int(Double(finite.count) * 0.1))]
        let slow = finite.isEmpty ? 1 : finite[min(finite.count - 1, Int(Double(finite.count) * 0.9))]
        var out: [Segment] = []
        var k = 0
        i = 0
        while i < n - 1 {
            let j = min(i + chunk, n - 1)
            let pace = k < paces.count ? paces[k] : .infinity
            out.append(Segment(id: k, coords: Array(coords[i...j]), color: pace.isFinite ? RunTrack.paceColor(pace, fast: fast, slow: slow) : tint))
            i += chunk
            k += 1
        }
        return out
    }
}

// MARK: - Workout step profile

/// One block per step: width by duration, height by intensity, colored by pace zone.
struct RunStepBar: View {
    let steps: [RunStep]
    var activeIndex: Int? = nil
    var height: CGFloat = 44

    var body: some View {
        let flat = RunWorkout.flatten(steps).map(\.step)
        let total = max(flat.reduce(0) { $0 + RunWorkout.seconds($1) }, 1)
        GeometryReader { g in
            let gaps = CGFloat(max(flat.count - 1, 0)) * 2
            let usable = max(g.size.width - gaps, 0)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(flat.enumerated()), id: \.offset) { i, step in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(RunWorkout.color(step))
                        .frame(width: max(3, usable * CGFloat(RunWorkout.seconds(step) / total)),
                               height: g.size.height * CGFloat(RunWorkout.intensity(step)))
                        .opacity(activeIndex.map { i < $0 ? 0.35 : 1 } ?? 1)
                        .overlay {
                            if activeIndex == i {
                                RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color.primary.opacity(0.7), lineWidth: 2)
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct RunStepRow: View {
    let step: RunStep
    var treadmill = false

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(RunWorkout.color(step)).frame(width: 5, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(RunWorkout.title(step)).font(.subheadline.weight(.medium))
                Text(RunWorkout.target(step, treadmill: treadmill)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                if step.kind != "exercise", let n = step.notes, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(RunWorkout.amount(step)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(.vertical, 4)
    }
}

/// Step list with repeat groups shown as "4 ×" blocks.
struct RunStepList: View {
    let steps: [RunStep]
    var treadmill = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                if let children = step.steps, !children.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("\(step.repeats ?? 1) ×").font(.footnote.weight(.bold).monospacedDigit())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.quaternary, in: .rect(cornerRadius: 6))
                            Text("Repeat").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(children.enumerated()), id: \.offset) { _, c in RunStepRow(step: c, treadmill: treadmill) }
                        }
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
                    }
                } else {
                    RunStepRow(step: step, treadmill: treadmill)
                }
            }
        }
    }
}

// MARK: - Session card (plan calendar)

struct RunSessionCard: View {
    let session: RunSession

    var body: some View {
        let color = session.isRun ? RunColors.type(session.type) : Theme.strength
        let today = session.date == DateOnly.today
        let done = session.status == "Completed"
        let skipped = session.status == "Skipped"
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(RunFmt.day(session.date, .dateTime.weekday(.abbreviated))).font(.caption.weight(.semibold)).textCase(.uppercase)
                    .foregroundStyle(today ? Theme.run : .secondary)
                Text(RunFmt.dayNumber(session.date)).font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(skipped ? .secondary : .primary)
            }
            .frame(width: 44)
            Capsule().fill(color.opacity(skipped ? 0.35 : 1)).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if session.type == "Race" { Image(systemName: "flag.fill").foregroundStyle(color).font(.footnote) }
                    if !session.isRun { Image(systemName: session.category == "mobility" ? "figure.flexibility" : "dumbbell.fill").foregroundStyle(color).font(.footnote) }
                    Text(session.isRun ? RunCopy.sessionTitle(workout: session.workout, title: session.title) : session.title)
                        .font(.headline).lineLimit(1).strikethrough(skipped)
                    if let a = session.adjustment { StatusPill(text: RunCopy2.adjustment(a), color: RunColors.purple) }
                }
                Text(subtitle).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                if session.isRun && !session.stepList.isEmpty { RunStepBar(steps: session.stepList, height: 22) }
            }
            .opacity(skipped ? 0.55 : 1)
            Spacer(minLength: 0)
            if done {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(RunColors.green).accessibilityLabel("Done")
            } else if skipped {
                Image(systemName: "nosign").foregroundStyle(.secondary).accessibilityLabel("Skipped")
            }
        }
        .padding(.vertical, 4)
    }

    @MainActor private var subtitle: String {
        if !session.isRun {
            let n = session.stepList.count
            return "\(RunCopy2.strengthTitle(session.category ?? "strength")) · \(n) exercise\(n == 1 ? "" : "s")"
        }
        var s = "\(RunFmt.dist(session.targetDistanceKm, 1)) \(RunFmt.distUnit)"
        if session.estimatedSeconds > 0 { s += " · \(RunFmt.shortDuration(session.estimatedSeconds))" }
        return s + " · \(RunCopy.typeName(session.type))"
    }
}

// MARK: - Small pieces

struct RunFeedbackBadge: View {
    let feedback: String
    var body: some View {
        Label(RunCopy.feedback(feedback), systemImage: RunCopy.feedbackSymbol(feedback))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(RunCopy.feedbackColor(feedback))
            .background(RunCopy.feedbackColor(feedback).opacity(0.14), in: .capsule)
    }
}

/// Big number with a caption, like Apple Fitness summary tiles.
struct RunMetric: View {
    let label: String
    let value: String
    var unit: String? = nil
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
                if let unit, !unit.isEmpty { Text(unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 1–10 effort chips, green → red.
struct RunEffortPicker: View {
    @Binding var value: Int?
    var tint: Color? = nil

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(1...10, id: \.self) { v in
                let on = value == v
                Button {
                    value = on ? nil : v
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text("\(v)").font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(on ? .white : .primary)
                        .background(on ? (tint ?? Self.color(v)) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    static func color(_ v: Int) -> Color { Color(hue: Double(140 - (v - 1) * 14) / 360, saturation: 0.7, brightness: 0.75) }
}

/// Pace zones as colored rows with ranges in the user's unit.
struct RunZonesList: View {
    let rows: [(key: String, fast: Double, slow: Double)]
    var showHints = false

    init(zones: RunPaceZones, showHints: Bool = false) {
        rows = ["recovery", "easy", "marathon", "threshold", "interval", "repetition"].compactMap { k in
            zones.range(k).map { (key: k, fast: $0.fast, slow: $0.slow) }
        }
        self.showHints = showHints
    }

    init(rows: [(key: String, fast: Double, slow: Double)], showHints: Bool = false) {
        self.rows = rows
        self.showHints = showHints
    }

    var body: some View {
        ForEach(rows, id: \.key) { r in
            HStack(spacing: 12) {
                Capsule().fill(RunColors.zone(r.key)).frame(width: 5, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(RunCopy.zoneName(r.key)).font(.subheadline.weight(.medium))
                    if showHints { Text(RunCopy.zoneHint(r.key)).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(RunFmt.range(fast: r.fast, slow: r.slow)).font(.subheadline.weight(.semibold).monospacedDigit())
                    Text(RunFmt.paceUnit).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Heart-rate zones

struct RunHrBreakdown: View {
    let seconds: [Double]
    let zones: [RunHrZone]
    let untracked: Double

    var body: some View {
        let total = seconds.reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(seconds.enumerated()), id: \.offset) { i, s in
                        if s > 0 {
                            Rectangle().fill(RunColors.hrZones[min(i, 4)])
                                .frame(width: max(2, (g.size.width - 8) * CGFloat(total > 0 ? s / total : 0)))
                        }
                    }
                }
            }
            .frame(height: 14)
            .clipShape(.capsule)
            .background(Color(.tertiarySystemFill), in: .capsule)
            ForEach(Array(zones.enumerated()), id: \.offset) { i, z in
                let s = i < seconds.count ? seconds[i] : 0
                HStack(spacing: 10) {
                    Text("Z\(z.zone)").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 32, height: 22).background(RunColors.hrZones[min(i, 4)], in: .rect(cornerRadius: 6))
                    Text(i < RunCopy.hrZoneNames.count ? RunCopy.hrZoneNames[i] : "Zone \(z.zone)").font(.subheadline.weight(.medium))
                    Text("\(z.minBpm)–\(z.maxBpm)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((s / 60).rounded())) min").font(.subheadline.weight(.semibold).monospacedDigit())
                    Text("\(total > 0 ? Int((s / total * 100).rounded()) : 0)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }
            if untracked > 0 {
                Text("No heart-rate data: \(Int((untracked / 60).rounded())) min").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

enum RunHrText {
    static func source(_ z: RunHrZones) -> String? {
        guard let max = z.maxHeartRate else { return nil }
        let line: String
        switch z.source {
        case "profile": line = "Max \(max) bpm · from your profile"
        case "age": line = "Max ~\(max) bpm · estimated from age"
        default: line = "Max \(max) bpm · from your hardest run"
        }
        return z.method == "reserve" ? "\(line) · Heart-rate reserve" : line
    }
}

/// Time in each zone for one run, with the HR curve for imported watch files. Hidden when the run has no HR.
struct RunZonesForRun: View {
    let runId: String
    let heartRate: [[Double]]?
    @State private var zones = Resource<RunHrZones>("/api/runs/hr-zones")
    @State private var run: Resource<RunZonesOfRun>

    init(runId: String, heartRate: [[Double]]?) {
        self.runId = runId
        self.heartRate = heartRate
        _run = State(initialValue: Resource<RunZonesOfRun>("/api/runs/\(runId)/zones"))
    }

    var body: some View {
        Group {
            if let z = zones.value, let r = run.value, r.seconds.contains(where: { $0 > 0 }) || z.zones.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Time in zones")
                    Card {
                        if z.zones.isEmpty {
                            Label("Add your birth date or max heart rate in More to see heart-rate zones.", systemImage: "heart.text.square")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            if let hr = heartRate, hr.count > 1 { RunHeartRateChart(samples: hr, zones: z.zones) }
                            RunHrBreakdown(seconds: r.seconds, zones: z.zones, untracked: r.untrackedSeconds)
                            if let s = RunHrText.source(z) {
                                Text((heartRate?.count ?? 0) > 1 ? "Every second counted from your watch file · \(s)" : s)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .task { await zones.load(); await run.load() }
    }
}

private struct RunHeartRateChart: View {
    let samples: [[Double]]
    let zones: [RunHrZone]

    private struct Pt: Identifiable { let id: Int; let min: Double; let bpm: Double }

    var body: some View {
        let pts = samples.enumerated().compactMap { i, s in s.count >= 2 ? Pt(id: i, min: s[0] / 60, bpm: s[1]) : nil }
        let lo = Double(min(zones.first?.minBpm ?? 100, Int(pts.map(\.bpm).min() ?? 100))) - 5
        let hi = Double(max(zones.last?.maxBpm ?? 190, Int(pts.map(\.bpm).max() ?? 190))) + 3
        let x0 = pts.first?.min ?? 0
        let x1 = max(pts.last?.min ?? 1, x0 + 1)
        Chart {
            ForEach(Array(zones.enumerated()), id: \.offset) { i, z in
                RectangleMark(xStart: .value("Start", x0), xEnd: .value("End", x1),
                              yStart: .value("From", i == 0 ? lo : Double(z.minBpm)),
                              yEnd: .value("To", i == zones.count - 1 ? hi : Double(z.maxBpm + 1)))
                    .foregroundStyle(RunColors.hrZones[min(i, 4)].opacity(0.12))
            }
            ForEach(pts) { p in
                LineMark(x: .value("Minute", p.min), y: .value("bpm", p.bpm))
                    .foregroundStyle(RunColors.pink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis { AxisMarks { v in AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))′") } } } }
        .frame(height: 140)
        .accessibilityLabel("Heart rate")
    }
}

// MARK: - Shoes & gear

struct RunGearSection: View {
    @State private var gear = Resource<[RunGear]>("/api/gear/")
    @State private var adding = false
    @State private var toDelete: RunGear?

    private let shoeLife = 800.0
    private let replaceAt = 650.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Shoes & gear")
                Button { adding = true } label: { Label("Add shoes", systemImage: "plus") }
                    .font(.subheadline.weight(.medium)).tint(Theme.run)
            }
            let list = (gear.value ?? []).sorted { !$0.isRetired && $1.isRetired }
            if list.isEmpty {
                Card {
                    Label("Most running shoes last 500–800 km", systemImage: "shoe.fill").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { g in
                        row(g)
                        if g.id != list.last?.id { Divider().padding(.leading, 64) }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            }
        }
        .live(gear, every: 120)
        .sheet(isPresented: $adding) { RunAddGearSheet() }
        .confirmationDialog("Delete \(toDelete?.name ?? "")?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let g = toDelete { Task { await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/gear/\(g.id)") } } }
            }
        }
    }

    private func row(_ g: RunGear) -> some View {
        let worn = g.totalKm >= replaceAt
        return HStack(spacing: 12) {
            Image(systemName: "shoe.fill").foregroundStyle(Theme.run)
                .frame(width: 40, height: 40).background(Theme.run.opacity(0.12), in: .circle)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(g.name).font(.headline).lineLimit(1)
                    if g.isRetired { StatusPill(text: "Retired") } else if worn { StatusPill(text: "Replace soon", color: Theme.waiting) }
                }
                ProgressBar(value: min(g.totalKm, shoeLife), total: shoeLife, tint: worn ? Theme.waiting : Theme.run).frame(height: 6)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(RunFmt.dist(g.totalKm, 0)) \(RunFmt.distUnit)").font(.subheadline.weight(.semibold).monospacedDigit())
                Text("\(g.runs) ×").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .opacity(g.isRetired ? 0.55 : 1)
        .contentShape(.rect)
        .contextMenu {
            Button {
                Task { await Toaster.shared.run(g.isRetired ? "Reactivated" : "Retired") { try await API.shared.post("/api/gear/\(g.id)/retire") } }
            } label: { Label(g.isRetired ? "Reactivate" : "Retire", systemImage: g.isRetired ? "arrow.uturn.backward" : "archivebox") }
            Button(role: .destructive) { toDelete = g } label: { Label("Delete", systemImage: "trash") }
        }
    }
}

private struct RunAddGearSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var initial = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name, prompt: Text("Pegasus 41"))
                TextField("Starting distance (\(RunFmt.distUnit))", text: $initial).keyboardType(.decimalPad)
                Section { } footer: { Text("Most running shoes last 500–800 km") }
            }
            .navigationTitle("Add shoes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(name.trimmed.isEmpty || busy)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        busy = true
        struct ReqBody: Encodable { let name: String; let initialKm: Double? }
        let km = RunFmt.number(initial).map { RunFmt.fromUnit($0) }
        let body = ReqBody(name: String(name.trimmed.prefix(80)), initialKm: (km ?? 0) > 0 ? km : nil)
        var ok = false
        await Toaster.shared.run("Shoes added") {
            let _: JSONValue = try await API.shared.post("/api/gear/", body, as: JSONValue.self)
            ok = true
        }
        busy = false
        if ok { dismiss() }
    }
}

/// Shoe picker for the run log; hidden until the user has added shoes.
struct RunGearPicker: View {
    @Binding var gearId: String?
    @State private var gear = Resource<[RunGear]>("/api/gear/")

    var body: some View {
        let options = (gear.value ?? []).filter { !$0.isRetired || $0.id == gearId }
        Group {
            if !options.isEmpty {
                Picker("Shoes", selection: $gearId) {
                    Text("No shoes").tag(String?.none)
                    ForEach(options) { g in Text(g.name).tag(Optional(g.id)) }
                }
            }
        }
        .task { await gear.load() }
    }
}
