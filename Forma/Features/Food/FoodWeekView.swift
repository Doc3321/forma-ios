import Charts
import SwiftUI
import UIKit

/// Weekly review: fully / partly / not logged days (never averaged as zero), averages against ranges,
/// training, weight, waist, recovery, observations and next steps — plus the four-week goal check.
struct FoodWeekView: View {
    @State private var anchor = DateOnly.today

    var body: some View {
        FoodWeekBody(anchor: $anchor)
            .id(anchor)
            .navigationTitle("Weekly review")
    }
}

private struct FoodWeekBody: View {
    @Binding var anchor: String
    @State private var week: Resource<FoodWeekReview>
    @State private var review = Resource<FoodGoalReview>("/api/nutrition/review?tz=\(FoodAPI.tz)")
    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var dismissed = false
    @State private var busy = false

    init(anchor: Binding<String>) {
        _anchor = anchor
        _week = State(initialValue: Resource("/api/nutrition/week?date=\(anchor.wrappedValue)&tz=\(FoodAPI.tz)"))
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button { anchor = FoodAPI.addDays(anchor, -7) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                        .accessibilityLabel("Previous week")
                    Spacer()
                    Text(week.value.map { "\(FoodAPI.short($0.from)) – \(FoodAPI.short($0.to))" } ?? " ").font(.headline)
                    Spacer()
                    Button { anchor = FoodAPI.addDays(anchor, 7) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                        .disabled(week.value.map { $0.to >= DateOnly.today } ?? true)
                        .accessibilityLabel("Next week")
                }
                .buttonStyle(.borderless)
            }
            if let w = week.value {
                weekSections(w)
            } else if let e = week.error {
                Section { ErrorBanner(text: e) }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            if let r = review.value, let t = targets.value {
                goalCheck(r, targets: t)
            }
        }
        .live(every: 120) {
            await week.load()
            await review.load()
            await targets.load()
        }
    }

    @ViewBuilder
    private func weekSections(_ w: FoodWeekReview) -> some View {
        let view = FoodModeView(w.targets)
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(w.completeDays + w.partialDays) of 7 days logged").font(.headline)
                Text("\(w.completeDays) fully logged · \(w.partialDays) partly logged · \(w.emptyDays) not logged")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                HStack(spacing: 6) {
                    ForEach(w.days) { d in
                        VStack(spacing: 6) {
                            Text(DateOnly.parse(d.date).map { $0.formatted(.dateTime.weekday(.narrow)) } ?? "").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            ZStack {
                                Circle().strokeBorder(d.state == "NotLogged" ? Color.secondary.opacity(0.3) : Theme.food, lineWidth: 2)
                                    .background(Circle().fill(d.state == "Complete" ? Theme.food : d.state == "Partial" ? Theme.food.opacity(0.2) : .clear))
                                if d.state == "Complete" { Image(systemName: "checkmark").font(.caption.weight(.heavy)).foregroundStyle(.white) }
                            }
                            .frame(width: 34, height: 34)
                            Circle().fill(d.sessions > 0 ? Theme.accent : .clear).frame(width: 6, height: 6)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(DateOnly.parse(d.date).map { $0.formatted(.dateTime.weekday(.wide)) } ?? d.date): \(FoodText.dayStates[d.state] ?? d.state)")
                    }
                }
                if w.days.contains(where: { $0.proteinG > 0 }) {
                    Chart(w.days) { d in
                        BarMark(x: .value("Day", DateOnly.parse(d.date) ?? Date(), unit: .day), y: .value("Protein", d.proteinG))
                            .foregroundStyle(FoodColor.protein.gradient)
                            .cornerRadius(4)
                        RuleMark(y: .value("Target", w.targets.proteinG))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(.secondary)
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .frame(height: 120)
                    .accessibilityLabel("Protein per day")
                }
            }
            .padding(.vertical, 4)
        }

        Section("Average") {
            if let a = w.averages {
                VStack(alignment: .leading, spacing: 14) {
                    FoodRangeBar(label: String(localized: "Protein"), value: a.proteinG, target: w.targets.proteinG, range: w.targets.proteinRange, unit: "g",
                                 color: FoodColor.protein, hint: FoodFmt.rangeHint(a.proteinG, w.targets.proteinRange, unit: "g", withGap: false), big: true)
                    if view.showCalories {
                        FoodRangeBar(label: String(localized: "Calories"), value: a.calories, target: w.targets.caloriesKcal, range: w.targets.caloriesRange, unit: "kcal",
                                     color: FoodColor.calories, hint: FoodFmt.rangeHint(a.calories, w.targets.caloriesRange, unit: "kcal", withGap: false))
                    }
                    if view.showMacros {
                        HStack(spacing: 14) {
                            FoodRangeBar(label: String(localized: "Carbs"), value: a.carbsG, target: w.targets.carbsG, unit: "g", color: FoodColor.carbs)
                            FoodRangeBar(label: String(localized: "Fat"), value: a.fatG, target: w.targets.fatG, unit: "g", color: FoodColor.fat)
                        }
                    }
                    Text("Averages use the \(a.days) fully logged days only.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                Text("Averages appear once 3 days are fully logged. Averages only use fully logged days, so a partly logged day never counts as low intake.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }

        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                FoodTile(label: String(localized: "Training"), value: "\(w.training.sessions)",
                         caption: "\(w.training.legDays) leg days · \(w.training.restDays) rest days")
                FoodTile(label: String(localized: "Weight"), value: w.weight?.current.map { Units.trim(Units.fromKg($0), 1) } ?? "–",
                         unit: w.weight?.current != nil ? Units.weightUnit : nil,
                         caption: w.weight?.change.map { "\(signed(Units.fromKg($0))) vs last week" })
                FoodTile(label: String(localized: "Waist"), value: w.waist?.current.map { Units.trim($0, 1) } ?? "–",
                         unit: w.waist?.current != nil ? "cm" : nil,
                         caption: w.waist?.change.map { "\(signed($0)) vs last week" })
                FoodTile(label: String(localized: "Recovery"),
                         value: w.recovery.samples > 0 && w.recovery.energy != nil ? "\(Units.trim(w.recovery.energy ?? 0, 1))/5" : "–",
                         caption: recoveryCaption(w.recovery))
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }

        Section("What stands out") {
            FoodInsightList(items: w.observations, empty: String(localized: "Nothing to note this week."))
                .padding(.vertical, 4)
            if !w.nextSteps.isEmpty {
                Text("Next steps").font(.subheadline.weight(.semibold))
                FoodInsightList(items: w.nextSteps).padding(.vertical, 4)
            }
        }
    }

    private func signed(_ v: Double) -> String {
        "\(v > 0 ? "+" : v < 0 ? "−" : "")\(String(format: "%.1f", abs(v)))"
    }

    private func recoveryCaption(_ r: FoodRecovery) -> String? {
        guard r.samples > 0 else { return nil }
        let parts = [
            r.recovery.map { "Recovery \(Units.trim($0, 1))/5" },
            r.hunger.map { "Hunger \(Units.trim($0, 1))/5" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The four-week check. It proposes; only the user's tap changes targets.
    @ViewBuilder
    private func goalCheck(_ r: FoodGoalReview, targets t: FoodTargets) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(FoodText.reviewStatus[r.status] ?? r.status).font(.headline)
                FoodInsightList(items: r.reasons)
                if !r.missing.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Needs").font(.footnote.weight(.medium))
                        ForEach(Array(r.missing.enumerated()), id: \.offset) { _, m in
                            Text("• " + FoodFmt.fill(FoodText.reviewMissing[m.code] ?? m.code, m.values)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if let p = r.proposal, !dismissed {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(FoodFmt.fill("Suggestion: {kcal} kcal ({change}) — protein stays {protein} g, carbs {carbs} g.",
                                          ["kcal": .number(p.caloriesKcal), "change": .number(p.change), "protein": .number(p.proteinG), "carbs": .number(p.carbsG)],
                                          signed: ["change"]))
                            .font(.subheadline)
                        HStack {
                            Button("Use these targets") { apply(p, review: r, targets: t) }
                                .buttonStyle(.glassProminent)
                                .tint(Theme.food)
                                .disabled(busy)
                            Button("Keep my targets") { dismissed = true }
                                .buttonStyle(.glass)
                        }
                    }
                    .padding(12)
                    .background(Color.secondary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
                }
                if r.reasons.isEmpty && r.missing.isEmpty {
                    Text(FoodText.insights["no_change_needed"] ?? "").font(.subheadline).foregroundStyle(.secondary)
                }
                Text("Weight alone can't tell fat from muscle — waist and strength help. A suggestion from your trends, not medical advice. Nothing changes unless you save it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Goal check · last \(Int((Double(r.windowDays) / 7).rounded())) weeks")
        }
    }

    private func apply(_ p: FoodProposal, review r: FoodGoalReview, targets t: FoodTargets) {
        busy = true
        let payload = FoodTargetsPayload(
            caloriesKcal: p.caloriesKcal, proteinG: p.proteinG, carbsG: p.carbsG, fatG: p.fatG, waterMl: Int(t.waterMl.rounded()),
            caloriesMin: p.caloriesMin, caloriesMax: p.caloriesMax, proteinMinG: t.proteinMinG, proteinMaxG: t.proteinMaxG,
            source: "Review", reason: r.reasons.first?.code
        )
        Task {
            await Toaster.shared.run("Targets updated") { try await API.shared.put("/api/nutrition/targets", payload) }
            busy = false
        }
    }
}
