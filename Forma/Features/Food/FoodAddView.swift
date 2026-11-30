import SwiftUI
import UIKit

private enum FoodAddTab: String, CaseIterable, Identifiable {
    case recent, favorites, recipes
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .recent: "Recent"
        case .favorites: "Favorites"
        case .recipes: "Recipes"
        }
    }
}

/// Add food: search (with the scanner next to it), recents, favourites, recipes, quick add and new foods.
struct FoodAddView: View {
    let date: String
    let meal: FoodMeal
    var onDone: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var tab: FoodAddTab = .recent
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var searching = false
    @State private var picked: FoodItem?
    @State private var pickedRecipe: FoodRecipe?
    @State private var editorFood: FoodItem?
    @State private var editorOpen = false
    @State private var quickOpen = false
    @State private var route: FoodRoute?
    @State private var recent = Resource<[FoodItem]>("/api/nutrition/foods/recent")
    @State private var favorites = Resource<[FoodItem]>("/api/nutrition/foods/favorites")
    @State private var recipes = Resource<[FoodRecipe]>("/api/nutrition/recipes/")

    private var favoriteIds: Set<String> { Set((favorites.value ?? []).map(\.id)) }

    var body: some View {
        List {
            if !query.trimmed.isEmpty {
                Section {
                    if searching && results.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if results.isEmpty {
                        EmptyState(symbol: "magnifyingglass", title: String(localized: "No results"), detail: String(localized: "Try other words, or create the food."))
                    } else {
                        ForEach(results) { food in row(food) }
                    }
                }
            } else {
                Section {
                    Picker("List", selection: $tab) {
                        ForEach(FoodAddTab.allCases) { t in Text(t.title).tag(t) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowSeparator(.hidden)
                switch tab {
                case .recent: foodList(recent.value, loading: recent.value == nil && recent.error == nil)
                case .favorites: foodList(favorites.value, loading: favorites.value == nil && favorites.error == nil)
                case .recipes: recipeList
                }
            }
            if tab != .recipes || !query.trimmed.isEmpty {
                Section {
                    Button { editorFood = nil; editorOpen = true } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Create a new food").foregroundStyle(.primary)
                                Text("Enter a label once, reuse it any time").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Add food")
        .searchable(text: $query, prompt: "Search foods")
        .navigationDestination(item: $route) { r in foodDestination(r, onDone: onDone) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { quickOpen = true } label: { Image(systemName: "bolt.fill") }
                    .accessibilityLabel("Quick add")
                Button { route = .scan(date: date, meal: meal) } label: { Image(systemName: "barcode.viewfinder") }
                    .accessibilityLabel("Scan barcode")
            }
        }
        .live(every: 120) {
            await recent.load()
            await favorites.load()
            await recipes.load()
        }
        .task(id: query) { await search() }
        .sheet(item: $picked) { food in
            FoodQuantitySheet(food: food, meal: meal) { grams, chosen in
                try await API.shared.post("/api/nutrition/diary", FoodAddDiaryPayload(id: clientId(), date: date, meal: chosen.rawValue, foodItemId: food.id, quantity: grams))
                Toaster.shared.show("\(food.name) ✓")
                finish()
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $pickedRecipe) { recipe in
            FoodRecipeServingsSheet(recipe: recipe) { servings in
                try await API.shared.post("/api/nutrition/diary", FoodAddDiaryPayload(id: clientId(), date: date, meal: meal.rawValue, recipeId: recipe.id, quantity: servings))
                Toaster.shared.show("\(recipe.name) ✓")
                finish()
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $editorOpen) {
            FoodEditorSheet(initial: editorFood, barcode: nil) { food in
                Refresh.shared.bump()
                if editorFood == nil {
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        picked = food
                    }
                }
            }
        }
        .sheet(isPresented: $quickOpen) {
            FoodQuickAddSheet(date: date, meal: meal) { finish() }
                .presentationDetents([.medium, .large])
        }
    }

    private func finish() {
        Refresh.shared.bump()
        if let onDone { onDone() } else { dismiss() }
    }

    private func search() async {
        let q = query.trimmed
        guard !q.isEmpty else { results = []; searching = false; return }
        searching = true
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        let found = (try? await API.shared.get("/api/nutrition/foods/?query=\(encoded)", as: [FoodItem].self)) ?? []
        if Task.isCancelled { return }
        results = found
        searching = false
    }

    @ViewBuilder
    private func foodList(_ list: [FoodItem]?, loading: Bool) -> some View {
        Section {
            if loading {
                ProgressView().frame(maxWidth: .infinity)
            } else if (list ?? []).isEmpty {
                EmptyState(symbol: "fork.knife", title: String(localized: "Nothing here yet"), detail: String(localized: "Search for a food or create one."))
            } else {
                ForEach(list ?? []) { food in row(food) }
            }
        }
    }

    private func row(_ food: FoodItem) -> some View {
        let fav = favoriteIds.contains(food.id)
        return HStack(spacing: 6) {
            Button { picked = food } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(food.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                        if !food.isVerified { StatusPill(text: String(localized: "Unverified")) }
                    }
                    Text("\(Int(food.caloriesPer100g.rounded())) kcal · P \(Int(food.proteinPer100g.rounded())) · C \(Int(food.carbsPer100g.rounded())) · F \(Int(food.fatPer100g.rounded())) per 100 g\(food.brand.map { " · \($0)" } ?? "")")
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                let id = food.id
                Task {
                    await Toaster.shared.run(fav ? "Removed from favorites" : "Added to favorites") {
                        if fav { try await API.shared.delete("/api/nutrition/foods/\(id)/favorite") } else { try await API.shared.post("/api/nutrition/foods/\(id)/favorite") }
                    }
                    await favorites.load()
                }
            } label: {
                Image(systemName: fav ? "star.fill" : "star").foregroundStyle(fav ? FoodColor.carbs : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Favorites")
        }
        .contextMenu {
            if food.isMine || !food.isVerified {
                Button { editorFood = food; editorOpen = true } label: { Label(food.isMine ? "Edit food" : "Check label", systemImage: "pencil") }
            }
        }
    }

    @ViewBuilder
    private var recipeList: some View {
        Section {
            if recipes.value == nil && recipes.error == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if (recipes.value ?? []).isEmpty {
                EmptyState(symbol: "book", title: String(localized: "No recipes yet"), detail: String(localized: "Combine foods into a recipe, then log it by the serving."))
                Button { route = .recipes } label: { Label("New recipe", systemImage: "plus") }
            } else {
                ForEach(recipes.value ?? []) { recipe in
                    Button { pickedRecipe = recipe } label: {
                        HStack {
                            Image(systemName: "book.fill").foregroundStyle(Theme.food)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recipe.name).foregroundStyle(.primary)
                                Text("\(Int(recipe.caloriesPerServing.rounded())) kcal · P \(Int(recipe.proteinPerServing.rounded())) g per serving")
                                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(Theme.food)
                        }
                    }
                }
            }
        }
    }
}

/// Amount + meal picker shown after tapping a food; macros follow live.
struct FoodQuantitySheet: View {
    let food: FoodItem
    let onConfirm: @MainActor (Double, FoodMeal) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var grams: Double?
    @State private var meal: FoodMeal
    @State private var busy = false

    init(food: FoodItem, meal: FoodMeal, onConfirm: @escaping @MainActor (Double, FoodMeal) async throws -> Void) {
        self.food = food
        self.onConfirm = onConfirm
        _grams = State(initialValue: food.servingSizeG ?? 100)
        _meal = State(initialValue: meal)
    }

    var body: some View {
        let factor = (grams ?? 0) / 100
        NavigationStack {
            Form {
                if !food.isVerified {
                    Text("Imported data — check the numbers before trusting them.").font(.footnote).foregroundStyle(.secondary)
                }
                Section { FoodMealPicker(meal: $meal) }
                Section {
                    FoodNumberRow(title: String(localized: "Amount"), value: $grams, unit: "g")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if let s = food.servingSizeG {
                                Button("1 \(food.servingName ?? String(localized: "serving")) (\(Units.trim(s, 1)) g)") { grams = s }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                            ForEach([50.0, 100, 150, 200], id: \.self) { p in
                                Button("\(Int(p)) g") { grams = p }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.secondary)
                            }
                        }
                        .font(.footnote)
                    }
                }
                Section {
                    HStack {
                        macro("\(Int((food.caloriesPer100g * factor).rounded()))", String(localized: "Calories"))
                        macro(Units.trim(food.proteinPer100g * factor, 1), String(localized: "Protein"))
                        macro(Units.trim(food.carbsPer100g * factor, 1), String(localized: "Carbs"))
                        macro(Units.trim(food.fatPer100g * factor, 1), String(localized: "Fat"))
                    }
                }
            }
            .navigationTitle(food.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { confirm() }.disabled(busy || (grams ?? 0) <= 0)
                }
            }
        }
    }

    private func macro(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func confirm() {
        guard let g = grams, g > 0 else { return }
        busy = true
        Task {
            do {
                try await onConfirm(g, meal)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            busy = false
        }
    }
}

/// Servings of a recipe to log.
struct FoodRecipeServingsSheet: View {
    let recipe: FoodRecipe
    let onConfirm: @MainActor (Double) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var servings: Double? = 1
    @State private var busy = false

    var body: some View {
        let s = servings ?? 0
        NavigationStack {
            Form {
                FoodNumberRow(title: String(localized: "Servings"), value: $servings)
                Text("\(Int((recipe.caloriesPerServing * s).rounded())) kcal · P \(Int((recipe.proteinPerServing * s).rounded())) · C \(Int((recipe.carbsPerServing * s).rounded())) · F \(Int((recipe.fatPerServing * s).rounded()))")
                    .font(.headline.monospacedDigit())
                    .frame(maxWidth: .infinity)
            }
            .navigationTitle(recipe.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        busy = true
                        Task {
                            do {
                                try await onConfirm(s)
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                dismiss()
                            } catch {
                                Toaster.shared.show(error.localizedDescription, error: true)
                            }
                            busy = false
                        }
                    }
                    .disabled(busy || s <= 0)
                }
            }
        }
    }
}

/// Quick add: macros straight to the diary, no food entry needed.
struct FoodQuickAddSheet: View {
    let date: String
    let meal: FoodMeal
    let onAdded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var calories: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                } footer: { Text("Log calories directly without picking a food.") }
                Section {
                    FoodNumberRow(title: String(localized: "Calories"), value: $calories, unit: "kcal")
                    FoodNumberRow(title: String(localized: "Protein"), value: $protein, unit: "g")
                    FoodNumberRow(title: String(localized: "Carbs"), value: $carbs, unit: "g")
                    FoodNumberRow(title: String(localized: "Fat"), value: $fat, unit: "g")
                }
            }
            .navigationTitle("Quick add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(busy || name.trimmed.isEmpty || calories == nil)
                }
            }
        }
    }

    private func add() {
        busy = true
        let payload = FoodAddDiaryPayload(id: clientId(), date: date, meal: meal.rawValue, quantity: 1, manualName: name.trimmed,
                                          manualCalories: calories ?? 0, manualProteinG: protein ?? 0, manualCarbsG: carbs ?? 0, manualFatG: fat ?? 0)
        Task {
            var ok = false
            await Toaster.shared.run("Added") {
                try await API.shared.post("/api/nutrition/diary", payload)
                ok = true
            }
            busy = false
            if ok {
                dismiss()
                onAdded()
            }
        }
    }
}

/// Create / edit / review a food. Editing an imported food marks it verified.
struct FoodEditorSheet: View {
    let initial: FoodItem?
    let barcode: String?
    let onSaved: (FoodItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var form: FoodSaveFoodPayload
    @State private var busy = false

    init(initial: FoodItem?, barcode: String?, onSaved: @escaping (FoodItem) -> Void) {
        self.initial = initial
        self.barcode = barcode
        self.onSaved = onSaved
        var f = FoodSaveFoodPayload()
        if let i = initial {
            f.name = i.name
            f.brand = i.brand
            f.barcode = i.barcode
            f.caloriesPer100g = i.caloriesPer100g
            f.proteinPer100g = i.proteinPer100g
            f.carbsPer100g = i.carbsPer100g
            f.fatPer100g = i.fatPer100g
            f.fiberPer100g = i.fiberPer100g
            f.sugarPer100g = i.sugarPer100g
            f.sodiumMgPer100g = i.sodiumMgPer100g
            f.servingSizeG = i.servingSizeG
            f.servingName = i.servingName
            f.sharedWithFriends = i.sharedWithFriends
        } else {
            f.barcode = barcode
        }
        _form = State(initialValue: f)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let i = initial, !i.isVerified {
                    Text("Imported data — check the numbers before trusting them.").font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    TextField("Name", text: $form.name)
                    TextField("Brand", text: Binding(get: { form.brand ?? "" }, set: { form.brand = $0.isEmpty ? nil : $0 }))
                    TextField("Barcode", text: Binding(get: { form.barcode ?? "" }, set: { form.barcode = $0.isEmpty ? nil : $0 }))
                        .keyboardType(.numberPad)
                }
                Section("per 100 g") {
                    FoodNumberRow(title: String(localized: "Calories"), value: foodOptional($form.caloriesPer100g), unit: "kcal")
                    FoodNumberRow(title: String(localized: "Protein"), value: foodOptional($form.proteinPer100g), unit: "g")
                    FoodNumberRow(title: String(localized: "Carbs"), value: foodOptional($form.carbsPer100g), unit: "g")
                    FoodNumberRow(title: String(localized: "Fat"), value: foodOptional($form.fatPer100g), unit: "g")
                    FoodNumberRow(title: String(localized: "Fiber (optional)"), value: $form.fiberPer100g, unit: "g", prompt: "–")
                    FoodNumberRow(title: String(localized: "Sugar (optional)"), value: $form.sugarPer100g, unit: "g", prompt: "–")
                    FoodNumberRow(title: String(localized: "Sodium (optional)"), value: $form.sodiumMgPer100g, unit: "mg", prompt: "–")
                }
                Section {
                    FoodNumberRow(title: String(localized: "Serving size"), value: $form.servingSizeG, unit: "g", prompt: "–")
                    TextField("Serving name", text: Binding(get: { form.servingName ?? "" }, set: { form.servingName = $0.isEmpty ? nil : $0 }))
                }
                if initial == nil || initial?.isMine == true {
                    Section { Toggle("Share with friends", isOn: $form.sharedWithFriends) }
                }
            }
            .navigationTitle(initial == nil ? "New food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(busy || form.name.trimmed.isEmpty)
                }
            }
        }
    }

    private func save() {
        busy = true
        let payload = form
        let id = initial?.id
        Task {
            do {
                let saved: FoodItem
                if let id {
                    saved = try await API.shared.put("/api/nutrition/foods/\(id)", payload, as: FoodItem.self)
                } else {
                    saved = try await API.shared.post("/api/nutrition/foods/", payload, as: FoodItem.self)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
                onSaved(saved)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            busy = false
        }
    }
}
