import Charts
import SwiftUI
import UIKit

// MARK: - Metric

/// Sparkline + baseline band with the number and its delta. Numbers come only from the tool; a missing metric says
/// so and shows no number.
struct CoachMetricCardView: View {
    let card: CoachMetricCard

    private var tint: Color {
        switch card.metric {
        case "hrv": CoachStyle.hrv
        case "rhr": CoachStyle.rhr
        case "sleep": CoachStyle.sleep
        case "load": CoachStyle.load
        case "shooting_pct": Theme.hoops
        case "jump": Theme.strength
        case "weight": Theme.ok
        default: CoachStyle.accent
        }
    }

    private var points: [CoachMetricPoint] { card.series.filter { $0.value != nil } }

    var body: some View {
        CoachCardShell(tint: tint) {
            Text(card.label).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if let missing = card.missing, card.value == nil {
                Label(missing, systemImage: "questionmark.circle").font(.subheadline)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(card.value.map { $0.clean } ?? "–").font(.title.weight(.bold).monospacedDigit()).foregroundStyle(tint)
                    if let u = card.unit { Text(u).font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    if let d = card.delta {
                        Text(CoachStyle.signed(d)).font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                if let b = card.baseline {
                    Text("Usual \(b.clean)\(card.unit.map { " " + $0 } ?? "")").font(.caption).foregroundStyle(.secondary)
                }
            }
            if points.count > 1 {
                Chart {
                    if let lo = card.low, let hi = card.high, let first = points.first?.day, let last = points.last?.day {
                        RectangleMark(xStart: .value("Start", first), xEnd: .value("End", last), yStart: .value("Low", lo), yEnd: .value("High", hi))
                            .foregroundStyle(tint.opacity(0.12))
                    }
                    ForEach(points) { p in
                        LineMark(x: .value("Day", p.day, unit: .day), y: .value(card.label, p.value ?? 0))
                            .foregroundStyle(tint)
                            .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis(.hidden)
                .frame(minHeight: 70, idealHeight: 80)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel(Text("\(card.label) trend"))
                .accessibilityValue(Text(points.suffix(7).compactMap { $0.value?.clean }.joined(separator: ", ")))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Readiness

struct CoachReadinessCardView: View {
    let card: CoachReadinessCard

    var body: some View {
        let tint = CoachStyle.band(card.band)
        CoachCardShell(tint: tint) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(tint.opacity(0.18), lineWidth: 8)
                    Circle().trim(from: 0, to: CGFloat(card.score ?? 0) / 100)
                        .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text(card.score.map { "\(Int($0.rounded()))" } ?? "–").font(.title3.weight(.bold).monospacedDigit())
                }
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Readiness · \(CoachStyle.bandName(card.band))").font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                    ForEach(Array(card.drivers.prefix(2).enumerated()), id: \.offset) { _, d in
                        Text(d.text).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Readiness \(card.score.map { "\(Int($0.rounded()))" } ?? String(localized: "no score")), \(CoachStyle.bandName(card.band)). \(card.drivers.prefix(2).map(\.text).joined(separator: ". "))"))
    }
}

// MARK: - Safety

/// Red, fixed text, can't be dismissed (engine-generated, §3.3).
struct CoachSafetyCardView: View {
    let card: CoachSafetyCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(card.title, systemImage: card.kind == "medication" ? "pills.fill" : "cross.case.fill")
                .font(.headline).foregroundStyle(.white)
            Text(card.text).font(.subheadline).foregroundStyle(.white)
            if let until = card.until, until > Date() {
                Text("Training changes are paused until \(until.formatted(.dateTime.weekday(.abbreviated).hour().minute())).")
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.urgent, in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Memory chip

/// "I'll remember: prefers morning sessions" + Undo.
struct CoachMemoryChipView: View {
    let memory: CoachMemory
    @State private var undone = false
    @State private var busy = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: undone ? "brain" : "brain.head.profile").accessibilityHidden(true)
            Group {
                if undone {
                    Text("Forgotten")
                } else {
                    Text("I'll remember: \(memory.title)\(memory.valueText.isEmpty ? "" : " – " + memory.valueText)")
                }
            }
            .font(.footnote)
            .lineLimit(3)
            Spacer(minLength: 4)
            if !undone {
                Button("Undo") {
                    busy = true
                    Task {
                        await Toaster.shared.run(nil) { try await CoachAPI.deleteMemory(memory.id); undone = true }
                        busy = false
                    }
                }
                .font(.footnote.weight(.semibold))
                .disabled(busy)
                .accessibilityLabel(Text("Undo: forget \(memory.title)"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .foregroundStyle(undone ? Color.secondary : CoachStyle.accent)
        .background(CoachStyle.accent.opacity(0.1), in: .capsule)
    }
}

// MARK: - Check-in

/// Inline sliders (sleep, soreness, stress, mood 1–5), pain areas (0–10) and a note.
struct CoachCheckinCardView: View {
    let date: String
    @State private var sleep = 3.0
    @State private var soreness = 2.0
    @State private var stress = 2.0
    @State private var mood = 3.0
    @State private var pain: [CoachPainEntry] = []
    @State private var note = ""
    @State private var gates: [CoachCheck]?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        CoachCardShell {
            Text("Check-in · \(CoachStyle.day(date))").font(.headline)
            if let gates {
                Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ok).font(.subheadline.weight(.semibold))
                ForEach(Array(gates.enumerated()), id: \.offset) { _, g in CoachCheckRow(check: g) }
            } else {
                slider(String(localized: "Sleep"), $sleep, low: String(localized: "poor"), high: String(localized: "great"))
                slider(String(localized: "Soreness"), $soreness, low: String(localized: "none"), high: String(localized: "very sore"))
                slider(String(localized: "Stress"), $stress, low: String(localized: "calm"), high: String(localized: "high"))
                slider(String(localized: "Mood"), $mood, low: String(localized: "low"), high: String(localized: "great"))
                ForEach($pain, id: \.area) { $p in
                    HStack {
                        Text(CoachPainAreas.title(p.area)).font(.subheadline)
                        Spacer()
                        Stepper(value: $p.score, in: 0...10) { Text("\(p.score)/10").font(.subheadline.monospacedDigit()) }
                            .fixedSize()
                            .accessibilityLabel(Text("\(CoachPainAreas.title(p.area)) pain"))
                            .accessibilityValue(Text("\(p.score) of 10"))
                        Button { pain.removeAll { $0.area == p.area } } label: { Image(systemName: "minus.circle") }
                            .accessibilityLabel(Text("Remove \(CoachPainAreas.title(p.area))"))
                    }
                }
                Menu {
                    ForEach(CoachPainAreas.all.filter { a in !pain.contains { $0.area == a } }, id: \.self) { a in
                        Button(CoachPainAreas.title(a)) { pain.append(CoachPainEntry(area: a, score: 3)) }
                    }
                } label: { Label("Add pain or niggle", systemImage: "plus.circle") }
                .font(.subheadline)
                TextField(String(localized: "Note (optional)"), text: $note, axis: .vertical).lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
                Button { submit() } label: { Text("Save check-in").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                    .disabled(busy)
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, low: String, high: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(Int(value.wrappedValue))/5").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: 1...5, step: 1) { Text(title) } minimumValueLabel: { Text(low).font(.caption2) } maximumValueLabel: { Text(high).font(.caption2) }
                .accessibilityValue(Text("\(Int(value.wrappedValue)) of 5"))
        }
    }

    private func submit() {
        busy = true
        error = nil
        let body = CoachCheckinBody(sleep: Int(sleep), soreness: Int(soreness), stress: Int(stress), mood: Int(mood),
                                    pain: pain.isEmpty ? nil : pain, note: note.trimmed.isEmpty ? nil : note.trimmed)
        Task {
            do {
                gates = try await CoachAPI.checkin(date: date, body).gates
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - RPE

/// "How hard was it?" 1–10 after a session.
struct CoachRpePromptView: View {
    let activity: CoachRpeActivity
    @State private var picked: Int?
    @State private var load: Double?
    @State private var busy = false
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        CoachCardShell {
            Text("How hard was \(activity.title ?? String(localized: "it"))?").font(.headline)
            if let picked {
                Label(load.map { String(localized: "Logged RPE \(picked) · load \(Int($0.rounded()))") } ?? String(localized: "Logged RPE \(picked)"),
                      systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ok)
            } else {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(1...10, id: \.self) { n in
                        Button { submit(n) } label: {
                            Text("\(n)").font(.headline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 40)
                                .background(color(n).opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(color(n))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("RPE \(n), \(Self.word(n))"))
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                HStack { Text("Very easy"); Spacer(); Text("Max effort") }.font(.caption2).foregroundStyle(.secondary)
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
            }
        }
        .disabled(busy)
    }

    private func color(_ n: Int) -> Color { n <= 3 ? Theme.ok : n <= 6 ? CoachStyle.hrv : n <= 8 ? CoachStyle.load : Theme.urgent }

    static func word(_ n: Int) -> String {
        switch n {
        case 1...2: String(localized: "very easy")
        case 3...4: String(localized: "easy")
        case 5...6: String(localized: "moderate")
        case 7...8: String(localized: "hard")
        case 9: String(localized: "very hard")
        default: String(localized: "max effort")
        }
    }

    private func submit(_ n: Int) {
        busy = true
        error = nil
        Task {
            do {
                let r = try await CoachAPI.rpe(CoachRpeBody(kind: activity.kind, id: activity.id, rpe: n, note: nil))
                picked = n
                load = r.load
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
