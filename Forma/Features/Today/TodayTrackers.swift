import SwiftUI
import UIKit

// MARK: - Tiles: protein, steps, weekly check-in

/// Protein, steps and the weekly check-in at a glance. Each tile opens its screen; its + logs right here.
/// Missing data reads as "not entered", never as a zero.
struct TodayTrackers: View {
    let diary: TodayDiaryDay?
    let steps: BodyStepsResponse?
    let checkIns: [BodyMeasurement]

    private enum Sheet: String, Identifiable { case protein, steps, checkIn; var id: String { rawValue } }
    @State private var sheet: Sheet?

    private var today: String { DateOnly.today }
    private var stepsEntry: BodyStepsDay? { steps?.days.first { $0.date == today } }
    private var stepsGoal: Int { steps?.goal ?? 10_000 }
    private var latest: BodyCheckInDay? { BodyCheckIns.latest(checkIns) }
    private var doneThisWeek: Bool { (latest?.day ?? "") >= TodayDay.weekStart(today) && latest != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            tile(title: "Protein", tint: Theme.food, value: proteinValue, sub: proteinSub, addLabel: "Log protein", add: .protein) { FoodView() }
            tile(title: "Steps", tint: Theme.run, value: stepsValue, sub: stepsSub, addLabel: stepsEntry == nil ? "Enter steps" : "Update steps", add: .steps) { BodyStepsView() }
            tile(title: checkInTitle, tint: Theme.ride, value: checkInValue, sub: doneThisWeek ? String(localized: "Done this week") : String(localized: "Due this week"),
                 addLabel: "Check in", add: .checkIn) { BodyView() }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .protein: TodayProteinSheet(date: today)
            case .steps: BodyStepsSheet(date: today, entry: stepsEntry)
            case .checkIn: BodyCheckInSheet(initialDate: today, all: checkIns)
            }
        }
    }

    private var proteinValue: String { diary?.proteinG.map { "\(Int($0.rounded())) g" } ?? "—" }
    private var proteinSub: String {
        guard let t = diary?.targets?.proteinG else { return "" }
        return String(localized: "of \(Int(t.rounded())) g")
    }
    private var stepsValue: String { stepsEntry.map { $0.steps.formatted() } ?? "—" }
    private var stepsSub: String {
        let goal = String(localized: "Goal \(stepsGoal.formatted())")
        return stepsEntry == nil ? String(localized: "Not entered") + " · " + goal : goal
    }
    private var checkInTitle: String {
        if latest?.values[.weight] != nil || latest?.values[.waist] == nil { return String(localized: "Weight") }
        return String(localized: "Waist")
    }
    private var checkInValue: String {
        if let w = latest?.values[.weight] { return "\(BodyMeasureType.weight.display(w.value)) \(BodyMeasureType.weight.unit)" }
        if let w = latest?.values[.waist] { return "\(BodyMeasureType.waist.display(w.value)) \(BodyMeasureType.waist.unit)" }
        return "—"
    }

    private func tile<D: View>(title: String, tint: Color, value: String, sub: String, addLabel: String, add: Sheet,
                               @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(tint).lineLimit(1).padding(.trailing, 34).frame(height: 32, alignment: .leading)
                Text(value).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(value == "—" ? Color.secondary : Color.primary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button { sheet = add } label: {
                Image(systemName: "plus").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(tint, in: .circle)
            }
            .buttonStyle(.plain)
            .padding(6)
            .accessibilityLabel(Text(addLabel))
        }
    }
}

// MARK: - Protein

private struct TodayProteinEntry: Encodable {
    let id: String
    let date: String
    let meal: String
    let quantity: Double
    let manualProteinG: Double
    let manualName: String?
    let proteinOnly: Bool
}

private struct TodayPresetBody: Encodable {
    let name: String
    let proteinG: Double
}

/// Logs grams of protein as a "protein only" diary entry (no food, calories or other macros). Each save carries
/// its own id, so a retry or double tap can never log it twice.
struct TodayProteinSheet: View {
    var date: String = DateOnly.today
    @Environment(\.dismiss) private var dismiss
    @State private var presets = Resource<[TodayProteinPreset]>("/api/nutrition/protein-presets/")
    @State private var grams = ""
    @State private var name = ""
    @State private var keep = false
    @State private var busy = false
    @State private var entryId = clientId()

    private var value: Double? { TodayDay.parseNumber(grams) }
    private var valid: Bool { if let v = value { return v > 0 && v <= 500 } else { return false } }

    var body: some View {
        NavigationStack {
            Form {
                if let list = presets.value, !list.isEmpty {
                    Section {
                        ForEach(list.sorted { ($0.position ?? 0) < ($1.position ?? 0) }) { preset in
                            Button {
                                Task { await log(preset.proteinG, name: preset.name) }
                            } label: {
                                HStack {
                                    Image(systemName: "plus.circle.fill").foregroundStyle(Theme.food)
                                    Text(preset.name).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(Units.trim(preset.proteinG, 1)) g").monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            .disabled(busy)
                        }
                    } header: { Text("Presets") } footer: { Text("One tap logs the amount. No food, calories or meal needed.") }
                }
                Section {
                    HStack {
                        TextField("30", text: $grams).keyboardType(.decimalPad).font(.title2.weight(.semibold).monospacedDigit())
                        Text("g").foregroundStyle(.secondary)
                    }
                    TextField("Name (optional)", text: $name, prompt: Text("e.g. Greek yogurt"))
                    if !name.trimmed.isEmpty { Toggle("Also save as a preset", isOn: $keep) }
                } header: { Text("Grams of protein") }
                Section {
                    Button {
                        guard let v = value else { return }
                        Task { await addTyped(v) }
                    } label: {
                        Text("Add protein").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!valid || busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Log protein")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await presets.load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func addTyped(_ v: Double) async {
        let label = name.trimmed
        if keep && !label.isEmpty {
            try? await API.shared.put("/api/nutrition/protein-presets/\(clientId())", TodayPresetBody(name: label, proteinG: v))
        }
        await log(v, name: label, id: entryId)
    }

    private func log(_ g: Double, name: String?, id: String = clientId()) async {
        busy = true
        defer { busy = false }
        let meal = date == DateOnly.today ? Self.mealForNow() : "Snack"
        let label = name?.trimmed ?? ""
        do {
            try await API.shared.post("/api/nutrition/diary", TodayProteinEntry(id: id, date: date, meal: meal, quantity: 1, manualProteinG: g,
                                                                                manualName: label.isEmpty ? nil : label, proteinOnly: true))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "\(Units.trim(g, 1)) g protein added"))
            Refresh.shared.bump()
            dismiss()
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }

    static func mealForNow() -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        if h < 11 { return "Breakfast" }
        if h < 16 { return "Lunch" }
        if h < 21.5 { return "Dinner" }
        return "Snack"
    }
}

// MARK: - Steps

private struct BodyStepsBody: Encodable { let steps: Int }

/// Enter or correct one day's step count (the fallback when Apple Health isn't connected).
struct BodyStepsSheet: View {
    let date: String
    let entry: BodyStepsDay?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    private var steps: Int? {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty, let v = Int(digits), v >= 0, v <= 150_000 else { return nil }
        return v
    }

    private var title: String {
        date == DateOnly.today ? String(localized: "Steps today") : String(localized: "Steps on \(TodayDay.weekdayShort(date))")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("0", text: $text)
                        .keyboardType(.numberPad)
                        .font(.system(size: 44, weight: .bold).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .focused($focused)
                } footer: {
                    Text("Health already merges your iPhone and Watch. Enter one total, never add devices together.")
                }
                Section {
                    Button {
                        guard let s = steps else { return }
                        Task { await save(s) }
                    } label: {
                        Text(entry == nil ? "Enter steps" : "Update steps").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.run)
                    .disabled(steps == nil || busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if entry != nil {
                    Section {
                        Button("Clear this day", role: .destructive) { Task { await clear() } }.disabled(busy)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                if let entry { text = String(entry.steps) }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func save(_ s: Int) async {
        busy = true
        defer { busy = false }
        do {
            try await API.shared.put("/api/body/steps/\(date)", BodyStepsBody(steps: s))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "Steps saved"))
            Refresh.shared.bump()
            dismiss()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }

    private func clear() async {
        busy = true
        defer { busy = false }
        do {
            try await API.shared.delete("/api/body/steps/\(date)")
            Refresh.shared.bump()
            dismiss()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Weekly check-in

/// Weight, waist and (optionally) chest for a date. Readings already saved for that date are edited in place (same
/// id), so a check-in is corrected, never duplicated, and a retried save changes nothing.
struct BodyCheckInSheet: View {
    let initialDate: String
    let all: [BodyMeasurement]
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var fields: [BodyMeasureType: String] = [:]
    @State private var ids: [BodyMeasureType: String] = Dictionary(uniqueKeysWithValues: BodyMeasureType.checkIn.map { ($0, clientId()) })
    @State private var error: String?
    @State private var busy = false
    @State private var started = false

    private var day: String { DateOnly.string(date) }
    private var existing: [BodyMeasureType: BodyMeasurement] { BodyCheckIns.on(all, day: day) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: { Text("Weight and waist once a week. Every field is optional.") }
                Section {
                    ForEach(BodyMeasureType.checkIn) { type in
                        HStack {
                            Text(type == .chest ? "\(type.label) (optional)" : type.label)
                            Spacer()
                            TextField("—", text: binding(type))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.title3.weight(.semibold).monospacedDigit())
                                .frame(maxWidth: 120)
                            Text(type.unit).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                        }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.urgent) } }
                Section {
                    Button { Task { await save() } } label: {
                        Text("Save").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Weekly check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard !started else { return }
                started = true
                date = min(TodayDay.date(initialDate), Date())
                fill()
            }
            .onChange(of: day) { fill() }
        }
        .presentationDetents([.medium, .large])
    }

    private func binding(_ type: BodyMeasureType) -> Binding<String> {
        Binding(get: { fields[type] ?? "" }, set: { fields[type] = $0 })
    }

    /// Untouched fields show what's saved for the chosen date.
    private func fill() {
        var f: [BodyMeasureType: String] = [:]
        for type in BodyMeasureType.checkIn {
            if let m = existing[type] { f[type] = type.display(m.value) }
        }
        fields = f
    }

    private func save() async {
        error = nil
        var changes: [(BodyMeasureType, Double)] = []
        for type in BodyMeasureType.checkIn {
            if let v = TodayDay.parseNumber(fields[type] ?? ""), v > 0 { changes.append((type, v)) }
        }
        if changes.isEmpty { error = String(localized: "Enter at least one measurement."); return }
        busy = true
        defer { busy = false }
        do {
            let current = existing
            for (type, shown) in changes {
                let stored = (type.toStored(shown) * 100).rounded() / 100
                let old = current[type]
                if let old, abs(old.value - stored) < 0.005 { continue }
                let id = old?.id ?? ids[type] ?? clientId()
                try await API.shared.put("/api/body/measurements/\(id)", BodySaveMeasurement(measuredOn: day, type: type.rawValue, value: stored, notes: old?.notes))
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "Check-in saved"))
            Refresh.shared.bump()
            dismiss()
        } catch let e as APIError {
            error = e.fields.values.first?.first ?? e.message
        } catch {
            self.error = error.localizedDescription
        }
    }
}
