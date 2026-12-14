import Observation
import SwiftUI

// MARK: - Models (GET /api/coach/me/strength/templates, PUT /api/coach/me/sessions/{id}/template)

/// The best working set the last time an exercise was logged in this routine.
struct CoachLastSet: Decodable, Sendable, Hashable {
    var date: String?
    var weightKg: Double?
    var reps: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        let w: Double? = try? c.decodeIfPresent(Double.self, forKey: .weightKg)
        let kg: Double? = try? c.decodeIfPresent(Double.self, forKey: .kg)
        weightKg = w ?? kg
        reps = try? c.decodeIfPresent(Int.self, forKey: .reps)
    }
    enum CodingKeys: String, CodingKey { case date, weightKg, kg, reps }
}

/// One exercise of an owner routine, with the load suggestion from its history.
struct CoachExerciseHint: Decodable, Sendable, Hashable {
    var name: String
    var sets: Int
    var repsMin: Int?
    var repsMax: Int?
    var last: CoachLastSet?
    var e1rm: Double?
    var nextWeightKg: Double?
    var nextReps: Int?
    var suggestion: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        sets = (try? c.decodeIfPresent(Int.self, forKey: .sets)) ?? 0
        repsMin = try? c.decodeIfPresent(Int.self, forKey: .repsMin)
        repsMax = try? c.decodeIfPresent(Int.self, forKey: .repsMax)
        last = try? c.decodeIfPresent(CoachLastSet.self, forKey: .last)
        e1rm = try? c.decodeIfPresent(Double.self, forKey: .e1rm)
        nextWeightKg = try? c.decodeIfPresent(Double.self, forKey: .nextWeightKg)
        nextReps = try? c.decodeIfPresent(Int.self, forKey: .nextReps)
        suggestion = try? c.decodeIfPresent(String.self, forKey: .suggestion)
    }
    enum CodingKeys: String, CodingKey { case name, sets, repsMin, repsMax, last, e1rm, nextWeightKg, nextReps, suggestion }

    /// "3 × 6–8" (or "3 × 8" when the range is one number).
    var prescription: String {
        let lo = repsMin ?? 0, hi = repsMax ?? lo
        if max(lo, hi) == 0 { return sets > 0 ? "\(sets) ×" : "" }
        let reps = hi > lo && lo > 0 ? "\(lo)–\(hi)" : "\(max(lo, hi))"
        return sets > 0 ? "\(sets) × \(reps)" : reps
    }

    /// "Last 60 kg × 8 → try 62.5 kg × 6", localised from the numbers; the API's English text as a fallback.
    @MainActor var suggestionText: String? {
        if let w = last?.weightKg, w > 0, let r = last?.reps, let nw = nextWeightKg, nw > 0, let nr = nextReps {
            return CoachL10n.pick("Last \(w.clean) kg × \(r) → try \(nw.clean) kg × \(nr)",
                                  "בפעם הקודמת \(w.clean) ק״ג × \(r) ← נסה \(nw.clean) ק״ג × \(nr)")
        }
        guard let s = suggestion?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}

/// One of the owner's strength routines.
struct CoachOwnerTemplate: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var region: String?
    var sortOrder: Int?
    var minutes: Int?
    var exercises: [CoachExerciseHint]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        region = try? c.decodeIfPresent(String.self, forKey: .region)
        sortOrder = try? c.decodeIfPresent(Int.self, forKey: .sortOrder)
        minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
        exercises = (try? c.decodeIfPresent([CoachExerciseHint].self, forKey: .exercises)) ?? []
    }
    enum CodingKeys: String, CodingKey { case id, name, region, sortOrder, minutes, exercises }
}

struct CoachStrengthTemplates: Decodable, Sendable {
    var templates: [CoachOwnerTemplate]
    /// Ids of the upper-body routines, in the owner's order.
    var upper: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        templates = (try? c.decodeIfPresent([CoachOwnerTemplate].self, forKey: .templates)) ?? []
        upper = (try? c.decodeIfPresent([String].self, forKey: .upper)) ?? []
    }
    enum CodingKeys: String, CodingKey { case templates, upper }
}

struct CoachSessionTemplateBody: Encodable, Sendable { var templateId: String }
struct CoachSessionEnvelope: Decodable, Sendable { var session: CoachSessionView }

extension CoachAPI {
    static func strengthTemplates() async throws -> CoachStrengthTemplates {
        try await API.shared.get("/api/coach/me/strength/templates", as: CoachStrengthTemplates.self)
    }
    /// Links an upper-body slot to one of the owner's routines; returns the updated session.
    static func setSessionTemplate(_ sessionId: String, templateId: String) async throws -> CoachSessionView {
        try await API.shared.put("/api/coach/me/sessions/\(sessionId)/template", CoachSessionTemplateBody(templateId: templateId),
                                 as: CoachSessionEnvelope.self).session
    }
}

// MARK: - Store

/// The owner's routines, loaded once and shared by every session card (no request per card).
@MainActor @Observable
final class CoachRoutineStore {
    static let shared = CoachRoutineStore()
    private(set) var templates: [CoachOwnerTemplate] = []
    private(set) var upperIds: [String] = []
    private(set) var loaded = false
    private var inFlight: Task<Void, Never>?
    private var loadedAt: Date?

    /// Upper routines in the owner's order (the API's `upper` list; region as a fallback).
    var upper: [CoachOwnerTemplate] {
        if !upperIds.isEmpty {
            return upperIds.compactMap { id in templates.first { Self.same($0.id, id) } }
        }
        return templates.filter { $0.region == "upper" }
    }

    /// Every routine a slot can use: the upper ones first, then the rest (the API lists "WORKOUT_V1"-style names last).
    var choices: [CoachOwnerTemplate] {
        let up = upper
        return up + templates.filter { t in !up.contains { Self.same($0.id, t.id) } }
    }

    func template(_ id: String?) -> CoachOwnerTemplate? {
        guard let id else { return nil }
        return templates.first { Self.same($0.id, id) }
    }

    static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// Loads at most once a minute unless forced; concurrent callers share one request.
    func load(force: Bool = false) async {
        if !force, let at = loadedAt, Date().timeIntervalSince(at) < 60 { return }
        if let inFlight { await inFlight.value; return }
        let task = Task { @MainActor in
            if let r = try? await CoachAPI.strengthTemplates() {
                self.templates = r.templates
                self.upperIds = r.upper
                self.loadedAt = Date()
            }
            self.loaded = true
        }
        inFlight = task
        await task.value
        inFlight = nil
    }
}

// MARK: - Views

/// "Your routine" + a menu of the owner's upper routines. Picking one links the slot to it (PUT) and hands back the
/// updated session. Read-only (label only) when the slot can't be changed or there's nothing else to pick.
struct CoachRoutinePicker: View {
    let session: CoachSessionView
    var editable: Bool = true
    var onChange: (CoachSessionView) -> Void
    @State private var busy = false

    private var store: CoachRoutineStore { CoachRoutineStore.shared }

    @State private var creating = false

    var body: some View {
        let current = store.template(session.templateId)
        let options = store.choices
        let unlinked = session.isUnlinkedSlot
        VStack(alignment: .leading, spacing: 6) {
        if unlinked && editable, let slot = session.slot {
            Text(CoachL10n.pick("Create or pick your routine for this slot: every week uses it.", "צור או בחר את השגרה לאימון הזה: כל שבוע ישתמש בה."))
                .font(.caption).foregroundStyle(.secondary)
            Button {
                creating = true
            } label: {
                Label(CoachL10n.pick("Create this routine", "יצירת השגרה הזו"), systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.strength)
            .controlSize(.small)
            .sheet(isPresented: $creating, onDismiss: { Task { await store.load(force: true) } }) {
                NavigationStack {
                    TrainTemplateEditorView(template: nil, upperSlot: slot, suggestedName: "Upper \(slot)")
                }
            }
        }
        HStack(spacing: 6) {
            Label(unlinked ? CoachL10n.pick("Pick a routine", "בחירת שגרה") : CoachL10n.pick("Your routine", "השגרה שלך"),
                  systemImage: "person.crop.circle.badge.checkmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.strength)
            if editable && (unlinked ? !options.isEmpty : options.count > 1) {
                Menu {
                    ForEach(options) { t in
                        Button { pick(t) } label: {
                            if let current, CoachRoutineStore.same(current.id, t.id) {
                                Label(t.name, systemImage: "checkmark")
                            } else {
                                Text(t.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(current?.name ?? CoachL10n.pick("Choose", "בחירה")).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                }
                .disabled(busy)
                .accessibilityLabel(Text(CoachL10n.pick("Change routine", "החלפת שגרה")))
                .accessibilityValue(Text(current?.name ?? ""))
                if busy { ProgressView().controlSize(.mini) }
            } else if let current {
                Text(current.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        }
        .task { await store.load() }
    }

    private func pick(_ t: CoachOwnerTemplate) {
        if let id = session.templateId, CoachRoutineStore.same(id, t.id) { return }
        busy = true
        Task {
            await Toaster.shared.run(CoachL10n.pick("Routine updated", "השגרה עודכנה")) {
                let updated = try await CoachAPI.setSessionTemplate(session.id, templateId: t.id)
                onChange(updated)
            }
            busy = false
        }
    }
}

/// The exercises of the routine an upper slot runs, each with its sets × reps and the load suggestion.
struct CoachRoutineExercises: View {
    let templateId: String?
    var limit: Int = 8

    private var store: CoachRoutineStore { CoachRoutineStore.shared }

    var body: some View {
        if let t = store.template(templateId), !t.exercises.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(t.exercises.prefix(limit).enumerated()), id: \.offset) { _, e in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(e.name).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(e.prescription).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if let s = e.suggestionText {
                            Text(s).font(.caption2).foregroundStyle(Theme.strength)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if t.exercises.count > limit {
                    Text(CoachL10n.pick("+\(t.exercises.count - limit) more", "+\(t.exercises.count - limit) נוספים"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// "Focus this week: …" under a coach-designed leg session.
struct CoachLegFocusLine: View {
    let focus: String

    var body: some View {
        Label {
            Text(CoachL10n.pick("Focus this week: \(focus)", "הדגש השבוע: \(focus)"))
        } icon: {
            Image(systemName: "scope")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
