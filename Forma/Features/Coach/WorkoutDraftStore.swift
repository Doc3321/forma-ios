import Foundation
import Observation

/// One builder document kept on this iPhone: unsaved edits (restored when the builder reopens) or a save made
/// offline (queued, synced as soon as the server answers). Same idea as `TrainOutbox`: persisted to Application
/// Support, retried on a timer, and permanent rejections stop the retry instead of looping.
struct WorkoutDraft: Codable, Sendable, Identifiable {
    /// Local id; doubles as the idempotency `clientId` when the workout is created.
    let id: String
    var customWorkoutId: String?
    /// The server version the edits started from (sent with PUT; a newer one on the server = conflict).
    var baseVersion: Int?
    var doc: WorkoutDoc
    var updatedAt: Date
    /// The user pressed Save: sync this without asking.
    var queued: Bool
    var conflict: Bool
    var lastError: String?
}

@MainActor @Observable
final class WorkoutDraftStore {
    static let shared = WorkoutDraftStore()

    enum SyncResult {
        case saved(CustomWorkoutView)
        case offline
        case conflict
        case rejected(String)
    }

    private(set) var drafts: [WorkoutDraft] = []
    private(set) var offline = false
    /// Saves that went through in the background, by draft id: an open builder picks them up, or it would go on as if
    /// the workout were never saved.
    private(set) var synced: [String: CustomWorkoutView] = [:]
    private var syncing: Set<String> = []
    private var retryTask: Task<Void, Never>?

    private static var fileURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("forma-workout-drafts.json")
    }

    init() {
        if let url = Self.fileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([WorkoutDraft].self, from: data) {
            drafts = saved
        }
        if drafts.contains(where: \.queued) { kick() }
    }

    var queued: [WorkoutDraft] { drafts.filter(\.queued) }

    func draft(_ id: String) -> WorkoutDraft? { drafts.first { $0.id == id } }
    func draft(forWorkout customId: String) -> WorkoutDraft? { drafts.first { $0.customWorkoutId == customId } }

    func upsert(_ d: WorkoutDraft) {
        if let i = drafts.firstIndex(where: { $0.id == d.id }) { drafts[i] = d } else { drafts.append(d) }
        persist()
    }

    func remove(_ id: String) {
        drafts.removeAll { $0.id == id }
        persist()
    }

    /// Save now: create or update on the server. Offline → stays queued and retries; conflict → the builder asks.
    func sync(_ id: String) async -> SyncResult {
        guard var d = draft(id) else { return .rejected(String(localized: "Nothing to save.")) }
        d.queued = true
        d.lastError = nil
        upsert(d)
        if syncing.contains(id) { return .offline }
        syncing.insert(id)
        defer { syncing.remove(id) }
        do {
            let saved: CustomWorkoutView
            if let cid = d.customWorkoutId {
                saved = try await CoachAPI.updateCustom(cid, d.doc, version: d.baseVersion ?? 0)
            } else {
                saved = try await CoachAPI.createCustom(d.doc, clientId: d.id)
            }
            offline = false
            // Edits made while the request was in flight stay as a new unsaved draft.
            if let now = draft(id), now.doc.fingerprint != d.doc.fingerprint {
                var rest = now
                rest.customWorkoutId = saved.id
                rest.baseVersion = saved.version
                rest.queued = false
                upsert(rest)
            } else {
                remove(id)
            }
            return .saved(saved)
        } catch let e as APIError where e.status == 409 || e.code == "version_conflict" {
            d.conflict = true
            d.queued = false
            upsert(d)
            return .conflict
        } catch {
            if CoachAPI.isTransient(error) {
                offline = true
                scheduleRetry()
                return .offline
            }
            d.queued = false
            d.lastError = error.localizedDescription
            upsert(d)
            return .rejected(error.localizedDescription)
        }
    }

    /// Conflict, "keep mine": rebase onto the server's latest version and save again.
    func keepMine(_ id: String) async -> SyncResult {
        guard var d = draft(id), let cid = d.customWorkoutId else { return .rejected(String(localized: "Nothing to save.")) }
        do {
            let latest = try await CoachAPI.customWorkout(cid)
            d.baseVersion = latest.version
            d.conflict = false
            upsert(d)
            return await sync(id)
        } catch {
            return CoachAPI.isTransient(error) ? .offline : .rejected(error.localizedDescription)
        }
    }

    func kick() {
        Task { await self.syncQueued() }
    }

    private func syncQueued() async {
        for d in drafts where d.queued && !d.conflict && !syncing.contains(d.id) {
            switch await sync(d.id) {
            case .offline: return
            case .saved(let view): synced[d.id] = view
            default: break
            }
        }
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if Task.isCancelled { return }
            await self?.syncQueued()
        }
    }

    private func persist() {
        guard let url = Self.fileURL else { return }
        if let data = try? JSONEncoder().encode(drafts) { try? data.write(to: url, options: .atomic) }
    }
}
