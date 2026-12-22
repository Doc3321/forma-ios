import SwiftUI
import UIKit

/// The workout builder (spec §6): blocks as sections, steps as rows (drag to reorder, swipe to duplicate or delete),
/// a repeat-group sheet, dose and target editors, the drill / exercise library, live validation, "Make it 30/45/60
/// min", save with version-conflict handling, offline drafts, compile to native, share link, FIT and Apple Watch.
struct WorkoutBuilderView: View {
    var showsClose = false

    @State private var doc: WorkoutDoc
    @State private var customId: String?
    @State private var version: Int?
    @State private var draftId: String
    /// Fingerprint of what the server has (no unsaved changes when equal).
    @State private var savedFingerprint: String
    @State private var drafts = WorkoutDraftStore.shared

    @State private var validation: WorkoutValidation?
    @State private var validating = false
    @State private var validationOffline = false
    @State private var busy = false
    @State private var restored = false
    @State private var conflict = false
    @State private var editingStep: StepRef?
    @State private var repeatBlock: WorkoutDocBlock?
    @State private var libraryBlock: BlockRef?
    @State private var share: RunShareFile?
    @State private var watchStatus: String?
    @State private var editMode: EditMode = .inactive
    @State private var loadedServer = false
    @Environment(\.dismiss) private var dismiss

    struct StepRef: Identifiable { let blockId: String; let step: WorkoutDocStep; let isNew: Bool; var id: String { step.id } }
    struct BlockRef: Identifiable { let id: String }

    init(doc: WorkoutDoc? = nil, customWorkoutId: String? = nil, version: Int? = nil, showsClose: Bool = false) {
        self.showsClose = showsClose
        let start = doc ?? WorkoutDoc.blank()
        // Unsaved or queued edits for this workout win: they are newer than anything passed in.
        let store = WorkoutDraftStore.shared
        let existing = customWorkoutId.flatMap { store.draft(forWorkout: $0) }
        _doc = State(initialValue: existing?.doc ?? start)
        _customId = State(initialValue: customWorkoutId ?? existing?.customWorkoutId)
        _version = State(initialValue: existing?.baseVersion ?? version)
        _draftId = State(initialValue: existing?.id ?? clientId())
        _savedFingerprint = State(initialValue: (customWorkoutId != nil && existing == nil) ? start.fingerprint : (doc == nil ? start.fingerprint : ""))
        _restored = State(initialValue: existing != nil)
        _conflict = State(initialValue: existing?.conflict ?? false)
    }

    /// Opens a local draft (e.g. a workout saved offline that was never on the server).
    init(draft: WorkoutDraft) {
        _doc = State(initialValue: draft.doc)
        _customId = State(initialValue: draft.customWorkoutId)
        _version = State(initialValue: draft.baseVersion)
        _draftId = State(initialValue: draft.id)
        _savedFingerprint = State(initialValue: "")
        _restored = State(initialValue: true)
        _conflict = State(initialValue: draft.conflict)
    }

    private var dirty: Bool { doc.fingerprint != savedFingerprint }
    private var queued: Bool { drafts.draft(draftId)?.queued ?? false }
    private var issues: [WorkoutIssue] { validation?.issues ?? [] }
    private var hasErrors: Bool { issues.contains(where: \.isError) }

    var body: some View {
        List {
            banners
            detailsSection
            ForEach(doc.blocks) { block in blockSection(block) }
            Section {
                Menu {
                    ForEach(WorkoutDocBlock.kinds, id: \.self) { k in
                        Button(WorkoutDocBlock.kindTitle(k)) { addBlock(k) }
                    }
                } label: { Label("Add block", systemImage: "plus.rectangle.on.rectangle") }
            }
            estimateSection
            scaleSection
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .navigationTitle(doc.name.isEmpty ? String(localized: "New workout") : doc.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: doc.fingerprint) { await revalidate() }
        .task { await loadServerVersionIfNeeded() }
        .onChange(of: doc.fingerprint) { _, _ in persistDraft() }
        // Saved offline and sent while this screen stayed open: later edits belong to that saved workout.
        .onChange(of: drafts.synced[draftId]?.version) { _, _ in
            if let saved = drafts.synced[draftId] { handle(.saved(saved)) }
        }
        .sheet(item: $editingStep) { ref in
            WorkoutStepEditor(step: ref.step, sport: doc.sport) { updated in
                mutateBlock(ref.blockId) { b in
                    if let i = b.steps.firstIndex(where: { $0.id == updated.id }) { b.steps[i] = updated } else { b.steps.append(updated) }
                }
            }
        }
        .sheet(item: $repeatBlock) { block in
            WorkoutRepeatSheet(block: block) { rounds, rest in
                mutateBlock(block.id) { $0.repeats = rounds; $0.restBetweenS = rest }
            }
        }
        .sheet(item: $libraryBlock) { ref in
            WorkoutLibraryPicker(sport: doc.sport) { step in mutateBlock(ref.id) { $0.steps.append(step) } }
        }
        .runShareSheet($share)
        .coachFloatingButtonHidden()
        .alert("This workout changed elsewhere", isPresented: $conflict) {
            Button("Keep my version") { Task { await keepMine() } }
            Button("Use the saved version", role: .destructive) { Task { await useServer() } }
            Button("Decide later", role: .cancel) {}
        } message: {
            Text("It was edited on another device after you started. Keep yours (overwrites the other) or load the saved one.")
        }
    }

    // MARK: Sections

    @ViewBuilder private var banners: some View {
        if restored && dirty {
            Section {
                HStack {
                    Label(queued ? String(localized: "Saved on this iPhone. Syncs when you're online.") : String(localized: "Restored your unsaved changes."),
                          systemImage: queued ? "icloud.slash" : "clock.arrow.circlepath")
                        .font(.footnote)
                    Spacer()
                    if !queued, customId != nil {
                        Button("Discard") { Task { await useServer() } }.font(.footnote.weight(.semibold))
                    }
                }
            }
        }
        if let w = watchStatus { Section { Text(w).font(.footnote) } }
    }

    private var detailsSection: some View {
        Section("Workout") {
            TextField(String(localized: "Name"), text: $doc.name)
                .font(.headline)
                .accessibilityIdentifier("builder.name")
            Picker("Sport", selection: $doc.sport) {
                ForEach(WorkoutDoc.sports, id: \.self) { s in Label(WorkoutDoc.sportTitle(s), systemImage: WorkoutDoc.sportSymbol(s)).tag(s) }
            }
            Stepper(value: Binding(get: { Int(doc.rpeTarget ?? 0) }, set: { doc.rpeTarget = $0 == 0 ? nil : Double($0) }), in: 0...10) {
                Text(doc.rpeTarget.map { String(localized: "Target RPE \(Int($0))") } ?? String(localized: "Target RPE: not set"))
            }
            TextField(String(localized: "Notes"), text: Binding(get: { doc.notes ?? "" }, set: { doc.notes = $0.isEmpty ? nil : $0 }), axis: .vertical)
                .lineLimit(1...4)
        }
    }

    private func blockSection(_ block: WorkoutDocBlock) -> some View {
        let blockIndex = doc.blocks.firstIndex { $0.id == block.id } ?? 0
        return Section {
            ForEach(Array(block.steps.enumerated()), id: \.element.id) { stepIndex, step in
                Button { editingStep = StepRef(blockId: block.id, step: step, isNew: false) } label: {
                    stepRow(step, issues: issuesFor(block: blockIndex, step: stepIndex))
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { delete(step, in: block.id) } label: { Label("Delete", systemImage: "trash") }
                    Button { duplicate(step, in: block.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }.tint(.indigo)
                }
                .contextMenu {
                    Button { duplicate(step, in: block.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Menu("Move to") {
                        ForEach(doc.blocks.filter { $0.id != block.id }) { other in
                            Button(WorkoutDocBlock.kindTitle(other.kind)) { move(step, from: block.id, to: other.id) }
                        }
                    }
                    Button(role: .destructive) { delete(step, in: block.id) } label: { Label("Delete", systemImage: "trash") }
                }
                .accessibilityAction(named: Text("Duplicate")) { duplicate(step, in: block.id) }
                .accessibilityAction(named: Text("Delete")) { delete(step, in: block.id) }
            }
            .onMove { from, to in mutateBlock(block.id) { $0.steps.move(fromOffsets: from, toOffset: to) } }
            .onDelete { offsets in for step in offsets.compactMap({ block.steps.indices.contains($0) ? block.steps[$0] : nil }) { delete(step, in: block.id) } }

            HStack {
                Button { libraryBlock = BlockRef(id: block.id) } label: { Label("Library", systemImage: "books.vertical") }
                    .accessibilityLabel(Text("Add from library to \(WorkoutDocBlock.kindTitle(block.kind))"))
                Spacer()
                Button {
                    editingStep = StepRef(blockId: block.id, step: WorkoutDocStep(dose: WorkoutDose(timeS: 60)), isNew: true)
                } label: { Label("Custom step", systemImage: "plus") }
                .accessibilityLabel(Text("Add a custom step to \(WorkoutDocBlock.kindTitle(block.kind))"))
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
        } header: {
            HStack {
                Text(blockTitle(block))
                Spacer()
                Menu {
                    Button { repeatBlock = block } label: { Label("Repeat group…", systemImage: "repeat") }
                    Menu("Change type") {
                        ForEach(WorkoutDocBlock.kinds, id: \.self) { k in
                            Button(WorkoutDocBlock.kindTitle(k)) { mutateBlock(block.id) { $0.kind = k } }
                        }
                    }
                    if blockIndex > 0 { Button { moveBlock(block.id, by: -1) } label: { Label("Move up", systemImage: "arrow.up") } }
                    if blockIndex < doc.blocks.count - 1 { Button { moveBlock(block.id, by: 1) } label: { Label("Move down", systemImage: "arrow.down") } }
                    Button(role: .destructive) { deleteBlock(block) } label: { Label("Delete block", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle").padding(.vertical, 4) }
                .accessibilityLabel(Text("Actions for \(blockTitle(block))"))
            }
        }
    }

    private func blockTitle(_ b: WorkoutDocBlock) -> String {
        var t = WorkoutDocBlock.kindTitle(b.kind)
        if let r = b.repeats, r > 1 {
            t += " ×\(r)"
            if let rest = b.restBetweenS, rest > 0 { t += String(localized: " · rest \(WorkoutDocFormat.clock(rest))") }
        }
        return t
    }

    private func stepRow(_ s: WorkoutDocStep, issues: [WorkoutIssue]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.repeats.map { "\($0)× \(s.title)" } ?? s.title).foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(s.dose.label).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let t = s.target, !t.isEmpty { Text(t.label).font(.caption).foregroundStyle(.secondary) }
            if let r = s.recovery { Text("Recover \(r.dose.label)").font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(issues.enumerated()), id: \.offset) { _, i in
                Label(i.message, systemImage: i.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(i.isError ? Theme.urgent : CoachStyle.load)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens the step editor"))
    }

    @ViewBuilder private var estimateSection: some View {
        Section {
            if let e = validation?.estimate {
                HStack {
                    metric(e.minutes.map { "\(Int($0.rounded()))" } ?? "–", String(localized: "min"))
                    metric(e.load.map { "\(Int($0.rounded()))" } ?? "–", String(localized: "load"))
                    metric(e.impact.map(WorkoutLibraryPicker.tagTitle) ?? "–", String(localized: "impact"))
                    if let c = e.contacts, c > 0 { metric("\(c)", String(localized: "contacts")) }
                }
            }
            let general = issues.filter { issueStep($0.path ?? "") == nil }
            ForEach(Array(general.enumerated()), id: \.offset) { _, i in
                Label(i.message, systemImage: i.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(i.isError ? Theme.urgent : CoachStyle.load)
            }
            if validation?.valid == true && issues.isEmpty { Label("Looks good", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.ok).font(.footnote) }
        } header: {
            HStack(spacing: 6) {
                Text("Check")
                if validating { ProgressView().controlSize(.mini) }
            }
        } footer: {
            if validationOffline { Text("Offline: checks resume when you're back online.") }
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline.monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var scaleSection: some View {
        Section {
            HStack(spacing: 8) {
                ForEach([30, 45, 60], id: \.self) { m in
                    Button { Task { await scale(m) } } label: { Text("\(m) min").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                        .accessibilityLabel(Text("Make it \(m) minutes"))
                }
            }
            .disabled(busy || doc.stepCount == 0)
        } header: { Text("Make it") } footer: { Text("Rescales the doses and keeps the warm-up and cool-down.") }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if showsClose {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { editMode = editMode.isEditing ? .inactive : .active } label: {
                    Label(editMode.isEditing ? String(localized: "Done reordering") : String(localized: "Reorder steps"), systemImage: "arrow.up.arrow.down")
                }
                Divider()
                Button { Task { await compile(date: DateOnly.today) } } label: { Label("Add to today", systemImage: "calendar.badge.plus") }
                    .disabled(customId == nil || dirty)
                Button { Task { await compile(date: nil) } } label: { Label("Create native routine", systemImage: "square.stack.3d.down.right") }
                    .disabled(customId == nil || dirty)
                if CoachWatchScheduler.isAvailable {
                    Button { Task { watchStatus = await CoachWatchScheduler.schedule(doc, date: DateOnly.today) } } label: {
                        Label("Send to Apple Watch", systemImage: "applewatch")
                    }
                    .disabled(doc.stepCount == 0)
                }
                Button { Task { await exportFit() } } label: { Label("FIT file (Garmin)", systemImage: "square.and.arrow.up") }
                    .disabled(customId == nil || dirty)
                Button { Task { await shareLink() } } label: { Label("Share link", systemImage: "link") }
                    .disabled(customId == nil || dirty)
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel(Text("More actions"))
        }
        ToolbarItem(placement: .confirmationAction) {
            Button { Task { await save() } } label: {
                if busy { ProgressView() } else { Text("Save") }
            }
            .disabled(busy || (!dirty && customId != nil))
            .accessibilityIdentifier("builder.save")
        }
    }

    // MARK: Editing

    private func mutateBlock(_ id: String, _ change: (inout WorkoutDocBlock) -> Void) {
        guard let i = doc.blocks.firstIndex(where: { $0.id == id }) else { return }
        change(&doc.blocks[i])
    }

    private func addBlock(_ kind: String) {
        let block = WorkoutDocBlock(kind: kind)
        // Keep the cool-down last.
        if kind != "cooldown", let i = doc.blocks.lastIndex(where: { $0.kind == "cooldown" }) { doc.blocks.insert(block, at: i) } else { doc.blocks.append(block) }
    }

    private func delete(_ step: WorkoutDocStep, in blockId: String) {
        guard let index = doc.blocks.first(where: { $0.id == blockId })?.steps.firstIndex(where: { $0.id == step.id }) else { return }
        mutateBlock(blockId) { $0.steps.remove(at: index) }
        Toaster.shared.show(CoachL10n.pick("\(step.title) removed", "השלב \(step.title) הוסר"), undo: {
            mutateBlock(blockId) { b in
                if !b.steps.contains(where: { $0.id == step.id }) { b.steps.insert(step, at: min(index, b.steps.count)) }
            }
        })
    }

    private func deleteBlock(_ block: WorkoutDocBlock) {
        guard let index = doc.blocks.firstIndex(where: { $0.id == block.id }) else { return }
        doc.blocks.remove(at: index)
        guard !block.steps.isEmpty else { return }
        Toaster.shared.show(CoachL10n.pick("\(WorkoutDocBlock.kindTitle(block.kind)) block removed", "הבלוק הוסר"), undo: {
            if !doc.blocks.contains(where: { $0.id == block.id }) { doc.blocks.insert(block, at: min(index, doc.blocks.count)) }
        })
    }

    private func duplicate(_ step: WorkoutDocStep, in blockId: String) {
        mutateBlock(blockId) { b in
            let i = b.steps.firstIndex { $0.id == step.id } ?? (b.steps.count - 1)
            b.steps.insert(step.duplicated(), at: min(i + 1, b.steps.count))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func move(_ step: WorkoutDocStep, from: String, to: String) {
        mutateBlock(from) { $0.steps.removeAll { $0.id == step.id } }
        mutateBlock(to) { $0.steps.append(step) }
    }

    private func moveBlock(_ id: String, by delta: Int) {
        guard let i = doc.blocks.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard doc.blocks.indices.contains(j) else { return }
        doc.blocks.swapAt(i, j)
    }

    // MARK: Issues

    /// "blocks[1].steps[0].dose" → (1, 0).
    private func issueStep(_ path: String) -> (Int, Int)? {
        func index(after key: String) -> Int? {
            guard let r = path.range(of: key + "[") else { return nil }
            let rest = path[r.upperBound...]
            guard let end = rest.firstIndex(of: "]") else { return nil }
            return Int(rest[..<end])
        }
        guard let b = index(after: "blocks"), let s = index(after: "steps") else { return nil }
        return (b, s)
    }

    private func issuesFor(block: Int, step: Int) -> [WorkoutIssue] {
        issues.filter { i in issueStep(i.path ?? "").map { $0 == (block, step) } ?? false }
    }

    // MARK: Server

    private func revalidate() async {
        guard doc.stepCount > 0 else { validation = nil; return }
        try? await Task.sleep(for: .milliseconds(700))
        if Task.isCancelled { return }
        validating = true
        defer { validating = false }
        do {
            validation = try await CoachAPI.validate(doc)
            validationOffline = false
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            if CoachAPI.isTransient(error) { validationOffline = true }
        }
    }

    /// Opened from a card with an id but no version: fetch the saved copy (its version is needed to save).
    private func loadServerVersionIfNeeded() async {
        guard !loadedServer, let id = customId, version == nil else { return }
        loadedServer = true
        if let v = try? await CoachAPI.customWorkout(id) {
            let untouched = doc.fingerprint == savedFingerprint
            version = v.version
            if untouched && !restored { doc = v.doc }
            if !restored { savedFingerprint = v.doc.fingerprint }
        }
    }

    private func persistDraft() {
        if !dirty {
            if !(drafts.draft(draftId)?.queued ?? false) { drafts.remove(draftId) }
            return
        }
        var d = drafts.draft(draftId) ?? WorkoutDraft(id: draftId, customWorkoutId: customId, baseVersion: version, doc: doc, updatedAt: Date(),
                                                       queued: false, conflict: false, lastError: nil)
        d.doc = doc
        d.updatedAt = Date()
        d.customWorkoutId = customId
        if d.baseVersion == nil { d.baseVersion = version }
        drafts.upsert(d)
    }

    /// Why it can't be saved yet, said when Save is tapped instead of a greyed-out button.
    private var missing: String? {
        if doc.name.trimmed.isEmpty { return CoachL10n.pick("Give the workout a name to save it.", "תנו שם לאימון כדי לשמור אותו.") }
        if doc.stepCount == 0 { return CoachL10n.pick("Add at least one step to save.", "הוסיפו לפחות שלב אחד כדי לשמור.") }
        if hasErrors { return CoachL10n.pick("Fix the steps marked in red, then save.", "תקנו את השלבים שמסומנים באדום ואז שמרו.") }
        return nil
    }

    private func save() async {
        if let missing {
            Toaster.shared.show(missing, error: true)
            return
        }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        persistDraft()
        if drafts.draft(draftId) == nil {
            drafts.upsert(WorkoutDraft(id: draftId, customWorkoutId: customId, baseVersion: version, doc: doc, updatedAt: Date(), queued: true, conflict: false, lastError: nil))
        }
        handle(await drafts.sync(draftId))
    }

    private func handle(_ result: WorkoutDraftStore.SyncResult) {
        switch result {
        case .saved(let v):
            customId = v.id
            version = v.version
            if drafts.draft(draftId) != nil {
                // Edits made while saving stay as unsaved changes on top of the new version.
                savedFingerprint = v.doc.fingerprint
            } else {
                // The server may normalise the doc: show what it stored.
                savedFingerprint = v.doc.fingerprint
                doc = v.doc
                draftId = clientId()
            }
            restored = false
            Toaster.shared.show(String(localized: "Workout saved"))
            Refresh.shared.bump()
        case .offline:
            restored = true
            Toaster.shared.show(String(localized: "Saved on this iPhone. It syncs when you're back online."))
        case .conflict:
            conflict = true
        case .rejected(let message):
            Toaster.shared.show(message, error: true)
        }
    }

    private func keepMine() async {
        busy = true
        defer { busy = false }
        handle(await drafts.keepMine(draftId))
    }

    private func useServer() async {
        guard let id = customId else { drafts.remove(draftId); doc = WorkoutDoc.blank(sport: doc.sport); return }
        busy = true
        defer { busy = false }
        do {
            let v = try await CoachAPI.customWorkout(id)
            drafts.remove(draftId)
            draftId = clientId()
            doc = v.doc
            version = v.version
            savedFingerprint = v.doc.fingerprint
            restored = false
            conflict = false
        } catch { Toaster.shared.show(error.localizedDescription, error: true) }
    }

    private func scale(_ minutes: Int) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await CoachAPI.scale(doc, minutes: minutes)
            if var scaled = r.doc {
                scaled.id = doc.id
                doc = scaled
            }
            if r.estimate != nil || !r.issues.isEmpty { validation = r }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            Toaster.shared.show(CoachAPI.isTransient(error) ? String(localized: "Rescaling needs a connection.") : error.localizedDescription, error: true)
        }
    }

    private func compile(date: String?) async {
        guard let id = customId else { return }
        await Toaster.shared.run(nil) {
            let r = try await CoachAPI.compile(id, date: date)
            let names = r.routines.map(\.name).joined(separator: ", ")
            Toaster.shared.show(date == nil ? String(localized: "Created: \(names)") : String(localized: "Added to today: \(names)"))
        }
    }

    private func exportFit() async {
        guard let id = customId else { return }
        do {
            let name = (doc.name.trimmed.isEmpty ? "workout" : doc.name.trimmed) + ".fit"
            share = RunShareFile(url: try await RunFiles.download("/api/workouts/custom/\(id)/workout.fit", fileName: name))
        } catch { Toaster.shared.show(error.localizedDescription, error: true) }
    }

    private func shareLink() async {
        guard let id = customId else { return }
        do {
            let v = try await CoachAPI.setVisibility(id, "link")
            doc.visibility = "link"
            savedFingerprint = doc.fingerprint
            if let url = CoachAPI.shareURL(v.shareUrl) { share = RunShareFile(url: url) }
        } catch { Toaster.shared.show(error.localizedDescription, error: true) }
    }
}

/// Loads a saved workout, then opens the builder. Offline with a local draft: opens the draft.
struct WorkoutBuilderLoader: View {
    let id: String
    @State private var loaded: CustomWorkoutView?
    @State private var draftFallback: WorkoutDraft?
    @State private var error: String?

    var body: some View {
        Group {
            if let w = loaded {
                WorkoutBuilderView(doc: w.doc, customWorkoutId: w.id, version: w.version)
            } else if let d = draftFallback {
                WorkoutBuilderView(draft: d)
            } else if let error {
                ErrorBanner(text: error).padding()
            } else {
                ProgressView()
            }
        }
        .task {
            guard loaded == nil, draftFallback == nil else { return }
            do {
                loaded = try await CoachAPI.customWorkout(id)
            } catch {
                if let d = WorkoutDraftStore.shared.draft(forWorkout: id) { draftFallback = d } else { self.error = error.localizedDescription }
            }
        }
    }
}
