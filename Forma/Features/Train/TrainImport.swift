import SwiftUI
import UIKit

// MARK: - Export

/// What to export as a TRAINING_V1 code.
struct TrainExportTarget: Identifiable, Hashable {
    let title: String
    let path: String
    var id: String { path }
}

/// Shows a routine set or schedule as a training code to copy or share (web: components/training/export-sheet.tsx).
struct TrainExportSheet: View {
    let target: TrainExportTarget
    @Environment(\.dismiss) private var dismiss
    @State private var code: String?
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Group {
                if let code {
                    ScrollView {
                        Text(code)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .background(Color(.secondarySystemBackground))
                    .coachFloatingButtonHidden()
                    .safeAreaInset(edge: .bottom) {
                        GlassEffectContainer(spacing: 10) {
                            HStack(spacing: 10) {
                                Button {
                                    UIPasteboard.general.string = code
                                    copied = true
                                    TrainHaptics.success()
                                } label: {
                                    Label(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .tint(Theme.strength)
                                .controlSize(.large)
                                ShareLink(item: code) { Label("Share", systemImage: "square.and.arrow.up") }
                                    .buttonStyle(.glass)
                                    .controlSize(.large)
                            }
                            .padding()
                        }
                    }
                } else if let error {
                    ContentUnavailableView("Couldn't export", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            let data = try await API.shared.send(API.shared.request("GET", target.path))
            if let object = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes]),
               let text = String(data: pretty, encoding: .utf8) {
                code = text
            } else {
                code = String(data: data, encoding: .utf8) ?? ""
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Import

private struct TrainExerciseChoice: Encodable {
    let exerciseId: String?
    let create: Bool?
}

private struct TrainDrillChoice: Encodable {
    let create: Bool
}

private struct TrainImportBody: Encodable {
    let document: JSONValue
    let include: [Int]?
    let schedule: Bool
    let startDate: String?
    let folder: String?
    let exercises: [String: TrainExerciseChoice]
    let drills: [String: TrainDrillChoice]
    let timeZone: String
}

/// Paste a training plan (TRAINING_V1 code) and import its routines and schedule (web: /train/import).
/// The server checks everything first (dry run); nothing is saved until you tap Import.
struct TrainImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var schedule = true
    @State private var startDate = Date()
    @State private var folder = ""
    @State private var excluded: Set<Int> = []
    @State private var preview: TrainImportResult?
    @State private var parseError: String?
    @State private var serverError: String?
    @State private var checking = false
    @State private var importing = false
    @State private var done: TrainImportResult?

    var body: some View {
        List {
            if let done {
                successSection(done)
            } else {
                Section {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Paste a training code (TRAINING_V1 JSON) from FORMA, a coach or an assistant.")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }
                        TextEditor(text: $text)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(minHeight: 160)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    HStack {
                        Button {
                            if let s = UIPasteboard.general.string { text = s }
                        } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                        .buttonStyle(.glass)
                        Spacer()
                        if !text.isEmpty {
                            Button("Clear", role: .destructive) { text = ""; preview = nil; excluded = [] }.buttonStyle(.borderless)
                        }
                    }
                } footer: {
                    Text("Nothing is executed: the code is read as data and checked by FORMA before anything is saved.")
                }

                if let parseError { Section { ErrorBanner(text: parseError) } }
                if let serverError { Section { ErrorBanner(text: serverError) } }

                if let preview {
                    previewSections(preview)
                } else if checking {
                    Section { ProgressView("Checking…").frame(maxWidth: .infinity) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Import training")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if done == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { Task { await run(dryRun: false) } }
                        .disabled(preview == nil || importing || checking || (preview?.workouts ?? []).allSatisfy { excluded.contains($0.index) })
                }
            }
        }
        .task(id: "\(text.hashValue)-\(schedule)-\(DateOnly.string(startDate))-\(folder)-\(excluded.sorted())") {
            try? await Task.sleep(for: .milliseconds(450))
            if Task.isCancelled { return }
            await run(dryRun: true)
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func previewSections(_ r: TrainImportResult) -> some View {
        Section {
            if let name = r.name { Text(name).font(.headline) }
            ForEach(r.workouts ?? []) { w in
                Toggle(isOn: Binding(get: { !excluded.contains(w.index) }, set: { on in
                    if on { excluded.remove(w.index) } else { excluded.insert(w.index) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.name)
                        Text(targetText(w)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.strength)
            }
        } header: { Text("Workouts") }

        Section("Options") {
            Toggle("Also put it on my schedule", isOn: $schedule)
            if schedule {
                DatePicker("Start date", selection: $startDate, displayedComponents: .date)
            }
            TextField("Folder for the routines (optional)", text: $folder)
        }

        if let new = r.newExercises, !new.isEmpty {
            Section {
                ForEach(new, id: \.self) { Label($0, systemImage: "plus.circle") }
            } header: { Text("New exercises") } footer: { Text("These are added to your library as custom exercises.") }
        }
        if let unresolved = r.unresolved, !unresolved.isEmpty {
            Section {
                ForEach(unresolved, id: \.self) { Label($0, systemImage: "questionmark.circle") }
            } header: { Text("Exercises to create") } footer: { Text("Not in the library: each becomes a custom exercise.") }
        }
        let drills = (r.unresolvedDrills ?? []) + (r.newDrills ?? [])
        if !drills.isEmpty {
            Section("New basketball drills") {
                ForEach(Array(Set(drills)).sorted(), id: \.self) { Label($0, systemImage: "basketball") }
            }
        }
        if let conflicts = r.conflicts, !conflicts.isEmpty, schedule {
            Section {
                ForEach(conflicts, id: \.self) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(c.weekday): \((c.incoming ?? []).joined(separator: ", "))").font(.subheadline.weight(.semibold))
                        Text("Already planned: \((c.existing ?? []).map(\.name).joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Clashes with your plan") } footer: { Text("Both stay on the calendar; skip or move one later.") }
        }
        if let warnings = r.warnings, !warnings.isEmpty {
            Section("Notes") {
                ForEach(warnings, id: \.self) { w in
                    Label(w.message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.waiting)
                }
            }
        }
        if r.alreadyScheduled == true {
            Section { Label("This plan is already on your schedule.", systemImage: "info.circle") }
        }
    }

    @ViewBuilder
    private func successSection(_ r: TrainImportResult) -> some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Theme.ok)
                Text("Imported").font(.title2.weight(.bold))
                Text(r.name ?? "").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        Section {
            ForEach(r.workouts ?? []) { w in
                Label(w.name, systemImage: w.target == "rest" ? "moon.zzz" : (w.target == "hoops" || w.target == "practice" ? "basketball" : "dumbbell"))
            }
        }
        Section {
            if let id = r.scheduleId {
                NavigationLink { TrainScheduleEditorLoader(id: id) } label: { Label("Open the schedule", systemImage: "calendar") }
            }
            NavigationLink { TrainCalendarView() } label: { Label("Calendar", systemImage: "calendar.badge.clock") }
            Button("Done") { dismiss() }
        }
    }

    private func targetText(_ w: TrainImportedWorkout) -> String {
        var parts: [String] = []
        switch w.target {
        case "hoops": parts.append(String(localized: "Hoops workout"))
        case "practice": parts.append(String(localized: "Practice"))
        case "rest": parts.append(String(localized: "Rest day"))
        default: parts.append(String(localized: "Routine"))
        }
        if let t = w.type { parts.append(t) }
        if w.reused == true { parts.append(String(localized: "already in your routines")) }
        if w.nameTaken == true && w.reused != true { parts.append(String(localized: "name in use — saved as a copy")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Parsing and requests

    /// The JSON part of a paste: a ```json fence, the whole text, or the outermost {...} inside chat text.
    static func extractJSON(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fenceStart = t.range(of: "```") {
            let afterFence = t[fenceStart.upperBound...]
            if let newline = afterFence.firstIndex(of: "\n"), let fenceEnd = afterFence[newline...].range(of: "```") {
                let body = afterFence[newline..<fenceEnd.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if body.hasPrefix("{") || body.hasPrefix("[") { return body }
            }
        }
        if t.hasPrefix("{") || t.hasPrefix("[") { return t }
        if let start = t.firstIndex(of: "{"), let end = t.lastIndex(of: "}"), start < end { return String(t[start...end]) }
        return nil
    }

    static func parse(_ raw: String) -> (JSONValue?, String?) {
        guard !raw.trimmed.isEmpty else { return (nil, nil) }
        guard raw.count <= 200_000 else { return (nil, String(localized: "That's too long to import (the limit is 200k characters).")) }
        guard var json = extractJSON(raw) else {
            return (nil, String(localized: "Couldn't find a training code. Paste the TRAINING_V1 JSON (plain-text formats can be imported on the web)."))
        }
        // Chat apps and phone keyboards curl quotes.
        json = json.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "‘", with: "'").replacingOccurrences(of: "’", with: "'")
        do {
            let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
            guard case .object = value else { return (nil, String(localized: "A training code is a JSON object.")) }
            return (value, nil)
        } catch {
            return (nil, String(localized: "This isn't valid JSON."))
        }
    }

    private func run(dryRun: Bool, attempt: Int = 0) async {
        let (doc, error) = Self.parse(text)
        parseError = error
        guard let doc else {
            if dryRun { preview = nil; serverError = nil }
            return
        }
        // Names the library doesn't know become custom exercises / drills of the user's own.
        var exercises: [String: TrainExerciseChoice] = [:]
        for name in preview?.unresolved ?? [] { exercises[name] = TrainExerciseChoice(exerciseId: nil, create: true) }
        var drills: [String: TrainDrillChoice] = [:]
        for name in preview?.unresolvedDrills ?? [] { drills[name] = TrainDrillChoice(create: true) }
        let all = (preview?.workouts ?? []).map(\.index)
        let include = excluded.isEmpty || all.isEmpty ? nil : all.filter { !excluded.contains($0) }
        let body = TrainImportBody(document: doc, include: include, schedule: schedule, startDate: schedule ? DateOnly.string(startDate) : nil,
                                   folder: folder.trimmed.isEmpty ? nil : String(folder.trimmed.prefix(60)),
                                   exercises: exercises, drills: drills, timeZone: TimeZone.current.identifier)
        if dryRun { checking = true } else { importing = true }
        defer { checking = false; importing = false }
        do {
            let result = try await API.shared.post("/api/training/import" + (dryRun ? "?dryRun=true" : ""), body, as: TrainImportResult.self)
            serverError = nil
            if dryRun {
                // Ask again once with the unresolved names mapped, so the preview reflects what Import will do.
                let needsMapping = (result.unresolved ?? []).contains { exercises[$0] == nil } || (result.unresolvedDrills ?? []).contains { drills[$0] == nil }
                preview = result
                if needsMapping && attempt == 0 { await run(dryRun: true, attempt: 1) }
            } else {
                TrainHaptics.success()
                Refresh.shared.bump()
                done = result
            }
        } catch let e as APIError {
            serverError = e.fields.isEmpty ? e.message : e.fields.flatMap { pair in pair.value.map { "\(pair.key): \($0)" } }.joined(separator: "\n")
            if dryRun { preview = nil }
            TrainHaptics.error()
        } catch {
            serverError = error.localizedDescription
        }
    }
}
