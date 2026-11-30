import Charts
import SwiftUI
import UIKit

private struct BodyChartPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
    let average: Double
}

/// Body: the weekly check-in, steps, measurements with their trend (Apple Health style), and every entry.
struct BodyView: View {
    @State private var type: BodyMeasureType = .weight
    @State private var days = 90
    @State private var trend = Resource<[BodyTrendPoint]>("/api/body/trends?type=Weight&days=90")
    @State private var measurements = Resource<[BodyMeasurement]>("/api/body/measurements?type=Weight")
    @State private var checkIns = BodyCheckInStore()
    @State private var adding = false
    @State private var checkInDate: BodyCheckInTarget?
    @State private var deleting: BodyMeasurement?

    private static let ranges = [30, 90, 180, 365]

    private var entries: [BodyMeasurement] { (measurements.value ?? []).filter { $0.type == type.rawValue } }

    private var points: [BodyChartPoint] {
        (trend.value ?? []).map {
            BodyChartPoint(id: $0.date, date: TodayDay.date($0.date), value: type.toDisplay($0.value), average: type.toDisplay($0.rollingAverage))
        }
    }

    var body: some View {
        List {
            Section {
                BodyCheckInCard(all: checkIns.all, loaded: checkIns.loaded) { day in checkInDate = BodyCheckInTarget(day: day) }
            }

            Section {
                NavigationLink { BodyStepsView() } label: {
                    Label { VStack(alignment: .leading) { Text("Steps"); Text("Last 14 days").font(.caption).foregroundStyle(.secondary) } }
                    icon: { Image(systemName: "figure.walk").foregroundStyle(Theme.run) }
                }
                NavigationLink { BodyPhotosView() } label: {
                    Label { VStack(alignment: .leading) { Text("Progress photos"); Text("Private. Only you can see them.").font(.caption).foregroundStyle(.secondary) } }
                    icon: { Image(systemName: "camera.fill").foregroundStyle(Theme.accent) }
                }
            }

            Section {
                typePicker
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                hero
            } header: { Text("Measurements") }

            Section {
                Button { adding = true } label: {
                    Label("Add measurement", systemImage: "plus").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("body.add")
            }

            Section {
                if measurements.value == nil && measurements.error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                } else if entries.isEmpty {
                    Text("Log a measurement to start tracking trends.").foregroundStyle(.secondary)
                } else {
                    ForEach(entries.prefix(30)) { m in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(TodayDay.weekdayShort(m.measuredOn)).foregroundStyle(.secondary)
                                if let notes = m.notes, !notes.isEmpty { Text(notes).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            Text("\(type.display(m.value)) \(type.unit)").font(.body.weight(.semibold).monospacedDigit())
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { deleting = m }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = m }
                        }
                    }
                }
            } header: {
                Text("All entries")
            } footer: {
                if !entries.isEmpty { Text("\(entries.count) · \(type.label)") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Body")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { BodyPhotosView() } label: { Image(systemName: "camera") }
                    .accessibilityLabel(Text("Progress photos"))
            }
        }
        .sheet(isPresented: $adding) { BodyAddMeasurementSheet(initialType: type) }
        .sheet(item: $checkInDate) { t in BodyCheckInSheet(initialDate: t.day, all: checkIns.all) }
        .confirmationDialog("Delete this measurement?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let m = deleting else { return }
                Task { await Toaster.shared.run(String(localized: "Deleted")) { try await API.shared.delete("/api/body/measurements/\(m.id)") } }
            }
        }
        .live(every: 60) {
            trend.path = "/api/body/trends?type=\(type.rawValue)&days=\(days)"
            measurements.path = "/api/body/measurements?type=\(type.rawValue)"
            await trend.load()
            await measurements.load()
            await checkIns.load()
        }
        .onChange(of: type) { reloadSeries() }
        .onChange(of: days) { reloadSeries() }
    }

    private func reloadSeries() {
        trend.path = "/api/body/trends?type=\(type.rawValue)&days=\(days)"
        measurements.path = "/api/body/measurements?type=\(type.rawValue)"
        Task {
            await trend.load()
            await measurements.load()
        }
    }

    private var typePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BodyMeasureType.allCases) { t in
                    Button { type = t } label: {
                        Text(t.label).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(type == t ? Color.white : Color.primary)
                            .background(type == t ? Theme.accent : Color(.tertiarySystemFill), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func rangeLabel(_ r: Int) -> String { r == 365 ? String(localized: "1y") : String(localized: "\(r)d") }

    @ViewBuilder private var hero: some View {
        let pts = points
        let latest = entries.first
        let change: Double? = pts.count > 1 ? ((pts[pts.count - 1].average - pts[0].average) * 10).rounded() / 10 : nil
        VStack(alignment: .leading, spacing: 10) {
            Text("Latest").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(latest.map { type.display($0.value) } ?? pts.last.map { Units.trim($0.value, 1) } ?? "–")
                    .font(.system(size: 40, weight: .bold).monospacedDigit())
                Text(type.unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let change {
                    let sign = change > 0 ? "+" : change < 0 ? "−" : ""
                    Text("\(sign)\(Units.trim(abs(change), 1)) \(type.unit) · \(rangeLabel(days))")
                        .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if let latest { Text(TodayDay.short(latest.measuredOn)).font(.caption).foregroundStyle(.secondary) }

            Picker("Range", selection: $days) {
                ForEach(Self.ranges, id: \.self) { r in Text(rangeLabel(r)).tag(r) }
            }
            .pickerStyle(.segmented)

            if pts.isEmpty {
                Text(trend.value == nil ? "" : "Log a measurement to start tracking trends.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                BodyTrendChart(points: pts, unit: type.unit)
                HStack(spacing: 16) {
                    Label { Text("Value") } icon: { Circle().fill(Theme.run).frame(width: 8, height: 8) }
                    Label { Text("7-day average") } icon: { Capsule().fill(Theme.accent).frame(width: 14, height: 3) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if type == .bodyFat {
                Text("Body-fat estimates from scales and calipers vary a lot. Watch the trend, not single readings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct BodyTrendChart: View {
    let points: [BodyChartPoint]
    let unit: String
    @State private var selected: Date?

    private var domain: ClosedRange<Double> {
        let all = points.flatMap { [$0.value, $0.average] }
        let lo = (all.min() ?? 0) - 1
        let hi = (all.max() ?? 1) + 1
        return lo...max(hi, lo + 1)
    }

    private var picked: BodyChartPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    var body: some View {
        Chart {
            ForEach(points) { p in
                PointMark(x: .value("Date", p.date, unit: .day), y: .value("Value", p.value))
                    .foregroundStyle(Theme.run.opacity(0.7))
                    .symbolSize(22)
            }
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date, unit: .day), y: .value("Average", p.average), series: .value("Series", "average"))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let p = picked {
                RuleMark(x: .value("Date", p.date, unit: .day))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(p.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
                            Text("\(Units.trim(p.value, 1)) \(unit)").font(.caption.weight(.bold).monospacedDigit())
                        }
                        .padding(6)
                        .background(.background.secondary, in: .rect(cornerRadius: 8))
                    }
            }
        }
        .chartYScale(domain: domain)
        .chartXSelection(value: $selected)
        .frame(height: 210)
    }
}

/// Which date a check-in sheet edits (`.sheet(item:)` needs Identifiable).
struct BodyCheckInTarget: Identifiable {
    let day: String
    var id: String { day }
}

// MARK: - Check-in card

/// The latest check-in, a one-tap check-in, and the last eight weeks (gaps stay gaps).
struct BodyCheckInCard: View {
    let all: [BodyMeasurement]
    let loaded: Bool
    let open: (String) -> Void

    var body: some View {
        let today = DateOnly.today
        let latest = BodyCheckIns.latest(all)
        let thisWeek = latest.map { $0.day >= TodayDay.weekStart(today) } ?? false
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Weekly check-in").font(.headline)
                    HStack(spacing: 4) {
                        Text(latest.map { String(localized: "Latest check-in · \(TodayDay.short($0.day))") } ?? String(localized: "No check-in yet."))
                        Text("·")
                        Text(thisWeek ? "Done this week" : "Due this week").foregroundStyle(thisWeek ? Theme.ok : .secondary)
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button { open(today) } label: { Label("Check in", systemImage: "checklist") }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }

            if let latest {
                HStack {
                    ForEach(BodyMeasureType.checkIn) { type in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(type.label).font(.caption).foregroundStyle(.secondary)
                            if let m = latest.values[type] {
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text(type.display(m.value)).font(.title3.weight(.bold).monospacedDigit())
                                    Text(type.unit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("—").font(.title3.weight(.bold)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            if loaded && !all.isEmpty {
                Divider()
                Text("Last 8 weeks").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        ForEach(BodyMeasureType.checkIn) { t in Text(t.label).font(.caption).foregroundStyle(.secondary) }
                        Text("")
                    }
                    ForEach(BodyCheckIns.weeks(all, today: today)) { w in
                        GridRow {
                            Text(TodayDay.short(w.weekStart)).foregroundStyle(.secondary).gridColumnAlignment(.leading)
                            ForEach(BodyMeasureType.checkIn) { t in
                                if let m = w.values[t] {
                                    Text(t.display(m.value)).fontWeight(.semibold)
                                } else {
                                    Text("—").foregroundStyle(.secondary)
                                }
                            }
                            Button {
                                let reading = BodyMeasureType.checkIn.compactMap { w.values[$0] }.first
                                open(reading?.measuredOn ?? w.weekStart)
                            } label: {
                                Image(systemName: "pencil").font(.footnote).foregroundStyle(.secondary).frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Edit check-in"))
                        }
                        .font(.subheadline.monospacedDigit())
                    }
                }
                Text("A dash means no reading that week. It isn't counted as zero.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Add measurement

struct BodyAddMeasurementSheet: View {
    let initialType: BodyMeasureType
    @Environment(\.dismiss) private var dismiss
    @State private var type: BodyMeasureType = .weight
    @State private var value = ""
    @State private var date = Date()
    @State private var error: String?
    @State private var busy = false
    @State private var id = clientId()      // one id per reading: a retried save upserts instead of duplicating
    @State private var started = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(BodyMeasureType.allCases) { t in Text(t.label).tag(t) }
                }
                HStack {
                    TextField("Value", text: $value).keyboardType(.decimalPad).font(.title3.weight(.semibold).monospacedDigit()).focused($focused)
                    Text(type.unit).foregroundStyle(.secondary)
                }
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                if type == .bodyFat {
                    Text("Body-fat estimates from scales and calipers vary a lot. Watch the trend, not single readings.").font(.footnote).foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(Theme.urgent) }
                Section {
                    Button { Task { await save() } } label: { Text("Save").font(.headline).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                        .disabled(busy || value.trimmed.isEmpty)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Add measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard !started else { return }
                started = true
                type = initialType
                focused = true
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard let parsed = TodayDay.parseNumber(value), parsed > 0 else { error = String(localized: "Enter a value greater than zero."); return }
        busy = true
        defer { busy = false }
        do {
            let stored = (type.toStored(parsed) * 100).rounded() / 100
            try await API.shared.put("/api/body/measurements/\(id)", BodySaveMeasurement(measuredOn: DateOnly.string(date), type: type.rawValue, value: stored, notes: nil))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "Measurement saved"))
            Refresh.shared.bump()
            dismiss()
        } catch let e as APIError {
            error = e.fields.values.first?.first ?? e.message
        } catch {
            self.error = error.localizedDescription
        }
    }
}
