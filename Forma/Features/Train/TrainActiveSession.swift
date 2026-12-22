import AudioToolbox
import Foundation
import HealthKit
import Observation
import UserNotifications

// MARK: - Outbox

/// One logger mutation waiting to reach the server. Every workout mutation the API exposes is idempotent
/// (client-generated ids, PUT upserts), so the queue replays requests in order after reconnecting.
struct TrainQueuedRequest: Codable, Sendable, Identifiable {
    let id: String
    let method: String
    let path: String
    var body: Data?
    /// Coalescing key: while a request with the same key waits, a newer edit just replaces its body.
    let key: String?
    let workoutId: String?
}

/// Ordered, persistent queue for the live workout. Requests reach the server one at a time in the order they
/// were made (typing "100" must never let a stale "10" win), survive app restarts, and retry while offline.
@MainActor @Observable
final class TrainOutbox {
    static let shared = TrainOutbox()

    private(set) var items: [TrainQueuedRequest] = []
    private(set) var offline = false
    private var inFlight: String?
    private var flushing = false
    private var retryTask: Task<Void, Never>?

    private static var fileURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("forma-train-outbox.json")
    }

    init() {
        if let url = Self.fileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([TrainQueuedRequest].self, from: data) {
            items = saved
        }
        if !items.isEmpty { kick() }
    }

    func hasPending(for workoutId: String) -> Bool { items.contains { $0.workoutId == workoutId } }

    func isDiscarding(_ workoutId: String) -> Bool {
        items.contains { $0.method == "DELETE" && $0.path == "/api/workouts/\(workoutId)" }
    }

    func enqueue(_ method: String, _ path: String, _ body: (any Encodable)? = nil, key: String? = nil, workoutId: String?) {
        let data: Data? = body.flatMap { try? API.encoder.encode(AnyEncodable($0)) }
        if let key, let i = items.firstIndex(where: { $0.key == key && $0.id != inFlight }) {
            items[i].body = data
        } else {
            items.append(TrainQueuedRequest(id: clientId(), method: method, path: path, body: data, key: key, workoutId: workoutId))
        }
        persist()
        kick()
    }

    /// Drops a waiting request (e.g. a set's pending upsert when the set is deleted).
    func drop(key: String) {
        items.removeAll { $0.key == key && $0.id != inFlight }
        persist()
    }

    /// Drops everything waiting for a workout (it is being discarded).
    func purge(workoutId: String) {
        items.removeAll { $0.workoutId == workoutId && $0.id != inFlight }
        persist()
    }

    func kick() {
        guard !flushing, !items.isEmpty else { return }
        flushing = true
        Task { await self.flush() }
    }

    /// Sends everything it can; returns how many requests are still waiting (0 = all on the server).
    func drain() async -> Int {
        var waited = 0
        while flushing && waited < 300 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        if !items.isEmpty && !flushing {
            flushing = true
            await flush()
        }
        return items.count
    }

    private func flush() async {
        defer { flushing = false; inFlight = nil }
        while let item = items.first {
            inFlight = item.id
            var request = API.shared.request(item.method, item.path)
            if let body = item.body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = body
            }
            do {
                try await API.shared.send(request)
                offline = false
                remove(item.id)
            } catch let e as APIError {
                if e.status == 401 || e.status == 0 || e.status == 408 || e.status == 429 || e.status >= 500 {
                    offline = e.status != 401
                    scheduleRetry()
                    return
                }
                // A permanent rejection (validation, not found) must not block the rest of the session.
                remove(item.id)
            } catch {
                offline = true
                scheduleRetry()
                return
            }
        }
    }

    private func remove(_ id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if Task.isCancelled { return }
            self?.kick()
        }
    }

    private func persist() {
        guard let url = Self.fileURL else { return }
        if items.isEmpty { try? FileManager.default.removeItem(at: url); return }
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - Request bodies

private struct TrainUpsertSetBody: Encodable {
    let workoutExerciseId: String
    let setNumber: Int
    let type: String
    let reps: Int
    let weightKg: Double
    let durationSeconds: Int?
    let rpe: Double?
    let rir: Int?
    let isCompleted: Bool
}

private struct TrainAddEntryBody: Encodable {
    let id: String
    let exerciseId: String
    let position: Int
    let supersetGroup: String?
    let restSeconds: Int?
    // Sent so a removed exercise that is put back returns as it was.
    var notes: String?
    var targetRepsMin: Int?
    var targetRepsMax: Int?
    var targetWeightKg: Double?
    var targetDurationSeconds: Int?
    var slotKey: String?
}

private struct TrainUpdateEntryBody: Encodable {
    let exerciseId: String
    let position: Int
    let supersetGroup: String?
    let restSeconds: Int?
    let notes: String?
}

private struct TrainRenameBody: Encodable {
    let name: String
    let notes: String?
}

private struct TrainCompleteBody: Encodable {
    let notes: String?
    /// Sets done on this device: the server refuses the finish (409 unsynced_sets) if any haven't reached it yet.
    var completedSetIds: [String]? = nil
}

enum TrainFinishOutcome {
    case done(workoutId: String, prs: [TrainNewPr])
    case offline
    case failed(String)
}

// MARK: - Active session

/// The live workout. The local copy is the source of truth while logging: every change is applied here first,
/// mirrored to a draft file (so a crash, kill or dead zone loses nothing) and queued for the server.
@MainActor @Observable
final class TrainActiveSession {
    static let shared = TrainActiveSession()
    static let defaultRest = 120

    private(set) var workout: TrainWorkout?
    /// Set when a workout is finished, so the logger can turn into its recap without a flash of "no workout".
    var justFinished: TrainFinished?
    private(set) var contexts: [String: TrainEntryContext] = [:]
    private(set) var contextLoaded = false
    private(set) var previous: [String: TrainPreviousSession] = [:]
    private(set) var prefs: TrainPreferences?
    private var contextSignature = ""

    // Rest timer
    private(set) var restEndsAt: Date?
    private(set) var restTotal = 0
    private(set) var restLabel: String?
    private var restTask: Task<Void, Never>?
    var restSound: Bool {
        get { UserDefaults.standard.object(forKey: "train.restSound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "train.restSound") }
    }

    let outbox = TrainOutbox.shared

    private static var draftURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("forma-train-active.json")
    }

    init() {
        if let url = Self.draftURL, let data = try? Data(contentsOf: url),
           let draft = try? JSONDecoder().decode(TrainWorkout.self, from: data) {
            workout = draft
        }
    }

    // MARK: Loading

    /// Reconciles with the server's active workout. Offline, the local draft stays.
    func refreshActive() async {
        do {
            let server = try await API.shared.get("/api/workouts/active", as: TrainWorkout?.self)
            if let server {
                if outbox.isDiscarding(server.id) { return }
                if workout?.id != server.id { adopt(server) }
            } else if let local = workout, !Config.demo {
                // Finished or discarded elsewhere (another device or the web app).
                outbox.purge(workoutId: local.id)
                clearLocal()
            }
        } catch {
            // Offline or server down: keep the draft.
        }
    }

    func adopt(_ w: TrainWorkout) {
        workout = w
        justFinished = nil
        contexts = [:]
        contextLoaded = false
        contextSignature = ""
        saveDraft()
    }

    var exerciseSignature: String {
        (workout?.exercises ?? []).map { "\($0.id):\($0.exerciseId)" }.joined(separator: ",")
    }

    /// Preferences, "last time" per exercise and the slot context (suggestions). Re-run when exercises change.
    func loadSupport() async {
        guard let w = workout else { return }
        if prefs == nil { prefs = try? await API.shared.get("/api/users/me/training-preferences", as: TrainPreferences.self) }
        let signature = exerciseSignature
        guard signature != contextSignature else { return }
        let ids = Array(Set(w.exercises.map(\.exerciseId))).sorted()
        if !ids.isEmpty,
           let prev = try? await API.shared.get("/api/exercises/previous?ids=\(ids.joined(separator: ","))", as: [String: TrainPreviousSession].self) {
            previous.merge(prev) { _, new in new }
        }
        guard !w.exercises.isEmpty else { contextSignature = signature; return }
        // Asked before a replaced or added exercise reached the server, it would answer for the old one.
        if outbox.hasPending(for: w.id) { _ = await outbox.drain() }
        if let list = try? await API.shared.get("/api/workouts/\(w.id)/context", as: [TrainEntryContext].self) {
            contexts = Dictionary(list.map { ($0.entryId, $0) }, uniquingKeysWith: { a, _ in a })
            contextLoaded = true
            // Entries still waiting in the queue aren't on the server yet: ask again once they are.
            if !outbox.hasPending(for: w.id) { contextSignature = signature }
        }
    }

    // MARK: Derived

    struct Totals { var done = 0; var total = 0; var volume = 0.0 }

    /// Counts work the way the API does: completed, non-warm-up sets.
    var totals: Totals {
        var t = Totals()
        for entry in workout?.exercises ?? [] {
            for set in entry.sets {
                t.total += 1
                guard set.isCompleted else { continue }
                t.done += 1
                if set.type != "Warmup" { t.volume += set.weightKg * Double(set.reps) }
            }
        }
        return t
    }

    /// "Last time" for an exercise: its last session in this routine slot; an exercise added ad hoc uses its
    /// last session anywhere.
    func previousSets(for entry: TrainWorkoutExercise) -> [TrainWorkoutSet] {
        if let ctx = context(for: entry) { return ctx.last?.sets ?? [] }
        if entry.slotKey != nil { return [] }
        return previous[entry.exerciseId]?.sets ?? []
    }

    /// Just after a replace the loaded history is still the old exercise's: its weights must not show up or be logged.
    func context(for entry: TrainWorkoutExercise) -> TrainEntryContext? {
        guard let ctx = contexts[entry.id], ctx.exerciseId == entry.exerciseId else { return nil }
        return ctx
    }

    func entry(_ id: String) -> TrainWorkoutExercise? { workout?.exercises.first { $0.id == id } }

    var shouldAskReadiness: Bool {
        guard let w = workout, prefs?.askReadiness == true, w.readiness == nil, totals.done == 0 else { return false }
        return !UserDefaults.standard.bool(forKey: "train.readinessSkip.\(w.id)")
    }

    // MARK: Draft

    private func commit(_ w: TrainWorkout) {
        workout = w
        saveDraft()
    }

    private func saveDraft() {
        guard let url = Self.draftURL else { return }
        guard let w = workout else { try? FileManager.default.removeItem(at: url); return }
        if let data = try? JSONEncoder().encode(w) { try? data.write(to: url, options: .atomic) }
    }

    private func clearLocal() {
        workout = nil
        contexts = [:]
        contextLoaded = false
        contextSignature = ""
        stopRest()
        saveDraft()
    }

    // MARK: Sync helpers

    private func syncSet(_ set: TrainWorkoutSet, entryId: String) {
        guard let wid = workout?.id else { return }
        let body = TrainUpsertSetBody(workoutExerciseId: entryId, setNumber: set.setNumber, type: set.type, reps: set.reps,
                                      weightKg: set.weightKg, durationSeconds: set.durationSeconds, rpe: set.rpe, rir: set.rir,
                                      isCompleted: set.isCompleted)
        outbox.enqueue("PUT", "/api/workouts/\(wid)/sets/\(set.id)", body, key: "set:\(set.id)", workoutId: wid)
    }

    private func syncEntry(_ e: TrainWorkoutExercise) {
        guard let wid = workout?.id else { return }
        let body = TrainUpdateEntryBody(exerciseId: e.exerciseId, position: e.position, supersetGroup: e.supersetGroup,
                                        restSeconds: e.restSeconds, notes: e.notes)
        outbox.enqueue("PUT", "/api/workouts/\(wid)/exercises/\(e.id)", body, key: "entry:\(e.id)", workoutId: wid)
    }

    private func deleteSetRemote(_ setId: String) {
        guard let wid = workout?.id else { return }
        outbox.drop(key: "set:\(setId)")
        outbox.enqueue("DELETE", "/api/workouts/\(wid)/sets/\(setId)", nil, workoutId: wid)
    }

    // MARK: Sets

    func patchSet(entryId: String, setId: String, _ change: (inout TrainWorkoutSet) -> Void) {
        guard var w = workout, let ei = w.exercises.firstIndex(where: { $0.id == entryId }),
              let si = w.exercises[ei].sets.firstIndex(where: { $0.id == setId }) else { return }
        change(&w.exercises[ei].sets[si])
        let set = w.exercises[ei].sets[si]
        commit(w)
        syncSet(set, entryId: entryId)
    }

    /// Renumbers sets 1..n and syncs those whose number changed (plus any listed).
    private func setSets(entryId: String, _ sets: [TrainWorkoutSet], alwaysSync: Set<String> = []) {
        guard var w = workout, let ei = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        let before = Dictionary(w.exercises[ei].sets.map { ($0.id, $0.setNumber) }, uniquingKeysWith: { a, _ in a })
        var numbered = sets
        for i in numbered.indices { numbered[i].setNumber = i + 1 }
        w.exercises[ei].sets = numbered
        commit(w)
        for s in numbered where before[s.id] != s.setNumber || alwaysSync.contains(s.id) { syncSet(s, entryId: entryId) }
    }

    /// Ticks or unticks a set. Empty cells take last time's numbers (or the routine's target). false = nothing to log.
    @discardableResult
    func toggleSet(entryId: String, setId: String) -> Bool {
        guard let entry = entry(entryId), let index = entry.sets.firstIndex(where: { $0.id == setId }) else { return false }
        let set = entry.sets[index]
        if set.isCompleted {
            patchSet(entryId: entryId, setId: setId) { $0.isCompleted = false; $0.completedAt = nil }
            TrainHaptics.tap()
            return true
        }
        let prevSets = previousSets(for: entry)
        let prev = index < prevSets.count ? prevSets[index] : nil
        let weight = Self.firstPositive(set.weightKg, prev?.weightKg, entry.targetWeightKg)
        let reps = Int(Self.firstPositive(Double(set.reps), prev.map { Double($0.reps) }, entry.targetRepsMin.map { Double($0) }))
        let durationValue = Self.firstPositive(set.durationSeconds.map { Double($0) }, prev?.durationSeconds.map { Double($0) },
                                               entry.targetDurationSeconds.map { Double($0) })
        let duration: Int? = durationValue > 0 ? Int(durationValue) : nil
        let valid = entry.trackingKind == "Duration" ? (duration ?? 0) > 0 : reps > 0
        guard valid else { TrainHaptics.error(); return false }
        patchSet(entryId: entryId, setId: setId) {
            $0.weightKg = weight
            $0.reps = reps
            $0.durationSeconds = duration
            $0.isCompleted = true
            $0.completedAt = TrainDates.iso(Date())
        }
        TrainHaptics.success()
        startRestAfter(entryId: entryId, setId: setId)
        return true
    }

    private static func firstPositive(_ values: Double?...) -> Double {
        for v in values { if let v, v > 0 { return v } }
        return 0
    }

    func copyPrevious(entryId: String, setId: String) {
        guard let entry = entry(entryId), let index = entry.sets.firstIndex(where: { $0.id == setId }) else { return }
        let prevSets = previousSets(for: entry)
        guard index < prevSets.count else { return }
        let prev = prevSets[index]
        patchSet(entryId: entryId, setId: setId) {
            $0.weightKg = prev.weightKg
            $0.reps = prev.reps
            $0.durationSeconds = prev.durationSeconds
        }
        TrainHaptics.tick()
    }

    func addSet(entryId: String) {
        guard var w = workout, let ei = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        let set = TrainWorkoutSet.blank(w.exercises[ei].sets.count + 1, like: w.exercises[ei].sets.last)
        w.exercises[ei].sets.append(set)
        commit(w)
        syncSet(set, entryId: entryId)
        TrainHaptics.tap()
    }

    func removeSet(entryId: String, setId: String) {
        guard let entry = entry(entryId), let index = entry.sets.firstIndex(where: { $0.id == setId }) else { return }
        let removed = entry.sets[index]
        deleteSetRemote(setId)
        setSets(entryId: entryId, entry.sets.filter { $0.id != setId })
        TrainHaptics.warning()
        Toaster.shared.show(CoachL10n.pick("Set deleted", "הסט נמחק"), undo: { [weak self] in
            guard let self, var sets = self.entry(entryId)?.sets, !sets.contains(where: { $0.id == setId }) else { return }
            sets.insert(removed, at: min(index, sets.count))
            self.setSets(entryId: entryId, sets, alwaysSync: [setId])
        })
    }

    /// Replaces unticked warm-ups with a generated ramp (weights in kg), placed before the work sets.
    func addWarmups(entryId: String, steps: [(kg: Double, reps: Int)]) {
        guard let entry = entry(entryId) else { return }
        let warmups = steps.map { step -> TrainWorkoutSet in
            var s = TrainWorkoutSet.blank(0)
            s.type = "Warmup"
            s.weightKg = (step.kg * 1000).rounded() / 1000
            s.reps = step.reps
            return s
        }
        let kept = entry.sets.filter { !($0.type == "Warmup" && !$0.isCompleted) }
        for s in entry.sets where !kept.contains(where: { $0.id == s.id }) { deleteSetRemote(s.id) }
        setSets(entryId: entryId, warmups + kept, alwaysSync: Set(warmups.map(\.id)))
    }

    func applySuggestion(entryId: String, weightKg: Double, reps: Int) {
        for set in entry(entryId)?.sets ?? [] where !set.isCompleted && set.type == "Working" {
            patchSet(entryId: entryId, setId: set.id) { $0.weightKg = weightKg; $0.reps = reps }
        }
        TrainHaptics.success()
    }

    // MARK: Exercises

    /// Adds exercises with their usual number of sets and rest (from a routine that has them). Returns the first new entry's id.
    @discardableResult
    func addExercises(_ exercises: [TrainExercise], usual: [String: TrainTemplateExercise] = [:]) -> String? {
        guard var w = workout else { return nil }
        let start = w.exercises.count
        let entries = exercises.enumerated().map { i, ex in
            let known = usual[ex.id]
            return TrainWorkoutExercise(id: clientId(), exerciseId: ex.id, exerciseName: ex.name, muscleGroup: ex.muscleGroup,
                                        equipment: ex.equipment, position: start + i, supersetGroup: nil, restSeconds: known?.restSeconds ?? Self.defaultRest,
                                        notes: nil, sets: (1...max(1, known?.targetSets ?? 3)).map { TrainWorkoutSet.blank($0) }, tracking: ex.trackingKind,
                                        targetRepsMin: known?.targetRepsMin, targetRepsMax: known?.targetRepsMax, targetWeightKg: nil,
                                        targetDurationSeconds: nil, slotKey: nil)
        }
        w.exercises.append(contentsOf: entries)
        commit(w)
        for e in entries { sendEntry(e) }
        TrainHaptics.thud()
        return entries.first?.id
    }

    /// Adds an entry with its sets to the server's copy (a new one, or a removed one put back).
    private func sendEntry(_ e: TrainWorkoutExercise) {
        guard let wid = workout?.id else { return }
        outbox.enqueue("POST", "/api/workouts/\(wid)/exercises",
                       TrainAddEntryBody(id: e.id, exerciseId: e.exerciseId, position: e.position, supersetGroup: e.supersetGroup, restSeconds: e.restSeconds,
                                         notes: e.notes, targetRepsMin: e.targetRepsMin, targetRepsMax: e.targetRepsMax, targetWeightKg: e.targetWeightKg,
                                         targetDurationSeconds: e.targetDurationSeconds, slotKey: e.slotKey),
                       workoutId: wid)
        for s in e.sets { syncSet(s, entryId: e.id) }
    }

    func replaceExercise(entryId: String, with ex: TrainExercise) {
        guard var w = workout, let ei = w.exercises.firstIndex(where: { $0.id == entryId }), w.exercises[ei].exerciseId != ex.id else { return }
        let before = w.exercises[ei]
        w.exercises[ei].exerciseId = ex.id
        w.exercises[ei].exerciseName = ex.name
        w.exercises[ei].muscleGroup = ex.muscleGroup
        w.exercises[ei].equipment = ex.equipment
        w.exercises[ei].tracking = ex.trackingKind
        // The weight to aim for was the old exercise's.
        w.exercises[ei].targetWeightKg = nil
        for si in w.exercises[ei].sets.indices {
            w.exercises[ei].sets[si].type = "Working"
            w.exercises[ei].sets[si].weightKg = 0
            w.exercises[ei].sets[si].reps = 0
            w.exercises[ei].sets[si].durationSeconds = nil
            w.exercises[ei].sets[si].rpe = nil
            w.exercises[ei].sets[si].isCompleted = false
            w.exercises[ei].sets[si].completedAt = nil
        }
        let updated = w.exercises[ei]
        commit(w)
        syncEntry(updated)
        for s in updated.sets { syncSet(s, entryId: entryId) }
        Toaster.shared.show(CoachL10n.pick("Replaced with \(ex.name)", "התרגיל הוחלף ל־\(ex.name)"), undo: { [weak self] in self?.restoreReplaced(before) })
    }

    private func restoreReplaced(_ before: TrainWorkoutExercise) {
        guard var w = workout, let i = w.exercises.firstIndex(where: { $0.id == before.id }) else { return }
        // Sets added after the swap go; the ones it cleared come back.
        for s in w.exercises[i].sets where !before.sets.contains(where: { $0.id == s.id }) { deleteSetRemote(s.id) }
        var back = before
        back.position = w.exercises[i].position
        back.supersetGroup = w.exercises[i].supersetGroup
        w.exercises[i] = back
        commit(w)
        syncEntry(back)
        for s in back.sets { syncSet(s, entryId: back.id) }
    }

    /// Numbers entries 0..n in list order; returns the ids whose number changed. All of them must reach the server,
    /// or after a removal its order drifts from the one on screen.
    static func renumber(_ list: inout [TrainWorkoutExercise]) -> [String] {
        var moved: [String] = []
        for k in list.indices where list[k].position != k {
            list[k].position = k
            moved.append(list[k].id)
        }
        return moved
    }

    private func commitOrder(_ w: TrainWorkout, except skip: String? = nil) {
        var w = w
        let moved = Set(Self.renumber(&w.exercises))
        commit(w)
        for e in w.exercises where moved.contains(e.id) && e.id != skip { syncEntry(e) }
    }

    func moveExercise(entryId: String, by delta: Int) {
        guard var w = workout, let i = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        let j = i + delta
        guard j >= 0, j < w.exercises.count else { return }
        w.exercises.swapAt(i, j)
        commitOrder(w)
    }

    func toggleSuperset(entryId: String) {
        guard var w = workout else { return }
        for k in w.exercises.indices { w.exercises[k].position = k }
        guard let i = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        var changed: [Int] = []
        if let group = w.exercises[i].supersetGroup {
            w.exercises[i].supersetGroup = nil
            changed.append(i)
            // A group of one isn't a superset any more.
            let remaining = w.exercises.indices.filter { w.exercises[$0].supersetGroup == group }
            if remaining.count == 1, let lone = remaining.first {
                w.exercises[lone].supersetGroup = nil
                changed.append(lone)
            }
        } else {
            guard i + 1 < w.exercises.count else { return }
            let used = Set(w.exercises.compactMap(\.supersetGroup))
            let letter = w.exercises[i + 1].supersetGroup
                ?? "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) }.first { !used.contains($0) } ?? "A"
            w.exercises[i].supersetGroup = letter
            w.exercises[i + 1].supersetGroup = letter
            changed.append(contentsOf: [i, i + 1])
        }
        let entries = changed.map { w.exercises[$0] }
        commit(w)
        for e in entries { syncEntry(e) }
    }

    func removeExercise(entryId: String) {
        guard var w = workout, let index = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        let removed = w.exercises.remove(at: index)
        outbox.enqueue("DELETE", "/api/workouts/\(w.id)/exercises/\(entryId)", nil, workoutId: w.id)
        commitOrder(w)
        TrainHaptics.warning()
        Toaster.shared.show(CoachL10n.pick("\(removed.exerciseName) removed", "התרגיל \(removed.exerciseName) הוסר"),
                            undo: { [weak self] in self?.putBack(removed, at: index) })
    }

    private func putBack(_ entry: TrainWorkoutExercise, at index: Int) {
        guard var w = workout, !w.exercises.contains(where: { $0.id == entry.id }) else { return }
        let place = min(index, w.exercises.count)
        var back = entry
        back.position = place
        w.exercises.insert(back, at: place)
        sendEntry(back)
        commitOrder(w, except: back.id)
    }

    func setNotes(entryId: String, _ notes: String) {
        let value = notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(1000))
        patchEntry(entryId: entryId) { $0.notes = value }
    }

    func setRest(entryId: String, seconds: Int) {
        patchEntry(entryId: entryId) { $0.restSeconds = seconds }
    }

    private func patchEntry(entryId: String, _ change: (inout TrainWorkoutExercise) -> Void) {
        guard var w = workout, let ei = w.exercises.firstIndex(where: { $0.id == entryId }) else { return }
        change(&w.exercises[ei])
        let updated = w.exercises[ei]
        commit(w)
        syncEntry(updated)
    }

    // MARK: Workout

    func rename(_ name: String) {
        guard var w = workout else { return }
        let trimmed = String(name.trimmed.prefix(120))
        guard !trimmed.isEmpty, trimmed != w.name else { return }
        w.name = trimmed
        commit(w)
        outbox.enqueue("PUT", "/api/workouts/\(w.id)", TrainRenameBody(name: trimmed, notes: w.notes), key: "workout:\(w.id)", workoutId: w.id)
    }

    func saveReadiness(_ r: TrainReadiness) {
        guard var w = workout else { return }
        w.readiness = r
        commit(w)
        outbox.enqueue("PUT", "/api/workouts/\(w.id)/readiness", r, key: "readiness:\(w.id)", workoutId: w.id)
    }

    func skipReadiness() {
        guard let w = workout else { return }
        UserDefaults.standard.set(true, forKey: "train.readinessSkip.\(w.id)")
        workout = w // notify observers
    }

    /// Everything queued reaches the server first; finishing needs a connection (the API computes records).
    func finish(name: String, notes: String) async -> TrainFinishOutcome {
        guard let w = workout else { return .failed("No workout in progress.") }
        rename(name)
        let remaining = await outbox.drain()
        if remaining > 0 { return .offline }
        do {
            let trimmedNotes = notes.trimmed
            // Only real (UUID) ids can be claimed; the server keeps just what it has otherwise.
            let claimed = (workout ?? w).exercises.flatMap(\.sets).filter(\.isCompleted).map(\.id)
                .filter { UUID(uuidString: $0) != nil }
            let body = TrainCompleteBody(notes: trimmedNotes.isEmpty ? nil : String(trimmedNotes.prefix(2000)),
                                         completedSetIds: claimed.isEmpty ? nil : Array(claimed.prefix(2000)))
            var result: TrainCompleteResult?
            var attempt = 0
            while result == nil {
                do {
                    result = try await API.shared.post("/api/workouts/\(w.id)/complete", body, as: TrainCompleteResult.self)
                } catch let e as APIError where e.code == "unsynced_sets" && attempt < 2 {
                    // Some sets are still queued: send them, then finish again.
                    attempt += 1
                    outbox.kick()
                    if await outbox.drain() > 0 { return .offline }
                    try? await Task.sleep(for: .milliseconds(400 * attempt))
                }
            }
            guard let completed = result else { return .failed(String(localized: "Couldn't finish the workout.")) }
            let start = w.startDate
            let end = Date()
            Task { await HealthSync.shared.saveWorkout(.traditionalStrengthTraining, start: start, end: end) }
            UserDefaults.standard.removeObject(forKey: "train.readinessSkip.\(w.id)")
            let id = completed.workoutId ?? w.id
            let prs = completed.newPrs ?? []
            justFinished = TrainFinished(id: id, prs: prs)
            clearLocal()
            Refresh.shared.bump()
            return .done(workoutId: id, prs: prs)
        } catch let e as APIError {
            return .failed(e.message)
        } catch {
            return .offline
        }
    }

    /// Deletes the workout (queued, so it also works offline) and clears the local copy at once.
    func discard() async {
        guard let w = workout else { return }
        outbox.purge(workoutId: w.id)
        outbox.enqueue("DELETE", "/api/workouts/\(w.id)", nil, workoutId: w.id)
        UserDefaults.standard.removeObject(forKey: "train.readinessSkip.\(w.id)")
        clearLocal()
        _ = await outbox.drain()
        Refresh.shared.bump()
    }

    // MARK: Rest timer

    /// Rest after a set — but inside a superset only after its last exercise.
    private func startRestAfter(entryId: String, setId: String) {
        guard let list = workout?.exercises, let index = list.firstIndex(where: { $0.id == entryId }) else { return }
        let entry = list[index]
        if let group = entry.supersetGroup, index + 1 < list.count, list[index + 1].supersetGroup == group {
            stopRest()
            return
        }
        var nextName: String?
        if let group = entry.supersetGroup {
            nextName = list.first { $0.supersetGroup == group && $0.sets.contains { !$0.isCompleted && $0.id != setId } }?.exerciseName
        } else if entry.sets.contains(where: { $0.id != setId && !$0.isCompleted }) {
            nextName = entry.exerciseName
        } else {
            nextName = list.dropFirst(index + 1).first { $0.sets.contains { !$0.isCompleted } }?.exerciseName
        }
        startRest(entry.restSeconds ?? Self.defaultRest, label: nextName.map { "Next: \($0)" })
    }

    func startRest(_ seconds: Int, label: String?) {
        stopRest()
        guard seconds > 0 else { return }
        restTotal = seconds
        restLabel = label
        restEndsAt = Date().addingTimeInterval(Double(seconds))
        armRest()
    }

    func adjustRest(by delta: Int) {
        guard let end = restEndsAt else { return }
        let next = end.addingTimeInterval(Double(delta))
        if next.timeIntervalSinceNow <= 0 { stopRest(); return }
        restEndsAt = next
        restTotal = max(1, restTotal + delta)
        armRest()
        TrainHaptics.tick()
    }

    func stopRest() {
        restTask?.cancel()
        restTask = nil
        restEndsAt = nil
        restLabel = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["forma.train.rest"])
    }

    private func armRest() {
        restTask?.cancel()
        guard let end = restEndsAt else { return }
        let label = restLabel
        restTask = Task { [weak self] in
            let wait = end.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            self?.restFinished()
        }
        // A local notification buzzes when rest ends even with the phone locked.
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["forma.train.rest"])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Rest over. Next set!")
            if let label { content.body = label }
            content.sound = .default
            let interval = max(1, end.timeIntervalSinceNow)
            let request = UNNotificationRequest(identifier: "forma.train.rest", content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
            center.add(request)
        }
    }

    private func restFinished() {
        restEndsAt = nil
        restLabel = nil
        restTask = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["forma.train.rest"])
        TrainHaptics.success()
        if restSound { AudioServicesPlaySystemSound(SystemSoundID(1005)) }
    }
}
