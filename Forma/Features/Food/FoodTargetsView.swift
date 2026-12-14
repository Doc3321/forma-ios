import SwiftUI
import UIKit

private struct FoodTargetsForm: Equatable {
    var caloriesKcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var waterMl: Double
    var customRanges: Bool
    var caloriesMin: Double
    var caloriesMax: Double
    var proteinMinG: Double
    var proteinMaxG: Double
    var goal: String
    var secondaryGoal: String
    var activity: String
    var fromEstimate = false

    init(_ t: FoodTargets) {
        caloriesKcal = t.caloriesKcal
        proteinG = t.proteinG
        carbsG = t.carbsG
        fatG = t.fatG
        waterMl = t.waterMl
        customRanges = t.caloriesMin != nil || t.proteinMinG != nil
        caloriesMin = t.caloriesMin ?? t.caloriesRange?.min ?? t.caloriesKcal - 150
        caloriesMax = t.caloriesMax ?? t.caloriesRange?.max ?? t.caloriesKcal + 150
        proteinMinG = t.proteinMinG ?? t.proteinRange?.min ?? t.proteinG - 10
        proteinMaxG = t.proteinMaxG ?? t.proteinRange?.max ?? t.proteinG + 10
        goal = t.goal ?? ""
        secondaryGoal = t.secondaryGoal ?? ""
        activity = t.activity ?? ""
    }

    var rangesValid: Bool {
        !customRanges || (caloriesMin <= caloriesKcal && caloriesKcal <= caloriesMax && proteinMinG <= proteinG && proteinG <= proteinMaxG)
    }
}

private struct FoodShareFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Goals & tracking: daily targets and flexible ranges, goal and activity, a starting estimate,
/// how you track (saved right away), history of changes, export and delete.
struct FoodTargetsView: View {
    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var history = Resource<[FoodGoalChange]>("/api/nutrition/goal-history")
    @State private var form: FoodTargetsForm?
    @State private var saved: FoodTargetsForm?
    @State private var busy = false
    @State private var estimate: FoodEstimateResponse?
    @State private var age: Double?
    @State private var height: Double?
    @State private var weight: Double?
    @State private var sex = "male"
    @State private var estimating = false
    @State private var deleteScope: String?
    @State private var typed = ""
    @State private var shareFile: FoodShareFile?

    var body: some View {
        Group {
            if let form, let t = targets.value {
                content(t, Binding(get: { self.form ?? form }, set: { self.form = $0 }))
            } else if let e = targets.error {
                List { ErrorBanner(text: e) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Goals & tracking")
        .live(every: 120) {
            await targets.load()
            await history.load()
            if form == nil, let t = targets.value {
                form = FoodTargetsForm(t)
                saved = form
            }
        }
        .sheet(item: $shareFile) { f in FoodActivitySheet(items: [f.url]) }
    }

    private func content(_ t: FoodTargets, _ f: Binding<FoodTargetsForm>) -> some View {
        let v = f.wrappedValue
        let macroKcal = v.proteinG * 4 + v.carbsG * 4 + v.fatG * 9
        let dirty = saved != nil && v != saved
        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Calories").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        Spacer()
                        Text("per day").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Int(v.caloriesKcal.rounded()))").font(.system(size: 40, weight: .bold).monospacedDigit())
                        Text("kcal").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        StatTile(value: "\(Int(v.proteinG.rounded())) g", label: String(localized: "Protein"), tint: FoodColor.protein)
                        StatTile(value: "\(Int(v.carbsG.rounded())) g", label: String(localized: "Carbs"), tint: FoodColor.carbs)
                        StatTile(value: "\(Int(v.fatG.rounded())) g", label: String(localized: "Fat"), tint: FoodColor.fat)
                    }
                }
            }

            Section {
                FoodNumberRow(title: String(localized: "Calories"), value: foodOptional(f.caloriesKcal), unit: "kcal")
                FoodNumberRow(title: String(localized: "Protein"), value: foodOptional(f.proteinG), unit: "g")
                FoodNumberRow(title: String(localized: "Carbs"), value: foodOptional(f.carbsG), unit: "g")
                FoodNumberRow(title: String(localized: "Fat"), value: foodOptional(f.fatG), unit: "g")
                FoodNumberRow(title: String(localized: "Water target"), value: foodOptional(f.waterMl), unit: "ml")
            } header: {
                Text("Targets and ranges")
            } footer: {
                Text("Protein, carbs and fat add up to \(Int(macroKcal.rounded())) kcal. A starting baseline for water: drink more on hot days and around long or hard sessions.")
            }

            Section {
                Picker("Flexible ranges", selection: f.customRanges) {
                    Text("Automatic (about ±5%)").tag(false)
                    Text("Set my own").tag(true)
                }
                .pickerStyle(.segmented)
                if v.customRanges {
                    FoodNumberRow(title: String(localized: "Calories from"), value: foodOptional(f.caloriesMin), unit: "kcal")
                    FoodNumberRow(title: String(localized: "Calories to"), value: foodOptional(f.caloriesMax), unit: "kcal")
                    FoodNumberRow(title: String(localized: "Protein from"), value: foodOptional(f.proteinMinG), unit: "g")
                    FoodNumberRow(title: String(localized: "Protein to"), value: foodOptional(f.proteinMaxG), unit: "g")
                    if !v.rangesValid {
                        Text("Each target must sit inside its range.").font(.footnote).foregroundStyle(Theme.urgent)
                    }
                } else {
                    Text([t.caloriesRange.map { FoodFmt.range($0) + " kcal" }, t.proteinRange.map { FoodFmt.range($0) + " g" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            } header: {
                Text("Flexible ranges")
            } footer: {
                Text("A starting estimate to adjust from experience — not a medical requirement.")
            }

            Section("Goal and activity") {
                Picker("Main goal", selection: Binding(get: { v.goal }, set: { g in
                    f.wrappedValue.goal = g
                    if f.wrappedValue.secondaryGoal == g { f.wrappedValue.secondaryGoal = "" }
                })) {
                    Text("None").tag("")
                    ForEach(FoodText.goals.map { $0.0 }, id: \.self) { k in Text(FoodText.goal(k) ?? k).tag(k) }
                }
                Picker("Second goal", selection: f.secondaryGoal) {
                    Text("None").tag("")
                    ForEach(FoodText.goals.map { $0.0 }.filter { $0 != v.goal }, id: \.self) { k in Text(FoodText.goal(k) ?? k).tag(k) }
                }
                Picker("Activity", selection: f.activity) {
                    Text("None").tag("")
                    ForEach(FoodText.activities.map { $0.0 }, id: \.self) { k in Text(FoodText.activity(k) ?? k).tag(k) }
                }
            }

            estimateSection(f)

            Section {
                Picker("How you track", selection: Binding(get: { t.trackingMode ?? "Light" }, set: { m in savePrefs(FoodPreferencesPayload(trackingMode: m)) })) {
                    ForEach(["Light", "Balanced", "Detailed"], id: \.self) { m in Text(FoodText.modes[m] ?? m).tag(m) }
                }
                .pickerStyle(.segmented)
                Text(FoodText.modeHints[t.trackingMode ?? "Light"] ?? "").font(.footnote).foregroundStyle(.secondary)
                Toggle(isOn: Binding(get: { t.showCalories ?? true }, set: { on in savePrefs(FoodPreferencesPayload(showCalories: on)) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show calories")
                        Text("Off: protein, meals and supplements only.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Training notes on food days", isOn: Binding(get: { t.activityHints ?? true }, set: { on in savePrefs(FoodPreferencesPayload(activityHints: on)) }))
            } header: {
                Text("How you track")
            } footer: {
                Text("Saved right away. Changing this never touches logged food.")
            }

            Section("Changes") {
                if let list = history.value {
                    if list.isEmpty { Text("No changes yet.").foregroundStyle(.secondary) }
                    ForEach(list) { c in historyRow(c) }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }

            dataSection

            if dirty {
                Color.clear.frame(height: 60).listRowBackground(Color.clear)
            }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            if dirty {
                Button { save() } label: { Text("Save changes").font(.headline).frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.food)
                    .disabled(busy || !v.rangesValid)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("food-targets-save")
            }
        }
    }

    @ViewBuilder
    private func estimateSection(_ f: Binding<FoodTargetsForm>) -> some View {
        Section {
            FoodNumberRow(title: String(localized: "Age"), value: $age, prompt: estimate.map { Units.trim($0.inputs.ageYears, 0) } ?? "–")
            FoodNumberRow(title: String(localized: "Height"), value: $height, unit: "cm", prompt: estimate.map { Units.trim($0.inputs.heightCm, 0) } ?? "–")
            FoodNumberRow(title: String(localized: "Weight"), value: $weight, unit: "kg", prompt: estimate.map { Units.trim($0.inputs.weightKg, 1) } ?? "–")
            Picker("Formula", selection: $sex) {
                Text("Male").tag("male")
                Text("Female").tag("female")
                Text("Prefer not to say (average)").tag("none")
            }
            Button { calculate(f.wrappedValue) } label: { Text(estimating ? "Calculating…" : "Calculate") }
                .disabled(estimating)
            if let r = estimate {
                let e = r.estimate
                VStack(alignment: .leading, spacing: 4) {
                    if !r.fromProfile.isEmpty { Text("Filled from your profile: \(r.fromProfile.joined(separator: ", "))").foregroundStyle(.secondary) }
                    Text("Resting energy (Mifflin–St Jeor): \(FoodFmt.num(e.bmr)) kcal")
                    Text("× activity \(FoodFmt.num(e.activityFactor)) = \(FoodFmt.num(e.maintenance)) kcal")
                    Text("× goal \(FoodFmt.num(e.goalFactor)) → \(FoodFmt.num(e.caloriesKcal)) kcal (to the nearest 50)")
                    Text("Protein \(FoodFmt.num(e.proteinPerKg)) g/kg × \(FoodFmt.num(r.inputs.weightKg)) kg = \(FoodFmt.num(e.proteinG)) g")
                    Text("Fat about \(FoodFmt.num(e.fatPerKg)) g/kg = \(FoodFmt.num(e.fatG)) g")
                    Text("Carbs: the rest = \(FoodFmt.num(e.carbsG)) g")
                    Text("Ranges: \(FoodFmt.num(e.caloriesMin))–\(FoodFmt.num(e.caloriesMax)) kcal, \(FoodFmt.num(e.proteinMinG))–\(FoodFmt.num(e.proteinMaxG)) g protein")
                        .foregroundStyle(.secondary)
                }
                .font(.footnote.monospacedDigit())
                Button("Use these numbers") {
                    var next = f.wrappedValue
                    next.caloriesKcal = e.caloriesKcal
                    next.proteinG = e.proteinG
                    next.carbsG = e.carbsG
                    next.fatG = e.fatG
                    next.customRanges = true
                    next.caloriesMin = e.caloriesMin
                    next.caloriesMax = e.caloriesMax
                    next.proteinMinG = e.proteinMinG
                    next.proteinMaxG = e.proteinMaxG
                    next.goal = r.inputs.goal
                    next.activity = r.inputs.activity
                    next.fromEstimate = true
                    f.wrappedValue = next
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.food)
            }
        } header: {
            Text("Starting estimate")
        } footer: {
            Text("From your age, height, weight, activity and goal. Nothing changes until you save.")
        }
    }

    private func historyRow(_ c: FoodGoalChange) -> some View {
        let date = API.parseDate(c.at).map { $0.formatted(date: .abbreviated, time: .omitted) } ?? c.at
        let bc = c.before?["caloriesKcal"].map { FoodFmt.render($0) + " → " } ?? ""
        let ac = c.after?["caloriesKcal"].map { FoodFmt.render($0) } ?? "–"
        let bp = c.before?["proteinG"].map { FoodFmt.render($0) + " → " } ?? ""
        let ap = c.after?["proteinG"].map { FoodFmt.render($0) } ?? "–"
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(date) · \(FoodText.goalSources[c.source] ?? c.source)").font(.footnote.weight(.medium))
            Text("\(bc)\(ac) kcal · P \(bp)\(ap) g").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            if let reason = c.reason, let text = FoodText.insights[reason] { Text(text).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private var dataSection: some View {
        Section {
            Button { export("/api/nutrition/export", name: "forma-nutrition.json") } label: { Label("Export (JSON)", systemImage: "square.and.arrow.down") }
            Button { export("/api/nutrition/export.csv", name: "forma-food-diary.csv") } label: { Label("Food diary (CSV)", systemImage: "tablecells") }
            ForEach(["logs", "all"], id: \.self) { scope in
                Button(role: .destructive) {
                    deleteScope = deleteScope == scope ? nil : scope
                    typed = ""
                } label: { Label(scope == "logs" ? "Delete food logs" : "Delete all nutrition data", systemImage: "trash") }
                if deleteScope == scope {
                    Text(scope == "logs"
                         ? "Removes the diary, water, day notes and supplement records. Keeps foods, meals, supplements and targets."
                         : "Also removes your foods, recipes, saved meals, supplements, targets and their history.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField("Type DELETE to confirm", text: $typed)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button(scope == "logs" ? "Delete food logs" : "Delete all nutrition data", role: .destructive) {
                        Task {
                            var ok = false
                            await Toaster.shared.run("Deleted") {
                                try await API.shared.post("/api/nutrition/delete", FoodDeleteDataPayload(scope: scope, confirm: "DELETE"))
                                ok = true
                            }
                            if ok {
                                deleteScope = nil
                                typed = ""
                                form = nil
                                saved = nil
                                if scope == "all" { await FoodReminders.clear() }
                            }
                        }
                    }
                    .disabled(typed != "DELETE")
                }
            }
        } header: {
            Text("Your nutrition data")
        } footer: {
            Text("Nutrition data is private to you and never shared.")
        }
    }

    private func savePrefs(_ p: FoodPreferencesPayload) {
        Task {
            await Toaster.shared.run(nil) { try await API.shared.put("/api/nutrition/preferences", p) }
            await targets.load()
        }
    }

    private func calculate(_ v: FoodTargetsForm) {
        estimating = true
        let payload = FoodEstimatePayload(
            ageYears: age.map { Int($0.rounded()) }, heightCm: height, weightKg: weight,
            sex: sex == "none" ? nil : sex,
            activity: v.activity.isEmpty ? "Training" : v.activity,
            goal: v.goal.isEmpty ? "Recomposition" : v.goal
        )
        Task {
            do {
                estimate = try await API.shared.post("/api/nutrition/targets/estimate", payload, as: FoodEstimateResponse.self)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            estimating = false
        }
    }

    private func save() {
        guard let v = form else { return }
        busy = true
        let payload = FoodTargetsPayload(
            caloriesKcal: v.caloriesKcal, proteinG: v.proteinG, carbsG: v.carbsG, fatG: v.fatG, waterMl: Int(v.waterMl.rounded()),
            caloriesMin: v.customRanges ? v.caloriesMin : nil, caloriesMax: v.customRanges ? v.caloriesMax : nil,
            proteinMinG: v.customRanges ? v.proteinMinG : nil, proteinMaxG: v.customRanges ? v.proteinMaxG : nil,
            goal: v.goal.isEmpty ? nil : v.goal, secondaryGoal: v.secondaryGoal.isEmpty ? nil : v.secondaryGoal,
            activity: v.activity.isEmpty ? nil : v.activity, source: v.fromEstimate ? "Setup" : "Manual"
        )
        Task {
            do {
                let t = try await API.shared.put("/api/nutrition/targets", payload, as: FoodTargets.self)
                form = FoodTargetsForm(t)
                saved = form
                Toaster.shared.show("Saved")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            busy = false
        }
    }

    private func export(_ path: String, name: String) {
        Task {
            do {
                let data = try await API.shared.send(API.shared.request("GET", path))
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try data.write(to: url, options: .atomic)
                shareFile = FoodShareFile(url: url)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}

/// The system share sheet for an exported file.
struct FoodActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
