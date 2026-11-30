import Foundation

/// One item of a meal being reviewed before saving. Numbers follow the grams until the user edits them.
/// (Port of the web's lib/nutrition/draft.ts.)
struct FoodDraftItem: Identifiable, Hashable {
    var key: String
    var name: String
    var kind: String
    var foodItemId: String?
    var recipeId: String?
    /// Grams for foods and estimates, servings for recipes.
    var amount: Double
    var per100: FoodPer100?
    var calories: Double?
    var proteinG: Double?
    var carbsG: Double?
    var fatG: Double?
    var fiberG: Double?
    var source: String?
    var confidence: String?
    var assumption: FoodAssumption?
    var portions: [FoodPortionOption]?
    var portion: String?
    var note: String?
    var corrected = false
    var verification: String?
    var sourceRef: String?
    var attribution: String?
    var brand: String?
    var labelIssues: [String] = []
    var ambiguous = false
    var alternatives: [FoodParsedItem] = []
    var productHint = false
    var gramsLow: Double?
    var gramsHigh: Double?
    var units: [String: Double]?
    var servingNote: String?
    var input: String?
    /// Which read produced it ("text", "photo", "scan-…"), so a new read replaces only its own items.
    var origin: String

    var id: String { key }
    var isReady: Bool { amount > 0 && calories != nil }
    var isRecipe: Bool { kind == "recipe" }
    var isUnmatched: Bool { kind == "unmatched" }

    private static func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    static func from(parsed item: FoodParsedItem, index: Int, origin: String = "text", input: String? = nil) -> FoodDraftItem {
        FoodDraftItem(
            key: "\(origin)-\(index)-\(item.text)",
            name: item.name,
            kind: item.kind,
            foodItemId: item.foodItemId,
            recipeId: item.recipeId,
            amount: item.kind == "recipe" ? item.quantity : (item.grams ?? item.quantity),
            per100: item.per100,
            calories: item.calories,
            proteinG: item.proteinG,
            carbsG: item.carbsG,
            fatG: item.fatG,
            fiberG: item.fiberG,
            source: item.source == "None" ? nil : item.source,
            confidence: item.confidence,
            assumption: item.assumption,
            portions: item.question?.options,
            portion: item.question?.chosen,
            note: item.note,
            corrected: false,
            verification: item.verification,
            sourceRef: item.sourceRef,
            attribution: item.attribution,
            brand: item.brand,
            labelIssues: item.labelIssues ?? [],
            ambiguous: item.ambiguous ?? false,
            alternatives: item.alternatives ?? [],
            productHint: item.productHint ?? false,
            gramsLow: item.gramsLow,
            gramsHigh: item.gramsHigh,
            units: item.units,
            servingNote: item.servingNote,
            input: input,
            origin: origin
        )
    }

    /// A food picked from a scan, search, recents or favourites: its serving (or 100 g), numbers from its label.
    static func from(food: FoodItem, origin: String, input: String) -> FoodDraftItem {
        let grams = (food.servingSizeG ?? 0) > 0 ? (food.servingSizeG ?? 100) : 100
        let per100 = FoodPer100(calories: food.caloriesPer100g, proteinG: food.proteinPer100g, carbsG: food.carbsPer100g, fatG: food.fatPer100g, fiberG: food.fiberPer100g)
        let database = food.source == "Dataset" || food.source == "Usda"
        let label = !database && !food.isVerified
        var units: [String: Double]? = nil
        if let s = food.servingSizeG { units = ["serving": s] }
        let item = FoodDraftItem(
            key: "\(origin)-\(food.id)",
            name: (food.brand != nil && !database) ? "\(food.name) · \(food.brand ?? "")" : food.name,
            kind: database ? "dataset" : food.source == "OpenFoodFacts" ? "product" : "food",
            foodItemId: food.id,
            recipeId: nil,
            amount: grams,
            per100: per100,
            source: database ? "Database" : label ? "Label" : "Food",
            confidence: label ? "Medium" : "High",
            verification: database || food.isVerified ? "Verified" : "Unverified",
            sourceRef: food.externalId ?? (food.barcode.map { "off:\($0)" } ?? "food:\(food.id)"),
            attribution: food.source == "OpenFoodFacts" ? "Open Food Facts" : nil,
            brand: food.brand,
            labelIssues: food.labelIssues ?? [],
            units: units,
            servingNote: (food.servingSizeG != nil) ? food.servingName : nil,
            input: input,
            origin: origin
        )
        return item.withAmount(grams)
    }

    /// "Change food": the other food at the amount already set (the user's grams are kept).
    func switched(to alternative: FoodParsedItem) -> FoodDraftItem {
        var next = FoodDraftItem.from(parsed: alternative, index: 0, origin: origin, input: input)
        next.key = key
        next.ambiguous = false
        next.alternatives = []
        next.gramsLow = gramsLow
        next.gramsHigh = gramsHigh
        let keepAmount = amount
        next.amount = keepAmount
        return (next.per100 != nil && !isRecipe) ? next.withAmount(keepAmount) : next
    }

    /// The answer to a hidden-ingredient question as its own item (none adds nothing).
    static func from(clarification q: FoodClarification, grams: Double, origin: String, input: String?) -> FoodDraftItem? {
        guard grams > 0 else { return nil }
        var item = FoodDraftItem.from(parsed: q.item, index: 0, origin: "\(origin)-q-\(q.id)", input: input).withAmount(grams)
        item.name = q.item.name
        item.servingNote = q.ingredient
        return item
    }

    /// Items from a read of one kind replace that kind's previous items; others stay.
    static func merge(_ list: [FoodDraftItem], origin: String, next: [FoodDraftItem]) -> [FoodDraftItem] {
        list.filter { $0.origin != origin && !$0.origin.hasPrefix("\(origin)-q-") } + next
    }

    /// New amount: numbers rescale from the per-100 values (or per serving for recipes).
    func withAmount(_ newAmount: Double) -> FoodDraftItem {
        var next = self
        next.amount = newAmount
        next.assumption = nil
        next.portion = nil
        if corrected || newAmount <= 0 { return next }
        if isRecipe {
            let per = amount > 0 ? newAmount / amount : 0
            next.calories = calories.map { Self.r1($0 * per) }
            next.proteinG = proteinG.map { Self.r1($0 * per) }
            next.carbsG = carbsG.map { Self.r1($0 * per) }
            next.fatG = fatG.map { Self.r1($0 * per) }
            return next
        }
        guard let p = per100 else { return next }
        let f = newAmount / 100
        next.calories = Self.r1(p.calories * f)
        next.proteinG = Self.r1(p.proteinG * f)
        next.carbsG = Self.r1(p.carbsG * f)
        next.fatG = Self.r1(p.fatG * f)
        next.fiberG = p.fiberG.map { Self.r1($0 * f) }
        return next
    }

    func withPortion(_ size: String) -> FoodDraftItem {
        guard let option = portions?.first(where: { $0.size == size }) else { return self }
        var next = withAmount(option.grams)
        next.portion = size
        next.portions = portions
        if var a = assumption {
            a.unit = size
            a.grams = option.grams
            next.assumption = a
        }
        return next
    }

    /// The user's own numbers replace the estimate.
    func withNumbers(calories c: Double?? = .none, proteinG p: Double?? = .none, carbsG cb: Double?? = .none, fatG f: Double?? = .none) -> FoodDraftItem {
        var next = self
        if let c { next.calories = c }
        if let p { next.proteinG = p }
        if let cb { next.carbsG = cb }
        if let f { next.fatG = f }
        next.corrected = true
        if isUnmatched { next.confidence = nil }
        next.verification = "Manual"
        return next
    }

    private static let countedUnits = ["piece", "slice", "serving", "container", "bar", "can", "bottle", "scoop", "cup", "tbsp", "tsp"]

    /// The unit to count this food in (pieces, slices, servings…), when its source weighs one.
    var countUnit: (unit: String, grams: Double)? {
        guard let units, !isRecipe else { return nil }
        guard let u = Self.countedUnits.first(where: { (units[$0] ?? 0) >= 3 }), let g = units[u] else { return nil }
        return (u, g)
    }

    func unitCount(_ unitGrams: Double) -> Double { ((amount / unitGrams) * 2).rounded() / 2 }

    /// One more or one less of the counted unit (never below half a unit).
    func stepped(_ direction: Int) -> FoodDraftItem {
        guard let counted = countUnit else {
            return withAmount(Swift.max(5, (amount + Double(direction) * 10).rounded()))
        }
        let count = unitCount(counted.grams)
        let next = Swift.max(0.5, direction > 0 ? count.rounded(.down) + 1 : count.rounded(.up) - 1)
        return withAmount((next * counted.grams * 10).rounded() / 10)
    }

    /// What the API stores. Foods and recipes send their id (the server computes the numbers) unless
    /// the user corrected them; estimates send their numbers with where they came from.
    var payload: FoodMealItemPayload {
        let note = servingNote.map { String($0.prefix(120)) }
        if foodItemId != nil || recipeId != nil {
            var p = FoodMealItemPayload(foodItemId: foodItemId, recipeId: recipeId, quantity: amount, name: name)
            if corrected {
                p.calories = calories
                p.proteinG = proteinG ?? 0
                p.carbsG = carbsG ?? 0
                p.fatG = fatG ?? 0
                p.corrected = true
            }
            p.input = input
            p.servingNote = note
            return p
        }
        var p = FoodMealItemPayload(quantity: amount, unit: "g", name: name)
        p.calories = calories
        p.proteinG = proteinG ?? 0
        p.carbsG = carbsG ?? 0
        p.fatG = fatG ?? 0
        p.fiberG = fiberG
        p.source = (corrected && isUnmatched) ? "Manual" : source
        p.confidence = confidence
        p.estimateNote = assumption.map { "\($0.code):\(Units.trim($0.grams, 1))g" }
        if !corrected { p.sourceRef = sourceRef }
        p.input = input
        p.servingNote = note
        return p
    }

    /// The unreviewed product behind an item, for the food editor to check its label.
    var labelFood: FoodItem? {
        guard let id = foodItemId, let p = per100, verification == "Unverified" else { return nil }
        var plain = name
        if let b = brand, name.hasSuffix(" · \(b)") { plain = String(name.dropLast(b.count + 3)) }
        var barcode: String? = nil
        if let ref = sourceRef, ref.hasPrefix("off:") { barcode = String(ref.dropFirst(4)) }
        return FoodItem(
            id: id, name: plain, brand: brand, barcode: barcode, source: "OpenFoodFacts",
            caloriesPer100g: p.calories, proteinPer100g: p.proteinG, carbsPer100g: p.carbsG, fatPer100g: p.fatG,
            fiberPer100g: p.fiberG, sugarPer100g: nil, sodiumMgPer100g: nil,
            servingSizeG: units?["serving"], servingName: servingNote,
            isVerified: false, isMine: false, sharedWithFriends: false, externalId: nil, labelIssues: nil
        )
    }

    /// "≈120 g (likely 90–150 g)" / "2 slices ≈ 64 g".
    var assumptionText: String? {
        guard let x = assumption else { return nil }
        if x.code == "photo_estimate", let lo = gramsLow, let hi = gramsHigh {
            return "≈\(FoodFmt.num(x.grams)) g (likely \(FoodFmt.num(lo))–\(FoodFmt.num(hi)) g)"
        }
        let unit: String? = x.code == "portion" ? (FoodText.sizes[x.unit ?? ""] ?? x.unit) : (FoodText.units[x.unit ?? ""] ?? x.unit)
        var values: [String: JSONValue] = ["grams": .number(x.grams)]
        if let c = x.count { values["count"] = .number(c) }
        if let unit { values["unit"] = .string(unit) }
        return FoodFmt.fill(FoodText.assumptions[x.code] ?? "", values)
    }

    static func totals(_ items: [FoodDraftItem]) -> (calories: Double, proteinG: Double, carbsG: Double, fatG: Double) {
        var c = 0.0, p = 0.0, cb = 0.0, f = 0.0
        for i in items {
            c += i.calories ?? 0
            p += i.proteinG ?? 0
            cb += i.carbsG ?? 0
            f += i.fatG ?? 0
        }
        return (calories: c, proteinG: p, carbsG: cb, fatG: f)
    }
}
