import SwiftUI

/// Manual run log and edit (web: app/(app)/run/log/page.tsx).
struct RunLogView: View {
    let editing: RunActivity?
    var presetSessionId: String? = nil

    private struct SplitRow: Identifiable {
        let id = UUID()
        var distance: String
        var duration: String
        var hr: String
        var elevation: Double?
    }

    @Environment(\.dismiss) private var dismiss
    @State private var plan = Resource<RunPlan?>("/api/coach/plans/active")
    @State private var distance = ""
    @State private var duration = ""
    @State private var type = "Easy"
    @State private var startedAt = Date()
    @State private var effort: Int?
    @State private var avgHr = ""
    @State private var maxHr = ""
    @State private var cadence = ""
    @State private var elevation = ""
    @State private var notes = ""
    @State private var gearId: String?
    @State private var splits: [SplitRow] = []
    @State private var showDetails = false
    /// nil = automatic: link to today's planned session if there is one, until the user decides.
    @State private var linkChoice: Bool?
    @State private var error: String?
    @State private var busy = false
    @State private var loaded = false

    init(editing: RunActivity?, presetSessionId: String? = nil) {
        self.editing = editing
        self.presetSessionId = presetSessionId
    }

    private var todaysSession: RunSession? {
        (plan.value ?? nil)?.allSessions.first(where: { $0.date == DateOnly.today && $0.status == "Planned" })
    }

    private var plannedSessionId: String? {
        switch linkChoice {
        case .some(true): return presetSessionId ?? editing?.plannedSessionId ?? todaysSession?.id
        case .some(false): return nil
        case .none: return presetSessionId ?? (editing != nil ? editing?.plannedSessionId : todaysSession?.id)
        }
    }

    private var distanceKm: Double? { RunFmt.number(distance).map { RunFmt.fromUnit($0) } }
    private var durationSeconds: Int? { RunFmt.parseDuration(duration) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Distance (\(RunFmt.distUnit))").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0.00", text: $distance)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .foregroundStyle(Theme.run)
                    }
                    Divider().padding(.horizontal, 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Time").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0:30:00", text: $duration)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                    }
                }
                .padding(.vertical, 4)
                LabeledContent("Pace") {
                    Text(livePace + " " + RunFmt.paceUnit).font(.body.weight(.semibold).monospacedDigit())
                }
            }

            Section {
                Picker("Run type", selection: $type) {
                    ForEach(RunCopy.types, id: \.self) { t in Text(RunCopy.typeName(t)).tag(t) }
                }
                DatePicker("Date", selection: $startedAt, in: ...Date().addingTimeInterval(3600))
                RunGearPicker(gearId: $gearId)
                if (plan.value ?? nil) != nil, plannedSessionId != nil || todaysSession != nil {
                    Toggle("Count towards today's planned session", isOn: Binding(get: { plannedSessionId != nil }, set: { linkChoice = $0 }))
                }
            }

            Section("How did it feel?") {
                RunEffortPicker(value: $effort).padding(.vertical, 4)
            }

            Section {
                DisclosureGroup("More details", isExpanded: $showDetails) {
                    numberRow("Avg heart rate", $avgHr)
                    numberRow("Max heart rate", $maxHr)
                    numberRow("Cadence (spm)", $cadence)
                    numberRow("Elevation gain (m)", $elevation)
                }
            }

            if showDetails {
                Section("Splits (\(RunFmt.distUnit))") {
                    ForEach($splits) { $s in
                        HStack(spacing: 8) {
                            TextField("1", text: $s.distance).keyboardType(.decimalPad)
                            TextField("5:00", text: $s.duration).keyboardType(.numbersAndPunctuation)
                            TextField("♥", text: $s.hr).keyboardType(.numberPad)
                        }
                        .font(.body.monospacedDigit())
                        .textFieldStyle(.roundedBorder)
                    }
                    .onDelete { splits.remove(atOffsets: $0) }
                    Button { splits.append(SplitRow(distance: "1", duration: "", hr: "", elevation: nil)) } label: {
                        Label("Add split", systemImage: "plus")
                    }
                }
            }

            Section("Notes") {
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
            }

            if let error { Section { ErrorBanner(text: error) } }

            Section {
                Button { Task { await save() } } label: {
                    Text("Save").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent).tint(Theme.run)
                .disabled(busy)
            }
            .listRowBackground(Color.clear)
        }
        .navigationTitle(editing == nil ? "Log run" : "Edit run")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }.disabled(busy)
            }
        }
        .task {
            await plan.load()
        }
        .onAppear(perform: fill)
    }

    private var livePace: String {
        guard let d = distanceKm, d > 0, let s = durationSeconds else { return "–:––" }
        return RunFmt.pace(Double(s) / d)
    }

    private func numberRow(_ label: String, _ text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("–", text: text).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
        }
    }

    private func fill() {
        guard !loaded else { return }
        loaded = true
        guard let r = editing else { return }
        let trim: (Double) -> String = { Units.trim(RunFmt.toUnit($0), 2) }
        distance = trim(r.distanceKm)
        duration = Durations.clock(r.durationSeconds)
        type = r.type
        startedAt = r.startedAt
        effort = r.perceivedEffort
        avgHr = r.avgHeartRate.map(String.init) ?? ""
        maxHr = r.maxHeartRate.map(String.init) ?? ""
        cadence = r.cadenceSpm.map(String.init) ?? ""
        elevation = r.elevationGainM.map { Units.trim($0, 1) } ?? ""
        notes = r.notes ?? ""
        gearId = r.gearId
        splits = r.splitList.map {
            SplitRow(distance: trim($0.distanceKm), duration: Durations.clock($0.durationSeconds), hr: $0.avgHeartRate.map(String.init) ?? "", elevation: $0.elevationGainM)
        }
        showDetails = (r.avgHeartRate ?? 0) > 0 || !r.splitList.isEmpty
    }

    private func int(_ s: String) -> Int? { RunFmt.number(s).map { Int($0.rounded()) } }

    private func save() async {
        error = nil
        guard let km = distanceKm, km > 0 else { error = "Enter a distance."; return }
        guard let secs = durationSeconds else { error = "Enter a time like 45:00 or 1:05:30."; return }
        let splitPayload: [RunSplitPayload] = splits.compactMap { s in
            guard let d = RunFmt.number(s.distance), d > 0, let t = RunFmt.parseDuration(s.duration) else { return nil }
            return RunSplitPayload(distanceKm: RunFmt.fromUnit(d), durationSeconds: t, avgHeartRate: int(s.hr), elevationGainM: s.elevation)
        }
        let payload = RunSavePayload(
            id: editing?.id, startedAt: startedAt, type: type, distanceKm: km, durationSeconds: secs,
            avgHeartRate: int(avgHr), maxHeartRate: int(maxHr), cadenceSpm: int(cadence),
            elevationGainM: RunFmt.number(elevation), perceivedEffort: effort,
            notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(2000)),
            plannedSessionId: plannedSessionId, splits: splitPayload.isEmpty ? nil : splitPayload, track: nil, gearId: gearId)
        busy = true
        defer { busy = false }
        do {
            if let id = editing?.id {
                try await API.shared.put("/api/runs/\(id)", payload)
            } else {
                try await API.shared.post("/api/runs/", payload)
                await HealthSync.shared.saveWorkout(.running, start: startedAt, end: startedAt.addingTimeInterval(Double(secs)), distanceMeters: km * 1000)
            }
            Toaster.shared.show("Run saved")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Refresh.shared.bump()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
