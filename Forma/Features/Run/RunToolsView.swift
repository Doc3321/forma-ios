import SwiftUI

/// Pace tools (web: app/(app)/run/tools/page.tsx): pace / time / distance calculator and training zones from a
/// race result (VDOT, computed on device).
struct RunToolsView: View {
    @State private var tool = "calc"
    @State private var solve = "pace"
    @State private var distance = "10"
    @State private var time = "50:00"
    @State private var pace = "5:00"
    @State private var raceKey = "5K"
    @State private var raceTime = "25:00"

    var body: some View {
        Form {
            Section {
                Picker("Tool", selection: $tool) {
                    Text("Pace calculator").tag("calc")
                    Text("Your training zones").tag("zones")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if tool == "calc" { calculator } else { zones }
        }
        .navigationTitle("Pace tools")
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: calculator

    @ViewBuilder private var calculator: some View {
        let result = calcResult()
        Section {
            VStack(spacing: 6) {
                Text("Result").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                if let r = result {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(r.value).font(.system(size: 48, weight: .bold).monospacedDigit()).foregroundStyle(Theme.run)
                        if !r.unit.isEmpty { Text(r.unit).font(.headline).foregroundStyle(.secondary) }
                    }
                    if let e = r.extra { Text(e).font(.footnote.monospacedDigit()).foregroundStyle(.secondary) }
                } else {
                    Text("Fill in the other two fields.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        }
        Section("Solve for") {
            Picker("Solve for", selection: $solve) {
                Text("Pace").tag("pace")
                Text("Time").tag("time")
                Text("Distance").tag("distance")
            }
            .pickerStyle(.segmented)
        }
        Section {
            row(key: "distance", label: "Distance", text: $distance, prompt: "10", unit: RunFmt.distUnit, keyboard: .decimalPad)
            row(key: "time", label: "Time", text: $time, prompt: "h:mm:ss", unit: "", keyboard: .numbersAndPunctuation)
            row(key: "pace", label: "Pace", text: $pace, prompt: "m:ss", unit: RunFmt.paceUnit, keyboard: .numbersAndPunctuation)
        } footer: {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RunVdot.raceDistances, id: \.key) { r in
                        Button(r.key) { distance = Units.trim(RunFmt.toUnit(r.km), 2) }
                            .buttonStyle(.glass)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func row(key: String, label: String, text: Binding<String>, prompt: String, unit: String, keyboard: UIKeyboardType) -> some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading)
            if solve == key {
                Spacer()
                Text("Result").foregroundStyle(.secondary)
            } else {
                TextField(prompt, text: text).keyboardType(keyboard).multilineTextAlignment(.trailing).font(.body.monospacedDigit())
            }
            Text(unit).font(.footnote).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
        }
    }

    private func calcResult() -> (value: String, unit: String, extra: String?)? {
        let distKm = (RunFmt.number(distance) ?? 0) > 0 ? RunFmt.fromUnit(RunFmt.number(distance) ?? 0) : nil
        let timeSec = RunFmt.parseDuration(time).map(Double.init)
        let pacePerKm = RunFmt.parseDuration(pace).map { Double($0) / RunFmt.splitKm }
        switch solve {
        case "pace":
            guard let d = distKm, let t = timeSec else { return nil }
            let p = t / d
            return (RunFmt.pace(p), RunFmt.paceUnit, "\(RunFmt.speed(secondsPerKm: p)) \(RunFmt.speedUnit)")
        case "time":
            guard let d = distKm, let p = pacePerKm else { return nil }
            return (Durations.clock((d * p).rounded()), "", "\(RunFmt.speed(secondsPerKm: p)) \(RunFmt.speedUnit)")
        default:
            guard let t = timeSec, let p = pacePerKm, p > 0 else { return nil }
            return (RunFmt.dist(t / p, 2), RunFmt.distUnit, nil)
        }
    }

    // MARK: zones

    @ViewBuilder private var zones: some View {
        let km = RunVdot.raceDistances.first(where: { $0.key == raceKey })?.km ?? 5
        let sec = RunFmt.parseDuration(raceTime).map(Double.init)
        let vdot: Double? = sec.flatMap { s in s >= km * 120 && s <= km * 1200 ? RunVdot.fromPerformance(km: km, seconds: s) : nil }
        Section {
            Picker("Distance", selection: $raceKey) {
                ForEach(RunVdot.raceDistances, id: \.key) { r in Text(r.key).tag(r.key) }
            }
            LabeledContent("Time") {
                TextField("h:mm:ss", text: $raceTime).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).font(.body.monospacedDigit())
            }
        } footer: {
            Text("Enter a recent race result (an all-out effort) to see the paces your plan uses.")
        }
        if let v = vdot {
            Section {
                RunZonesList(rows: RunVdot.zones(v), showHints: true)
            } header: {
                HStack {
                    Text("Your pace zones")
                    Spacer()
                    Text("VDOT \(Units.trim(v, 1))")
                }
            } footer: {
                Text("A single number for your current running fitness (Jack Daniels). Every target pace comes from it.")
            }
            Section("Equivalent race times") {
                ForEach(RunVdot.raceDistances, id: \.key) { r in
                    let s = RunVdot.predict(vdot: v, km: r.km)
                    LabeledContent(r.key) {
                        Text("\(Durations.clock(s)) · \(RunFmt.pace(s / r.km))\(RunFmt.paceUnit)").font(.body.monospacedDigit())
                    }
                }
            }
        }
        Section {
        } footer: {
            Text("Most running should be easy. Hard sessions only work when easy days are truly easy — roughly 80% easy, 20% hard.")
        }
    }
}
