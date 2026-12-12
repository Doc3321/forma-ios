import SwiftUI

/// Your builder workouts (GET /api/workouts/custom): saved ones, ones waiting to sync, new from blank or a template.
/// Entry point from Train › Gym.
struct CustomWorkoutsView: View {
    @State private var list = Resource<CustomWorkoutList>("/api/workouts/custom")
    @State private var drafts = WorkoutDraftStore.shared
    @State private var newSport: String?
    @State private var pickingTemplate = false
    @State private var deleting: CustomWorkoutSummary?

    private var unsynced: [WorkoutDraft] { drafts.drafts.filter { $0.customWorkoutId == nil } }

    var body: some View {
        List {
            if drafts.offline || !drafts.queued.isEmpty {
                Section {
                    Label(String(localized: "\(drafts.queued.count) waiting to sync"), systemImage: "icloud.slash")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !unsynced.isEmpty {
                Section("On this iPhone") {
                    ForEach(unsynced) { d in
                        NavigationLink { WorkoutBuilderView(draft: d) } label: {
                            row(name: d.doc.name.isEmpty ? String(localized: "Untitled workout") : d.doc.name, sport: d.doc.sport,
                                detail: d.queued ? String(localized: "Saved offline · syncs soon") : String(localized: "Unsaved draft"))
                        }
                        .swipeActions {
                            Button(role: .destructive) { drafts.remove(d.id) } label: { Label("Discard", systemImage: "trash") }
                        }
                    }
                }
            }
            Section {
                if let e = list.error, list.value == nil { ErrorBanner(text: e) }
                ForEach(list.value?.workouts ?? []) { w in
                    NavigationLink { WorkoutBuilderLoader(id: w.id) } label: {
                        row(name: w.name, sport: w.sport, detail: detail(w))
                    }
                    .swipeActions {
                        Button(role: .destructive) { deleting = w } label: { Label("Delete", systemImage: "trash") }
                        Button { duplicate(w) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }.tint(.indigo)
                    }
                }
                if list.value?.workouts.isEmpty == true && unsynced.isEmpty {
                    EmptyState(symbol: "square.stack.3d.up", title: String(localized: "No custom workouts yet"),
                               detail: String(localized: "Build one from drills and exercises, or ask the coach to compose one."))
                }
            } header: { Text("Your workouts") }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Workout builder")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(WorkoutDoc.sports, id: \.self) { s in
                        Button { newSport = s } label: { Label(WorkoutDoc.sportTitle(s), systemImage: WorkoutDoc.sportSymbol(s)) }
                    }
                    Divider()
                    Button { pickingTemplate = true } label: { Label("From a template", systemImage: "doc.on.doc") }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel(Text("New workout"))
            }
        }
        .navigationDestination(item: $newSport) { s in WorkoutBuilderView(doc: WorkoutDoc.blank(sport: s)) }
        .sheet(isPresented: $pickingTemplate) { CustomWorkoutTemplatePicker() }
        .live(list, every: 120)
        .onAppear { drafts.kick() }
        .confirmationDialog("Delete this workout?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let w = deleting else { return }
                Task { await Toaster.shared.run(String(localized: "Workout deleted")) { try await CoachAPI.deleteCustom(w.id) } }
            }
        }
    }

    private func row(name: String, sport: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: WorkoutDoc.sportSymbol(sport))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(CoachSport.color(sport), in: .rect(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ w: CustomWorkoutSummary) -> String {
        var parts = [WorkoutDoc.sportTitle(w.sport)]
        if let m = w.estMinutes { parts.append(String(localized: "\(Int(m.rounded())) min")) }
        if w.visibility == "link" { parts.append(String(localized: "shared")) }
        if let u = w.updatedAt { parts.append(u.ago) }
        return parts.joined(separator: " · ")
    }

    private func duplicate(_ w: CustomWorkoutSummary) {
        Task { await Toaster.shared.run(String(localized: "Duplicated")) { _ = try await CoachAPI.duplicate(w.id) } }
    }
}

/// Library templates (with variants); picking one opens it in the builder as a new workout.
struct CustomWorkoutTemplatePicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var templates: [CustomWorkoutTemplate] = []
    @State private var error: String?
    @State private var loading = true
    @State private var picked: CoachDocBox?

    var body: some View {
        NavigationStack {
            List {
                if let error { ErrorBanner(text: error) }
                ForEach(templates) { t in
                    Button {
                        var doc = t.doc
                        doc.id = nil
                        picked = CoachDocBox(doc: doc)
                    } label: {
                        HStack {
                            Image(systemName: WorkoutDoc.sportSymbol(t.sport)).foregroundStyle(CoachSport.color(t.sport)).accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(t.name).foregroundStyle(.primary)
                                Text([WorkoutDoc.sportTitle(t.sport), t.minutes.map { String(localized: "\(Int($0.rounded())) min") }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .overlay { if loading { ProgressView() } }
            .navigationTitle("Templates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(item: $picked) { box in WorkoutBuilderView(doc: box.doc) }
            .task {
                do { templates = try await CoachAPI.templates() } catch { self.error = error.localizedDescription }
                loading = false
            }
        }
    }
}
