import Charts
import SwiftUI

/// Week / month summary: average calories (fully logged days only) with a daily chart against the target,
/// and average macros against goals.
struct FoodSummaryView: View {
    @State private var period = "week"
    @State private var summary = Resource<FoodPeriodSummary>("/api/nutrition/summary?period=week&date=\(DateOnly.today)")

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $period) {
                    Text("Week").tag("week")
                    Text("Month").tag("month")
                }
                .pickerStyle(.segmented)
            }
            .listRowSeparator(.hidden)

            if let s = summary.value, summary.path.contains("period=\(period)") {
                content(s)
            } else if let e = summary.error {
                Section { ErrorBanner(text: e) }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .navigationTitle("Summary")
        .live(summary, every: 120)
        .onChange(of: period) { _, p in
            summary.path = "/api/nutrition/summary?period=\(p)&date=\(DateOnly.today)"
            Task { await summary.load() }
        }
    }

    @ViewBuilder
    private func content(_ s: FoodPeriodSummary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Average calories").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(s.avgCalories.rounded()))").font(.system(size: 40, weight: .bold).monospacedDigit())
                    Text("/ \(Int(s.targets.caloriesKcal.rounded())) kcal").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(note(s)).font(.footnote).foregroundStyle(.secondary)
                Chart {
                    ForEach(s.days) { d in
                        BarMark(x: .value("Day", DateOnly.parse(d.date) ?? Date(), unit: .day), y: .value("Calories", d.calories))
                            .foregroundStyle(Theme.food.gradient)
                            .cornerRadius(4)
                    }
                    RuleMark(y: .value("Target", s.targets.caloriesKcal))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: period == "month" ? 5 : 1)) { _ in
                        AxisValueLabel(format: period == "month" ? Date.FormatStyle().day() : Date.FormatStyle().weekday(.narrow))
                    }
                }
                .frame(height: 170)
                .padding(.top, 6)
            }
            .padding(.vertical, 4)
        }

        Section {
            macroRow(String(localized: "Calories"), "kcal", s.avgCalories, s.targets.caloriesKcal, FoodColor.calories)
            macroRow(String(localized: "Protein"), "g", s.avgProteinG, s.targets.proteinG, FoodColor.protein)
            macroRow(String(localized: "Carbs"), "g", s.avgCarbsG, s.targets.carbsG, FoodColor.carbs)
            macroRow(String(localized: "Fat"), "g", s.avgFatG, s.targets.fatG, FoodColor.fat)
        } header: {
            HStack {
                Text("Average per day")
                Spacer()
                Text("Avg").frame(width: 52, alignment: .trailing)
                Text("Goal").frame(width: 52, alignment: .trailing)
            }
        }
    }

    private func note(_ s: FoodPeriodSummary) -> String {
        let complete = s.completeDays ?? 0
        var text = complete >= 1
            ? "Averages use the \(complete) fully logged days only."
            : "Averages appear once 1 days are fully logged. Averages only use fully logged days, so a partly logged day never counts as low intake."
        if let p = s.partialDays, p > 0 { text += " · \(p) partly logged" }
        return text
    }

    private func macroRow(_ label: String, _ unit: String, _ value: Double, _ target: Double, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10)
            HStack(spacing: 4) {
                Text(label)
                Text("(\(unit))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Int(value.rounded()))").font(.headline.monospacedDigit()).frame(width: 52, alignment: .trailing)
            Text("\(Int(target.rounded()))").foregroundStyle(.secondary).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}
