import SwiftUI
import UIKit

/// Logs grams of protein as an ordinary diary entry marked "protein only" (no food, calories or other
/// macros), so the day counts it exactly once. Each save carries its own id: a retry or double tap can
/// never log it twice.
enum FoodProteinLog {
    @MainActor
    static func log(date: String, grams: Double, name: String?) async -> Bool {
        let meal = date == DateOnly.today ? FoodMeal.forProtein() : .snack
        let label = name?.trimmed ?? ""
        let payload = FoodAddDiaryPayload(id: clientId(), date: date, meal: meal.rawValue, quantity: 1,
                                          manualName: label.isEmpty ? nil : label, manualProteinG: grams, proteinOnly: true)
        var ok = false
        await Toaster.shared.run("\(Units.trim(grams, 1)) g protein added") {
            try await API.shared.post("/api/nutrition/diary", payload)
            ok = true
        }
        return ok
    }
}

/// Presets as one-tap chips, then grams (+ optional name) for anything else.
struct FoodProteinQuickAdd: View {
    let date: String
    var onLogged: (() -> Void)? = nil
    @State private var presets = Resource<[FoodProteinPreset]>("/api/nutrition/protein-presets/")
    @State private var grams: Double?
    @State private var name = ""
    @State private var keep = false
    @State private var busy = false

    private var valid: Bool { (grams ?? 0) > 0 && (grams ?? 0) <= 500 }

    var body: some View {
        Group {
            if let list = presets.value, !list.isEmpty {
                Section("Presets") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(list) { p in
                                Button {
                                    busy = true
                                    Task {
                                        let ok = await FoodProteinLog.log(date: date, grams: p.proteinG, name: p.name)
                                        busy = false
                                        if ok { onLogged?() }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "plus").foregroundStyle(FoodColor.protein)
                                        Text(p.name).lineLimit(1)
                                        Text("\(Units.trim(p.proteinG, 1)) g").foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    .font(.subheadline.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .tint(FoodColor.protein)
                                .disabled(busy)
                            }
                        }
                    }
                }
            }
            Section {
                HStack {
                    Text("Grams")
                    Spacer()
                    FoodNumberField(title: "Grams", value: $grams, prompt: "30")
                        .multilineTextAlignment(.trailing)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: 110)
                    Text("g").foregroundStyle(.secondary)
                }
                TextField("Name (optional) — e.g. Greek yogurt", text: $name)
                if !name.trimmed.isEmpty { Toggle("Also save as a preset", isOn: $keep) }
                Button { submit() } label: {
                    Text("Add protein").font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glassProminent)
                .tint(FoodColor.protein)
                .disabled(!valid || busy)
                .accessibilityIdentifier("food-protein-submit")
            }
            .task(id: Refresh.shared.tick) { await presets.load() }
        }
    }

    private func submit() {
        guard let g = grams, valid else { return }
        let label = name.trimmed
        busy = true
        Task {
            if keep && !label.isEmpty {
                try? await API.shared.put("/api/nutrition/protein-presets/\(clientId())", FoodPresetPayload(name: label, proteinG: g))
            }
            let ok = await FoodProteinLog.log(date: date, grams: g, name: label)
            busy = false
            if ok {
                grams = nil
                name = ""
                keep = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                onLogged?()
            }
        }
    }
}

/// "+ Protein" from the diary.
struct FoodProteinSheet: View {
    let date: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                FoodProteinQuickAdd(date: date) { dismiss() }
            }
            .navigationTitle("Log protein")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Protein without logging meals: the day's grams against the target, quick add, presets, any day.
struct FoodProteinView: View {
    @State private var date: String

    init(date: String) { _date = State(initialValue: date) }

    var body: some View {
        FoodProteinDay(date: $date)
            .id(date)
            .navigationTitle("Protein")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { FoodTargetsView() } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Change target")
                }
            }
    }
}

private struct FoodProteinDay: View {
    @Binding var date: String
    @State private var diary: Resource<FoodDaySummary>
    @State private var presets = Resource<[FoodProteinPreset]>("/api/nutrition/protein-presets/")
    @State private var editing: FoodDiaryEntry?
    @State private var preset: FoodPresetEdit?

    init(date: Binding<String>) {
        _date = date
        _diary = State(initialValue: Resource("/api/nutrition/diary?date=\(date.wrappedValue)"))
    }

    var body: some View {
        List {
            Section { FoodDayNavigator(date: $date, allowFuture: false) }
            if let day = diary.value {
                let proteinOnly = day.entries.filter(\.isProteinOnly)
                let fromFood = day.entries.filter { !$0.isProteinOnly }.reduce(0) { $0 + $1.proteinG }
                Section {
                    FoodRangeBar(label: String(localized: "Protein"), value: day.proteinG, target: day.targets.proteinG, range: day.targets.proteinRange,
                                 unit: "g", color: FoodColor.protein, hint: FoodFmt.rangeHint(day.proteinG, day.targets.proteinRange, unit: "g", withGap: true), big: true)
                    if let r = day.targets.proteinRange {
                        Text("Target \(Int(day.targets.proteinG.rounded())) g · range \(Int(r.min.rounded()))–\(Int(r.max.rounded())) g")
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                FoodProteinQuickAdd(date: date)
                Section {
                    if proteinOnly.isEmpty && fromFood == 0 {
                        Text("No protein logged this day.").foregroundStyle(.secondary)
                    }
                    ForEach(proteinOnly) { entry in
                        Button { editing = entry } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.itemName).foregroundStyle(.primary)
                                    Text("Protein only · \(FoodMeal.title(entry.meal))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(Units.trim(entry.proteinG, 1)) g").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.primary)
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                let id = entry.id
                                Task { await Toaster.shared.run("Removed") { try await API.shared.delete("/api/nutrition/diary/\(id)") } }
                            } label: { Label("Remove entry", systemImage: "trash") }
                        }
                    }
                    if fromFood > 0 {
                        HStack {
                            Text("From meals and food").foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(fromFood.rounded())) g").font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                    }
                } header: {
                    Text("Logged this day")
                } footer: {
                    Text("Protein-only entries don't add calories, so the day's calories stay “logged so far”.")
                }
            } else if let e = diary.error {
                Section { ErrorBanner(text: e) }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }

            Section {
                if (presets.value ?? []).isEmpty {
                    Text("Save amounts you eat often, like “Greek yogurt · 20 g” or “Usual breakfast · 35 g”.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(presets.value ?? []) { p in
                    Button { preset = FoodPresetEdit(preset: p) } label: {
                        HStack {
                            Text(p.name).foregroundStyle(.primary)
                            Spacer()
                            Text("\(Units.trim(p.proteinG, 1)) g").foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Presets")
                    Spacer()
                    Button { preset = FoodPresetEdit(preset: nil) } label: { Label("New preset", systemImage: "plus") }
                        .font(.footnote)
                        .textCase(nil)
                }
            } footer: {
                Text("One tap logs the amount. No food, calories or meal needed.")
            }
        }
        .live(every: 30) {
            await diary.load()
            await presets.load()
        }
        .sheet(item: $editing) { entry in
            FoodEntryEditSheet(entry: entry, detailed: false).presentationDetents([.medium])
        }
        .sheet(item: $preset) { p in
            FoodPresetSheet(preset: p.preset).presentationDetents([.medium])
        }
    }
}

private struct FoodPresetEdit: Identifiable {
    let preset: FoodProteinPreset?
    let id = UUID()
}

private struct FoodPresetSheet: View {
    let preset: FoodProteinPreset?
    @Environment(\.dismiss) private var dismiss
    /// The client picks the id for new presets, so retries never duplicate.
    @State private var id: String
    @State private var name: String
    @State private var grams: Double?
    @State private var busy = false

    init(preset: FoodProteinPreset?) {
        self.preset = preset
        _id = State(initialValue: preset?.id ?? clientId())
        _name = State(initialValue: preset?.name ?? "")
        _grams = State(initialValue: preset?.proteinG)
    }

    private var valid: Bool { !name.trimmed.isEmpty && (grams ?? 0) > 0 && (grams ?? 0) <= 500 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name — e.g. Greek yogurt", text: $name)
                    FoodNumberRow(title: String(localized: "Grams of protein"), value: $grams, unit: "g", prompt: "20")
                }
                if let p = preset {
                    Section {
                        Button("Delete preset", role: .destructive) {
                            busy = true
                            Task {
                                await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/nutrition/protein-presets/\(p.id)") }
                                busy = false
                                dismiss()
                            }
                        }
                        .disabled(busy)
                    }
                }
            }
            .navigationTitle(preset == nil ? "New preset" : "Edit preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let g = grams else { return }
                        busy = true
                        let payload = FoodPresetPayload(name: name.trimmed, proteinG: g)
                        let pid = id
                        Task {
                            var ok = false
                            await Toaster.shared.run("Saved") {
                                try await API.shared.put("/api/nutrition/protein-presets/\(pid)", payload)
                                ok = true
                            }
                            busy = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(!valid || busy)
                }
            }
        }
    }
}
