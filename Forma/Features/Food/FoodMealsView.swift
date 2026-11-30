import SwiftUI
import UIKit

/// Saved and recent meals: log a meal you've had before in one tap, adjust portions for this time,
/// favourite, save a recent meal, delete.
struct FoodMealsView: View {
    let date: String
    var onDone: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    /// nil = each meal goes to its own slot.
    @State private var slot: FoodMeal?
    @State private var saved = Resource<[FoodSavedMeal]>("/api/nutrition/saved-meals/")
    @State private var recent = Resource<[FoodRecentMeal]>("/api/nutrition/meals/recent")
    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var adjusting: FoodSavedMeal?
    @State private var saving: FoodRecentMeal?
    @State private var busy = false

    init(date: String, meal: FoodMeal? = nil, onDone: (() -> Void)? = nil) {
        self.date = date
        self.onDone = onDone
        _slot = State(initialValue: meal)
    }

    private var view: FoodModeView { FoodModeView(targets.value) }

    var body: some View {
        List {
            Section("Add to") {
                Picker("Add to", selection: $slot) {
                    Text("Same meal").tag(FoodMeal?.none)
                    ForEach(FoodMeal.allCases) { m in Text(m.title).tag(FoodMeal?.some(m)) }
                }
                .pickerStyle(.menu)
            }

            Section("Saved meals") {
                if let list = saved.value {
                    if list.isEmpty {
                        Text("Save a meal you eat often to add it again with one tap.").foregroundStyle(.secondary)
                    }
                    ForEach(list) { meal in savedRow(meal) }
                } else if let e = saved.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }

            Section("Recent meals") {
                if let list = recent.value {
                    if list.isEmpty {
                        Text("Meals you log show up here to repeat.").foregroundStyle(.secondary)
                    }
                    ForEach(list) { meal in recentRow(meal) }
                } else if let e = recent.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Meals")
        .live(every: 60) {
            await saved.load()
            await recent.load()
            await targets.load()
        }
        .sheet(item: $adjusting) { meal in
            FoodAdjustMealSheet(meal: meal) { quantities in add(meal, quantities: quantities) }
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $saving) { meal in
            FoodSaveRecentSheet(meal: meal)
                .presentationDetents([.medium])
        }
    }

    private func numbers(_ calories: Double, _ protein: Double) -> String {
        [view.showCalories ? "\(Int(calories.rounded())) kcal" : nil, "P \(Int(protein.rounded())) g"].compactMap { $0 }.joined(separator: " · ")
    }

    private func savedRow(_ meal: FoodSavedMeal) -> some View {
        HStack(spacing: 8) {
            Button { adjusting = meal } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(meal.name).foregroundStyle(.primary)
                    Text("\(numbers(meal.calories, meal.proteinG)) · \(meal.items.count) items\(meal.timesUsed > 0 ? " · added \(meal.timesUsed)×" : "")")
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                let payload = FoodSaveMealPayload(name: meal.name, defaultMeal: meal.defaultMeal, isFavorite: !meal.isFavorite)
                let id = meal.id
                Task { await Toaster.shared.run(nil) { try await API.shared.put("/api/nutrition/saved-meals/\(id)", payload) } }
            } label: {
                Image(systemName: meal.isFavorite ? "star.fill" : "star").foregroundStyle(meal.isFavorite ? FoodColor.carbs : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Favourite")
            Button("Add") { add(meal, quantities: nil) }
                .buttonStyle(.glassProminent)
                .tint(Theme.food)
                .disabled(busy)
        }
        .swipeActions {
            Button(role: .destructive) {
                let id = meal.id
                Task { await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/nutrition/saved-meals/\(id)") } }
            } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private func recentRow(_ meal: FoodRecentMeal) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.items.joined(separator: ", ")).lineLimit(2)
                Text("\(numbers(meal.calories, meal.proteinG)) · \(FoodMeal.title(meal.meal)) · \(FoodAPI.dayLabel(meal.date))")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button { saving = meal } label: { Image(systemName: "bookmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Save this meal")
            Button("Add") { copy(meal) }
                .buttonStyle(.glassProminent)
                .tint(Theme.food)
                .disabled(busy)
        }
    }

    private func done() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let onDone { onDone() } else { dismiss() }
    }

    private func add(_ meal: FoodSavedMeal, quantities: [Double]?) {
        busy = true
        let payload = FoodLogSavedPayload(id: clientId(), date: date, meal: slot?.rawValue ?? meal.defaultMeal, quantities: quantities)
        let id = meal.id
        Task {
            var ok = false
            await Toaster.shared.run("Added") {
                try await API.shared.post("/api/nutrition/saved-meals/\(id)/log", payload)
                ok = true
            }
            busy = false
            if ok { done() }
        }
    }

    private func copy(_ meal: FoodRecentMeal) {
        busy = true
        let payload = FoodCopyPayload(fromDate: meal.date, toDate: date, meal: meal.meal, toMeal: slot?.rawValue ?? meal.meal)
        Task {
            var ok = false
            await Toaster.shared.run("Added") {
                try await API.shared.post("/api/nutrition/diary/copy", payload)
                ok = true
            }
            busy = false
            if ok { done() }
        }
    }
}

/// Portions for this time; the saved meal stays as it is.
private struct FoodAdjustMealSheet: View {
    let meal: FoodSavedMeal
    let onAdd: ([Double]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var quantities: [Double?]
    @State private var confirmDelete = false

    init(meal: FoodSavedMeal, onAdd: @escaping ([Double]) -> Void) {
        self.meal = meal
        self.onAdd = onAdd
        _quantities = State(initialValue: meal.items.map { Optional($0.quantity) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Array(meal.items.enumerated()), id: \.element.id) { i, item in
                        FoodNumberRow(title: item.itemName, value: Binding(get: { quantities[i] }, set: { quantities[i] = $0 }),
                                      unit: item.quantityUnit == "serving" ? String(localized: "serving") : item.quantityUnit)
                    }
                } footer: { Text("Adjust portions") }
                Section {
                    Button("Delete saved meal", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let q = quantities.map { $0 ?? 0 }
                        dismiss()
                        onAdd(q)
                    }
                    .disabled(quantities.contains { ($0 ?? 0) <= 0 })
                }
            }
            .confirmationDialog("Delete this saved meal? Logged meals stay.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    let id = meal.id
                    Task {
                        await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/nutrition/saved-meals/\(id)") }
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Save a recent meal (as it was logged that day) for later.
private struct FoodSaveRecentSheet: View {
    let meal: FoodRecentMeal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var favorite = true
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Usual breakfast)", text: $name)
                    Toggle("Favourite", isOn: $favorite)
                } footer: { Text(meal.items.joined(separator: ", ")) }
            }
            .navigationTitle("Save this meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        busy = true
                        let payload = FoodSaveMealPayload(name: name.trimmed, defaultMeal: meal.meal, isFavorite: favorite, fromDate: meal.date, fromMeal: meal.meal)
                        Task {
                            var ok = false
                            await Toaster.shared.run("Saved") {
                                try await API.shared.post("/api/nutrition/saved-meals/", payload)
                                ok = true
                            }
                            busy = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(busy || name.trimmed.isEmpty)
                }
            }
        }
    }
}
