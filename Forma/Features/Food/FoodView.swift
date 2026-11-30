import SwiftUI
import UIKit

/// Screens pushed from the Food tab.
enum FoodRoute: Hashable {
    case meals(date: String, meal: FoodMeal?)
    case protein(date: String)
    case supplements
    case week
    case recipes
    case targets
    case summary
    case add(date: String, meal: FoodMeal)
    case scan(date: String, meal: FoodMeal)
}

enum FoodLogMode: String, Hashable {
    case typed = "type", scan, photo
}

/// Opens Add Meal as a sheet.
struct FoodLogRequest: Identifiable, Hashable {
    let date: String
    let meal: FoodMeal?
    let mode: FoodLogMode
    var id: String { "\(date)-\(meal?.rawValue ?? "-")-\(mode.rawValue)" }
}

/// Destination for a Food route (shared by every Food screen that pushes).
@MainActor @ViewBuilder
func foodDestination(_ route: FoodRoute, onDone: (() -> Void)? = nil) -> some View {
    switch route {
    case .meals(let date, let meal): FoodMealsView(date: date, meal: meal, onDone: onDone)
    case .protein(let date): FoodProteinView(date: date)
    case .supplements: FoodSupplementsView()
    case .week: FoodWeekView()
    case .recipes: FoodRecipesView()
    case .targets: FoodTargetsView()
    case .summary: FoodSummaryView()
    case .add(let date, let meal): FoodAddView(date: date, meal: meal, onDone: onDone)
    case .scan(let date, let meal): FoodScanView(date: date, meal: meal, onDone: onDone)
    }
}

/// The "Food" tab: today's diary with protein, calories and macros against targets, meals, supplements, water
/// and the optional check-in. Swipe the totals sideways to change day.
struct FoodView: View {
    @State private var date = DateOnly.today
    @State private var logRequest: FoodLogRequest?
    @State private var route: FoodRoute?

    var body: some View {
        FoodDiaryList(date: $date, route: $route, onLog: { meal, mode in
            logRequest = FoodLogRequest(date: date, meal: meal, mode: mode)
        })
        .id(date)
        .navigationTitle("Food")
        .navigationDestination(item: $route) { r in foodDestination(r) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { route = .week } label: { Label("Weekly review", systemImage: "chart.bar.xaxis") }
                    Button { route = .summary } label: { Label("Summary", systemImage: "chart.bar") }
                    Button { route = .recipes } label: { Label("Recipes", systemImage: "book") }
                    Button { route = .meals(date: date, meal: nil) } label: { Label("Meals", systemImage: "arrow.2.squarepath") }
                    Button { route = .supplements } label: { Label("Supplements", systemImage: "pills") }
                    Button { route = .targets } label: { Label("Goals & tracking", systemImage: "slider.horizontal.3") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More food screens")
            }
        }
        .sheet(item: $logRequest) { req in
            NavigationStack {
                FoodLogView(date: req.date, meal: req.meal, mode: req.mode, onDone: { logRequest = nil })
            }
        }
    }
}

private struct FoodDiaryList: View {
    @Binding var date: String
    @Binding var route: FoodRoute?
    let onLog: (FoodMeal?, FoodLogMode) -> Void

    @State private var diary: Resource<FoodDaySummary>
    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var water: Resource<FoodWaterDay>
    @State private var doses: Resource<[FoodDose]>
    @State private var context: Resource<FoodDayContext>
    @State private var editing: FoodDiaryEntry?
    @State private var proteinOpen = false
    @State private var checkInOpen = false
    @State private var zoneSynced = false

    init(date: Binding<String>, route: Binding<FoodRoute?>, onLog: @escaping (FoodMeal?, FoodLogMode) -> Void) {
        _date = date
        _route = route
        self.onLog = onLog
        let d = date.wrappedValue
        let time = d == DateOnly.today ? "&time=\(FoodAPI.localTime())" : ""
        _diary = State(initialValue: Resource("/api/nutrition/diary?date=\(d)"))
        _water = State(initialValue: Resource("/api/nutrition/water?date=\(d)"))
        _doses = State(initialValue: Resource("/api/supplements/day?date=\(d)\(time)"))
        _context = State(initialValue: Resource("/api/nutrition/context?date=\(d)&tz=\(FoodAPI.tz)"))
    }

    var body: some View {
        List {
            Section {
                FoodDayNavigator(date: $date)
            }
            if let day = diary.value {
                content(day)
            } else if let error = diary.error {
                Section {
                    ErrorBanner(text: error)
                    Button("Retry") { Task { await diary.load() } }
                }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30) }
            }
        }
        .listStyle(.insetGrouped)
        .live(every: 30) {
            await diary.load()
            await targets.load()
            await water.load()
            if date == DateOnly.today { doses.path = "/api/supplements/day?date=\(date)&time=\(FoodAPI.localTime())" }
            await doses.load()
            if targets.value?.activityHints ?? true { await context.load() }
            await syncTimeZone()
        }
        .sheet(item: $editing) { entry in
            FoodEntryEditSheet(entry: entry, detailed: FoodModeView(targets.value ?? diary.value?.targets).showTimes)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $proteinOpen) {
            FoodProteinSheet(date: date)
                .presentationDetents([.medium, .large])
        }
    }

    /// Keeps the stored time zone in step with the device (reminders and day boundaries).
    private func syncTimeZone() async {
        guard !zoneSynced, !Config.demo, let t = targets.value else { return }
        zoneSynced = true
        let zone = TimeZone.current.identifier
        if t.timeZone != zone {
            try? await API.shared.put("/api/nutrition/preferences", FoodPreferencesPayload(timeZone: zone))
        }
    }

    @ViewBuilder
    private func content(_ day: FoodDaySummary) -> some View {
        let t = day.targets
        let view = FoodModeView(targets.value ?? t)

        if t.isSetUp == false {
            Section {
                Button { route = .targets } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Set up your targets").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("Starting estimates you can change any time.").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "sparkles").foregroundStyle(Theme.food) }
                }
            }
        }

        Section {
            VStack(alignment: .leading, spacing: 14) {
                FoodRangeBar(label: String(localized: "Protein"), value: day.proteinG, target: t.proteinG, range: t.proteinRange, unit: "g",
                             color: FoodColor.protein, hint: FoodFmt.rangeHint(day.proteinG, t.proteinRange, unit: "g", withGap: true), big: true)
                HStack {
                    Button { proteinOpen = true } label: { Label("Protein", systemImage: "plus") }
                        .buttonStyle(.glass)
                        .tint(FoodColor.protein)
                        .accessibilityIdentifier("food-add-protein")
                    Spacer()
                    Button { route = .protein(date: date) } label: {
                        HStack(spacing: 2) { Text("Protein log"); Image(systemName: "chevron.right") }.font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
                if view.showCalories {
                    if view.showMacros {
                        FoodRangeBar(label: String(localized: "Calories · Logged so far"), value: day.calories, target: t.caloriesKcal, range: t.caloriesRange,
                                     unit: "kcal", color: FoodColor.calories, hint: FoodFmt.rangeHint(day.calories, t.caloriesRange, unit: "kcal", withGap: false))
                    } else {
                        Text("Logged so far: \(Int(day.calories.rounded())) kcal\(t.caloriesRange.map { " · " + FoodFmt.range($0) } ?? "")")
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                if view.showMacros {
                    HStack(spacing: 14) {
                        FoodRangeBar(label: String(localized: "Carbs"), value: day.carbsG, target: t.carbsG, unit: "g", color: FoodColor.carbs)
                        FoodRangeBar(label: String(localized: "Fat"), value: day.fatG, target: t.fatG, unit: "g", color: FoodColor.fat)
                    }
                }
                if view.showMicros, day.fiberG != nil || day.sodiumMg != nil {
                    Text([day.fiberG.map { "Fiber \(Int($0.rounded())) g" }, day.sodiumMg.map { "Sodium \(Int($0.rounded())) mg" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                dayStatus(day)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 40).onEnded { v in
                    guard abs(v.translation.width) > 80, abs(v.translation.height) < 50 else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    date = FoodAPI.addDays(date, v.translation.width < 0 ? 1 : -1)
                }
            )
        }

        if let ctx = context.value, let hint = ctx.hint, targets.value?.activityHints ?? true {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.labels.map { FoodText.contextLabels[$0] ?? $0 }.joined(separator: " · ")).font(.footnote.weight(.semibold))
                        Text(FoodText.contextHints[hint] ?? "").font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "figure.run").foregroundStyle(Theme.accent) }
            }
        }

        Section {
            Button { onLog(nil, .typed) } label: {
                Label("Add meal", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.food)
            .accessibilityIdentifier("food-add-meal")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    shortcut("Repeat", "arrow.2.squarepath") { route = .meals(date: date, meal: nil) }
                    shortcut("Scan", "barcode.viewfinder") { onLog(nil, .scan) }
                    shortcut("Photo", "camera") { onLog(nil, .photo) }
                    shortcut("Supplements", "pills") { route = .supplements }
                    shortcut("Week", "calendar") { route = .week }
                }
            }
        }
        .listRowSeparator(.hidden)

        if let list = doses.value, !list.isEmpty {
            Section {
                ForEach(list) { d in FoodDoseRow(dose: d, date: date, compact: true) }
            } header: {
                HStack {
                    Text("Supplements")
                    Spacer()
                    Button("See all") { route = .supplements }.font(.footnote).textCase(nil)
                }
            }
        }

        if day.entries.isEmpty {
            Section {
                VStack(spacing: 10) {
                    Text("Nothing logged yet — that's fine. Log what you want to track.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button {
                        let from = FoodAPI.addDays(date, -1)
                        let to = date
                        Task {
                            await Toaster.shared.run("Copied") {
                                try await API.shared.post("/api/nutrition/diary/copy", FoodCopyPayload(fromDate: from, toDate: to))
                            }
                        }
                    } label: { Label("Copy yesterday", systemImage: "plus.square.on.square") }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }

        ForEach(FoodMeal.allCases) { meal in
            mealSection(meal, entries: day.entries.filter { $0.meal == meal.rawValue }, view: view)
        }

        waterSection

        Section {
            DisclosureGroup(isExpanded: $checkInOpen) {
                VStack(spacing: 14) {
                    FoodScale(label: String(localized: "Hunger"), value: day.checkIn?.hunger) { v in checkIn(FoodCheckInPayload(hunger: v)) }
                    FoodScale(label: String(localized: "Energy"), value: day.checkIn?.energy) { v in checkIn(FoodCheckInPayload(energy: v)) }
                    FoodScale(label: String(localized: "Recovery"), value: day.checkIn?.recovery) { v in checkIn(FoodCheckInPayload(recovery: v)) }
                }
                .padding(.vertical, 6)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("How was today?").font(.subheadline.weight(.semibold))
                    Text("Optional — helps the weekly review.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func shortcut(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).font(.footnote.weight(.medium)) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.secondary)
    }

    @ViewBuilder
    private func dayStatus(_ day: FoodDaySummary) -> some View {
        if let log = day.log, log.state != "NotLogged" {
            let reason = FoodFmt.fill(FoodText.dayReasons[log.reason] ?? "", ["n": .number(Double(log.mealsLogged))])
            let marked = day.checkIn?.completeness
            HStack {
                HStack(spacing: 0) {
                    Text(FoodText.dayStates[log.state] ?? log.state).fontWeight(.medium)
                    if !reason.isEmpty { Text(" · \(reason)").foregroundStyle(.secondary) }
                }
                .font(.footnote)
                .lineLimit(2)
                Spacer()
                Button(marked != nil ? "Cancel" : log.state == "Complete" ? "Not everything is logged" : "This day is complete") {
                    if marked != nil { checkIn(FoodCheckInPayload(clearCompleteness: true)) }
                    else { checkIn(FoodCheckInPayload(completeness: log.state == "Complete" ? "Partial" : "Complete")) }
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        }
    }

    private func checkIn(_ payload: FoodCheckInPayload) {
        let d = date
        Task {
            await Toaster.shared.run(nil) { try await API.shared.put("/api/nutrition/days/\(d)", payload) }
        }
    }

    @ViewBuilder
    private func mealSection(_ meal: FoodMeal, entries: [FoodDiaryEntry], view: FoodModeView) -> some View {
        let calories = entries.reduce(0) { $0 + $1.calories }
        let protein = entries.reduce(0) { $0 + $1.proteinG }
        Section {
            ForEach(entries) { entry in
                Button { editing = entry } label: { entryRow(entry, view: view) }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button(role: .destructive) {
                            let id = entry.id
                            Task { await Toaster.shared.run("Removed") { try await API.shared.delete("/api/nutrition/diary/\(id)") } }
                        } label: { Label("Delete", systemImage: "trash") }
                    }
            }
        } header: {
            HStack {
                Text(meal.title).font(.headline).foregroundStyle(.primary).textCase(nil)
                Spacer()
                if !entries.isEmpty {
                    Text("P \(Int(protein.rounded())) g\(view.showCalories ? " · \(Int(calories.rounded())) kcal" : "")")
                        .font(.caption).monospacedDigit().textCase(nil)
                }
                Button { onLog(meal, .typed) } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .buttonStyle(.borderless)
                    .tint(Theme.food)
                    .accessibilityLabel("Add meal: \(meal.title)")
            }
        }
    }

    private func entryRow(_ entry: FoodDiaryEntry, view: FoodModeView) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.itemName).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(entryDetail(entry, view: view)).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                if view.showSources { FoodSourceBadge(source: entry.source, confidence: entry.confidence, corrected: entry.corrected ?? false) }
            }
            Spacer()
            Text(view.showCalories ? "\(Int(entry.calories.rounded()))" : "\(Int(entry.proteinG.rounded())) g")
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .contentShape(Rectangle())
    }

    private func entryDetail(_ entry: FoodDiaryEntry, view: FoodModeView) -> String {
        if entry.isProteinOnly { return String(localized: "Protein only") }
        var parts = ["\(Units.trim(entry.quantity, 1)) \(entry.quantityUnit == "serving" ? String(localized: "serving") : entry.quantityUnit)"]
        if view.showMacros {
            parts.append("P \(Int(entry.proteinG.rounded()))")
            parts.append("C \(Int(entry.carbsG.rounded()))")
            parts.append("F \(Int(entry.fatG.rounded()))")
        }
        if view.showTimes, let t = entry.eatenDate { parts.append(t.clock) }
        return parts.joined(separator: " · ")
    }

    private var waterSection: some View {
        let total = water.value?.totalMl ?? 0
        let target = water.value?.targetMl ?? 2500
        return Section {
            HStack(spacing: 12) {
                Image(systemName: "drop.fill")
                    .foregroundStyle(FoodColor.water)
                    .frame(width: 38, height: 38)
                    .background(FoodColor.water.opacity(0.15), in: .rect(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Water").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(FoodAPI.litres(total)) / \(FoodAPI.litres(target)) L").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    ProgressBar(value: total, total: Swift.max(target, 1), tint: FoodColor.water)
                    if let extras = water.value?.extras, !extras.isEmpty {
                        Text("\(FoodAPI.litres(water.value?.baseMl ?? 0)) L yours · " + extras.map { "+\(FoodAPI.litres($0.ml)) L \($0.name)" }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Button { addWater(-250) } label: { Image(systemName: "minus") }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .disabled(total <= 0)
                    .accessibilityLabel("-250 ml")
                Button { addWater(250) } label: { Image(systemName: "plus") }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(FoodColor.water)
                    .accessibilityLabel("+250 ml")
                    .accessibilityIdentifier("food-water-add")
            }
        }
    }

    private func addWater(_ ml: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let d = date
        Task { await Toaster.shared.run(nil) { try await API.shared.post("/api/nutrition/water", FoodWaterPayload(date: d, ml: ml)) } }
    }
}

/// Change the meal, the amount (numbers rescale) or the numbers themselves (a correction).
struct FoodEntryEditSheet: View {
    let entry: FoodDiaryEntry
    let detailed: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var meal: FoodMeal
    @State private var quantity: Double?
    @State private var calories: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var name: String
    @State private var time: Date
    @State private var timeSet: Bool
    @State private var busy = false

    init(entry: FoodDiaryEntry, detailed: Bool) {
        self.entry = entry
        self.detailed = detailed
        _meal = State(initialValue: FoodMeal(rawValue: entry.meal) ?? .snack)
        _quantity = State(initialValue: entry.quantity)
        _name = State(initialValue: entry.itemName)
        _time = State(initialValue: entry.eatenDate ?? Date())
        _timeSet = State(initialValue: entry.eatenDate != nil)
        _protein = State(initialValue: entry.isProteinOnly ? entry.proteinG : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if entry.source != nil || entry.corrected == true {
                    FoodSourceBadge(source: entry.source, confidence: entry.confidence, corrected: entry.corrected ?? false)
                }
                if entry.isProteinOnly {
                    Section {
                        FoodNumberRow(title: String(localized: "Grams"), value: $protein, unit: "g")
                        TextField("Name (optional)", text: $name)
                    }
                } else {
                    Section { FoodMealPicker(meal: $meal) }
                    Section {
                        FoodNumberRow(title: entry.quantityUnit == "serving" ? String(localized: "Servings") : "Amount (\(entry.quantityUnit))", value: $quantity)
                    }
                    Section {
                        FoodNumberRow(title: String(localized: "Calories"), value: $calories, unit: "kcal", prompt: "\(Int(entry.calories.rounded()))")
                        FoodNumberRow(title: String(localized: "Protein"), value: $protein, unit: "g", prompt: "\(Int(entry.proteinG.rounded()))")
                        FoodNumberRow(title: String(localized: "Carbs"), value: $carbs, unit: "g", prompt: "\(Int(entry.carbsG.rounded()))")
                        FoodNumberRow(title: String(localized: "Fat"), value: $fat, unit: "g", prompt: "\(Int(entry.fatG.rounded()))")
                    } footer: { Text("Numbers you type replace the entry's (a correction).") }
                    if detailed {
                        Section {
                            Toggle("Time eaten", isOn: $timeSet)
                            if timeSet { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute) }
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        busy = true
                        let id = entry.id
                        Task {
                            await Toaster.shared.run("Removed") { try await API.shared.delete("/api/nutrition/diary/\(id)") }
                            busy = false
                            dismiss()
                        }
                    } label: { Label(entry.isProteinOnly ? "Remove entry" : "Delete", systemImage: "trash") }
                    .disabled(busy)
                }
            }
            .navigationTitle(entry.isProteinOnly ? "Edit entry" : entry.itemName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!valid || busy)
                }
            }
        }
    }

    private var valid: Bool {
        if entry.isProteinOnly { return (protein ?? 0) > 0 && (protein ?? 0) <= 500 }
        return (quantity ?? 0) > 0
    }

    private func save() {
        var payload: FoodUpdateDiaryPayload
        if entry.isProteinOnly {
            payload = FoodUpdateDiaryPayload(meal: entry.meal, quantity: 1, itemName: name.trimmed.isEmpty ? nil : name.trimmed, proteinG: protein)
        } else {
            payload = FoodUpdateDiaryPayload(meal: meal.rawValue, quantity: quantity ?? entry.quantity, calories: calories, proteinG: protein, carbsG: carbs, fatG: fat)
            if detailed && timeSet { payload.eatenAt = FoodAPI.iso(date: entry.date, time: time) }
        }
        busy = true
        let id = entry.id
        let body = payload
        Task {
            await Toaster.shared.run("Saved") { try await API.shared.put("/api/nutrition/diary/\(id)", body) }
            busy = false
            dismiss()
        }
    }
}
