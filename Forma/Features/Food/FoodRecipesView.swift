import SwiftUI
import UIKit

private struct FoodRecipeEdit: Identifiable {
    let recipe: FoodRecipe?
    let id = UUID()
}

/// Recipes: build once from foods, log by the serving.
struct FoodRecipesView: View {
    @State private var recipes = Resource<[FoodRecipe]>("/api/nutrition/recipes/")
    @State private var editing: FoodRecipeEdit?

    var body: some View {
        List {
            if let list = recipes.value {
                if list.isEmpty {
                    EmptyState(symbol: "book", title: String(localized: "No recipes yet"), detail: String(localized: "Combine foods into a recipe, then log it by the serving."))
                    Button { editing = FoodRecipeEdit(recipe: nil) } label: { Label("New recipe", systemImage: "plus") }
                } else {
                    Section {
                        ForEach(list) { recipe in
                            Button { editing = FoodRecipeEdit(recipe: recipe) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "book.fill").foregroundStyle(Theme.food)
                                        .frame(width: 34, height: 34)
                                        .background(Theme.food.opacity(0.14), in: .rect(cornerRadius: 9, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(recipe.name).foregroundStyle(.primary)
                                        Text("\(Int(recipe.caloriesPerServing.rounded())) kcal · P \(Int(recipe.proteinPerServing.rounded())) · C \(Int(recipe.carbsPerServing.rounded())) · F \(Int(recipe.fatPerServing.rounded())) per serving")
                                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    let id = recipe.id
                                    Task { await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/nutrition/recipes/\(id)") } }
                                } label: { Label("Delete recipe", systemImage: "trash") }
                            }
                        }
                    } footer: { Text("Build once, log by the serving") }
                }
            } else if let e = recipes.error {
                ErrorBanner(text: e)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Recipes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = FoodRecipeEdit(recipe: nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New recipe")
            }
        }
        .live(recipes, every: 120)
        .sheet(item: $editing) { e in FoodRecipeEditor(recipe: e.recipe) }
    }
}

private struct FoodIngredientDraft: Identifiable {
    let id = UUID()
    let foodItemId: String
    let foodName: String
    var quantityG: Double?
}

private struct FoodRecipeEditor: View {
    let recipe: FoodRecipe?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var servings: Double?
    @State private var ingredients: [FoodIngredientDraft]
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var busy = false
    @State private var confirmDelete = false

    init(recipe: FoodRecipe?) {
        self.recipe = recipe
        _name = State(initialValue: recipe?.name ?? "")
        _servings = State(initialValue: recipe?.servings ?? 2)
        _ingredients = State(initialValue: (recipe?.ingredients ?? []).map { FoodIngredientDraft(foodItemId: $0.foodItemId, foodName: $0.foodName, quantityG: $0.quantityG) })
    }

    private var valid: Bool { !name.trimmed.isEmpty && !ingredients.isEmpty && (servings ?? 0) >= 0.5 && ingredients.allSatisfy { ($0.quantityG ?? 0) > 0 } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Recipe name", text: $name)
                    FoodNumberRow(title: String(localized: "Servings"), value: $servings)
                }
                Section("Ingredients") {
                    ForEach($ingredients) { $ing in
                        HStack {
                            Text(ing.foodName).lineLimit(1)
                            Spacer()
                            FoodNumberField(title: "g", value: $ing.quantityG)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 80)
                            Text("g").foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { ingredients.remove(atOffsets: $0) }
                    TextField("Add ingredient", text: $query)
                    ForEach(results.prefix(8)) { food in
                        Button {
                            ingredients.append(FoodIngredientDraft(foodItemId: food.id, foodName: food.name, quantityG: food.servingSizeG ?? 100))
                            query = ""
                            results = []
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle").foregroundStyle(Theme.food)
                                Text(food.name).foregroundStyle(.primary)
                                if let b = food.brand { Text("· \(b)").foregroundStyle(.secondary) }
                            }
                            .lineLimit(1)
                        }
                    }
                }
                if recipe != nil {
                    Section {
                        Button("Delete recipe", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(recipe == nil ? "New recipe" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid || busy) }
            }
            .task(id: query) {
                let q = query.trimmed
                guard !q.isEmpty else { results = []; return }
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
                let found = (try? await API.shared.get("/api/nutrition/foods/?query=\(encoded)", as: [FoodItem].self)) ?? []
                if !Task.isCancelled { results = found }
            }
            .confirmationDialog("Delete this recipe?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete recipe", role: .destructive) {
                    guard let id = recipe?.id else { return }
                    Task {
                        await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/nutrition/recipes/\(id)") }
                        dismiss()
                    }
                }
            }
        }
    }

    private func save() {
        busy = true
        let payload = FoodRecipePayload(
            name: name.trimmed, servings: Swift.max(0.5, servings ?? 1),
            ingredients: ingredients.map { FoodRecipeIngredientPayload(foodItemId: $0.foodItemId, quantityG: $0.quantityG ?? 0) }
        )
        let id = recipe?.id
        Task {
            var ok = false
            await Toaster.shared.run("Saved") {
                if let id { try await API.shared.put("/api/nutrition/recipes/\(id)", payload) } else { try await API.shared.post("/api/nutrition/recipes/", payload) }
                ok = true
            }
            busy = false
            if ok { dismiss() }
        }
    }
}
