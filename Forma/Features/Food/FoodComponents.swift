import SwiftUI
import UIKit

/// Progress against a target and its flexible range. Going past the target just fills the bar:
/// no red, no warning; the band shows where "about right" is.
struct FoodRangeBar: View {
    let label: String
    let value: Double
    let target: Double
    var range: FoodRange? = nil
    let unit: String
    var color: Color = Theme.food
    var hint: String? = nil
    var big = false

    var body: some View {
        let maxValue = Swift.max(range?.max ?? target, target, 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(big ? .subheadline.weight(.medium) : .footnote.weight(.medium))
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int(value.rounded()))")
                        .font(big ? .system(size: 28, weight: .semibold).monospacedDigit() : .subheadline.weight(.semibold).monospacedDigit())
                    Text("/ \(Int(target.rounded())) \(unit)")
                        .font(big ? .subheadline : .footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    if let range {
                        Capsule().fill(Color.primary.opacity(0.10))
                            .frame(width: Swift.max(0, (range.max - range.min) / maxValue) * g.size.width)
                            .offset(x: Swift.max(0, range.min / maxValue) * g.size.width)
                    }
                    Capsule().fill(color)
                        .frame(width: Swift.max(0, Swift.min(1, value / maxValue)) * g.size.width)
                }
            }
            .frame(height: big ? 12 : 6)
            .animation(.easeOut(duration: 0.6), value: value)
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Where a number came from: own food, label data, estimate, AI, corrected.
struct FoodSourceBadge: View {
    var source: String?
    var confidence: String? = nil
    var corrected: Bool = false

    var body: some View {
        let estimate = source == "Reference" || source == "Ai" || source == "Label"
        if source != nil || corrected {
            HStack(spacing: 4) {
                if let source {
                    StatusPill(text: FoodText.sources[source] ?? source, color: source == "Ai" ? FoodColor.fat : estimate ? .secondary : Theme.food)
                }
                if let confidence, estimate { Text(FoodText.confidence[confidence] ?? confidence).font(.caption2).foregroundStyle(.secondary) }
                if corrected { Text("· Corrected").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}

/// 1–5 chips for an optional check-in. Tapping the chosen one clears it.
struct FoodScale: View {
    let label: String
    let value: Int?
    let onChange: (Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.footnote.weight(.medium))
                Spacer()
                Text("1 low · 5 high").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onChange(value == n ? nil : n)
                    } label: {
                        Text("\(n)").font(.subheadline.weight(.semibold).monospacedDigit()).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(value == n ? Color.white : Color.secondary)
                    .background(value == n ? Theme.accent : Color.secondary.opacity(0.12), in: .rect(cornerRadius: 10, style: .continuous))
                    .accessibilityAddTraits(value == n ? .isSelected : [])
                }
            }
        }
    }
}

/// Insight lines (observations, next steps, goal-check reasons) with a tone icon.
struct FoodInsightList: View {
    let items: [FoodInsight]
    var empty: String? = nil

    private struct Line: Identifiable {
        let id: Int
        let tone: String
        let text: String
    }

    private var lines: [Line] {
        var out: [Line] = []
        for (i, item) in items.enumerated() {
            if let text = FoodFmt.insight(item) { out.append(Line(id: i, tone: item.tone, text: text)) }
        }
        return out
    }

    var body: some View {
        let shown = lines
        if shown.isEmpty {
            if let empty { Text(empty).font(.subheadline).foregroundStyle(.secondary) }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(shown) { line in
                    Label {
                        Text(line.text).font(.subheadline)
                    } icon: {
                        Image(systemName: line.tone == "positive" ? "checkmark.circle.fill" : line.tone == "suggestion" ? "lightbulb.fill" : "info.circle")
                            .foregroundStyle(line.tone == "positive" ? Theme.food : line.tone == "suggestion" ? Theme.accent : Color.secondary)
                    }
                }
            }
        }
    }
}

/// Meal slot chooser.
struct FoodMealPicker: View {
    @Binding var meal: FoodMeal

    var body: some View {
        Picker("Meal", selection: $meal) {
            ForEach(FoodMeal.allCases) { m in Text(m.title).tag(m) }
        }
        .pickerStyle(.segmented)
    }
}

/// Previous / today / next day.
struct FoodDayNavigator: View {
    @Binding var date: String
    var allowFuture = true

    var body: some View {
        let isToday = date == DateOnly.today
        HStack {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                date = FoodAPI.addDays(date, -1)
            } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
            .accessibilityLabel("Previous day")
            Spacer()
            Button { date = DateOnly.today } label: {
                Text(FoodAPI.dayLabel(date)).font(.headline)
            }
            .accessibilityIdentifier("food-day")
            Spacer()
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                date = FoodAPI.addDays(date, 1)
            } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
            .disabled(!allowFuture && isToday)
            .accessibilityLabel("Next day")
        }
        .buttonStyle(.borderless)
    }
}

/// The day's doses with Taken / Skip / Snooze. Nothing is marked taken without a tap, and a dose
/// that wasn't recorded is just "not recorded", never a red miss.
struct FoodDoseRow: View {
    let dose: FoodDose
    let date: String
    var compact = false

    var body: some View {
        let recorded = dose.state == "Taken" || dose.state == "Skipped"
        let due = dose.state == "Due"
        HStack(spacing: 12) {
            Image(systemName: dose.state == "Taken" ? "checkmark" : "pills.fill")
                .font(.footnote.weight(.semibold))
                .frame(width: 34, height: 34)
                .foregroundStyle(dose.state == "Taken" ? Theme.food : due ? Theme.accent : .secondary)
                .background((dose.state == "Taken" ? Theme.food : due ? Theme.accent : Color.secondary).opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(dose.name).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if recorded, let logId = dose.logId {
                Button {
                    Task { await Toaster.shared.run("Undone") { try await API.shared.delete("/api/supplements/doses/\(logId)") } }
                } label: { Image(systemName: "arrow.uturn.backward").frame(width: 32, height: 32) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Undo")
            } else {
                HStack(spacing: 6) {
                    if !compact, let scheduleId = dose.scheduleId, due {
                        Button {
                            Task {
                                await Toaster.shared.run("Snoozed 15 min") {
                                    try await API.shared.post("/api/supplements/reminders/snooze", FoodSnoozePayload(scheduleId: scheduleId, date: date, minutes: 15))
                                }
                            }
                        } label: { Image(systemName: "clock") }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Snooze 15 min")
                    }
                    if dose.scheduleId != nil {
                        Button { record("Skipped") } label: { Image(systemName: "forward.end") }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.circle)
                            .accessibilityLabel("Skip today")
                    }
                    Button("Taken") { record("Taken") }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.food)
                        .font(.footnote.weight(.semibold))
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts: [String] = []
        let d = dose.doseText
        if !d.isEmpty { parts.append(d) }
        parts.append(FoodText.doseStates[dose.state] ?? dose.state)
        if let s = dose.snoozedUntil, let until = API.parseDate(s), until > Date() { parts.append("Snoozed until \(until.clock)") }
        return parts.joined(separator: " · ")
    }

    private func record(_ status: String) {
        if status == "Taken" { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        let payload = FoodDosePayload(scheduleId: dose.scheduleId, status: status, logId: dose.scheduleId == nil ? clientId() : nil)
        let id = dose.supplementId
        let day = date
        Task {
            await Toaster.shared.run(status == "Taken" ? "\(dose.name) taken" : "Skipped") {
                try await API.shared.put("/api/supplements/\(id)/doses/\(day)", payload)
            }
        }
    }
}

/// A tiny label/value tile used on the week review.
struct FoodTile: View {
    let label: String
    let value: String
    var unit: String? = nil
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title2.weight(.bold).monospacedDigit())
                if let unit { Text(unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
            if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
    }
}

/// A decimal text field bound to an optional number (empty = nil).
struct FoodNumberField: View {
    let title: String
    @Binding var value: Double?
    var prompt: String? = nil
    @State private var text = ""
    @State private var seeded = false
    @FocusState private var editing: Bool

    var body: some View {
        TextField(title, text: $text, prompt: prompt.map { Text($0) })
            .keyboardType(.decimalPad)
            .monospacedDigit()
            .focused($editing)
            .onAppear {
                if !seeded {
                    seeded = true
                    text = value.map { Units.trim($0, 2) } ?? ""
                }
            }
            .onChange(of: text) { _, new in
                let parsed = FoodAPI.number(new)
                if parsed != value { value = parsed }
            }
            .onChange(of: value) { _, new in
                // Changes from elsewhere (steppers, presets) show up; the user's own typing is left alone.
                if !editing, FoodAPI.number(text) != new { text = new.map { Units.trim($0, 2) } ?? "" }
            }
            .onChange(of: editing) { _, now in
                if !now, FoodAPI.number(text) != value { text = value.map { Units.trim($0, 2) } ?? "" }
            }
    }
}

/// A labelled row for forms: title leading, decimal field trailing.
struct FoodNumberRow: View {
    let title: String
    @Binding var value: Double?
    var unit: String? = nil
    var prompt: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            FoodNumberField(title: title, value: $value, prompt: prompt ?? "0")
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            if let unit { Text(unit).foregroundStyle(.secondary) }
        }
    }
}

/// A non-optional number seen as optional (empty field → 0).
func foodOptional(_ b: Binding<Double>) -> Binding<Double?> {
    Binding<Double?>(get: { b.wrappedValue }, set: { b.wrappedValue = $0 ?? 0 })
}
