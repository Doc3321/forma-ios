import Foundation
import Observation

// A basketball session lives on the phone first (a file per session), then syncs to PUT /api/hoops/sessions/{id}.
// The server merges row by row with newest-clientUpdatedAt-wins and keeps deletions as tombstones, so a sync can be
// retried or replayed any number of times. Dead gym Wi-Fi never loses a set.

// MARK: - Session document (the same JSON as HoopsSessionDto / SessionSyncRequest)

struct HoopsSessionItem: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var drillId: String?
    var position: Int
    var name: String
    var measure: String
    var category: String?
    var zone: String?
    var setZones: [String]?
    var plannedSets: Int
    var target: Int
    var seconds: Int?
    var restSeconds: Int?
    var instructions: String?
    var cues: String?
    var notes: String?
    var completedSets: Int
    var done: Bool
    var clientUpdatedAt: Int64
    var makesTarget: Int?
    var extraSets: Int?
    var skipped: Bool?
    var restMaxSeconds: Int?
    var repRestSeconds: Int?
    var repRestMaxSeconds: Int?
    var distanceMeters: Int?
    var side: String?
    var targetPercent: Int?
    var intent: String?
    var slotKey: String?
    var section: String?
    var setLabels: [String]?
    /// Only set on the sync payload (tombstones).
    var deleted: Bool?

    var isShots: Bool { measure == "Shots" }
    var isSkipped: Bool { skipped ?? false }
}

struct HoopsShootingSet: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var itemId: String
    var setNumber: Int
    var zone: String?
    var category: String?
    var attempts: Int
    var makes: Int
    var recordedAt: String
    var clientUpdatedAt: Int64
    var isExtra: Bool?
    var side: String?
    var missShort: Int?
    var missLong: Int?
    var missLeft: Int?
    var missRight: Int?
    var deleted: Bool?

    var extra: Bool { isExtra ?? false }
}

struct HoopsSessionDoc: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var planSlotId: String?
    var scheduleEntryId: String?
    var gameFormat: String?
    var plannedFor: String?
    var localDate: String
    var kind: String
    var title: String
    var templateId: String?
    var isAssessment: Bool
    var status: String
    var startedAt: String?
    var completedAt: String?
    var pausedAt: String?
    var pausedSeconds: Int
    var plannedMinutes: Int?
    var actualMinutes: Int?
    var rpe: Int?
    var fatigue: Int?
    var attended: Bool?
    var focus: String?
    var notes: String?
    var coachFeedback: String?
    var avgHeartRate: Int?
    var maxHeartRate: Int?
    var clientUpdatedAt: Int64
    var items: [HoopsSessionItem]
    var sets: [HoopsShootingSet]
    var legFatigue: Int?
    var context: String?
    var contextNote: String?
    var intent: String?
    var readiness: JSONValue?
    // Game box score (core): set only when kind == "Game" and it was played. All optional.
    var gamePoints: Int? = nil
    var gameRebounds: Int? = nil
    var gameAssists: Int? = nil
    var gameMinutes: Int? = nil
    var gameFgMade: Int? = nil
    var gameFgAttempted: Int? = nil
}

/// What the store keeps per session: the document, deletions not yet confirmed, and where syncing stands.
struct HoopsLocalRecord: Codable, Sendable, Hashable {
    var doc: HoopsSessionDoc
    var tombItems: [HoopsSessionItem] = []
    var tombSets: [HoopsShootingSet] = []
    var rev: Int
    var syncedRev: Int
    /// synced, pending, syncing, offline, error
    var sync: String
    var error: String?
    var savedAt: Double = Date().timeIntervalSince1970
}

/// Monotonic edit timestamp (ms) for this device, so two edits in the same millisecond still order.
enum HoopsStamp {
    private static var last: Int64 = 0
    private static let lock = NSLock()
    static func next() -> Int64 {
        lock.lock(); defer { lock.unlock() }
        last = max(Int64(Date().timeIntervalSince1970 * 1000), last + 1)
        return last
    }
    static func iso(_ d: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}

// MARK: - Store

@MainActor @Observable
final class HoopsSessionStore {
    static let shared = HoopsSessionStore()

    private(set) var records: [String: HoopsLocalRecord] = [:]
    @ObservationIgnored private var timers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    private let folder: URL

    init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        folder = base.appendingPathComponent("hoops-sessions", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        loadAll()
    }

    /// The live session on this phone (one at a time).
    var running: HoopsLocalRecord? {
        records.values.filter { $0.doc.status == "InProgress" }.max { ($0.doc.startedAt ?? "") < ($1.doc.startedAt ?? "") }
    }

    func record(_ id: String) -> HoopsLocalRecord? { records[id] }

    func create(_ doc: HoopsSessionDoc) {
        let r = HoopsLocalRecord(doc: doc, rev: 1, syncedRev: 0, sync: "pending")
        persist(r)
        scheduleSync(doc.id, delay: 0)
    }

    /// Takes the server copy (opening a session from history) unless local edits are still pending.
    func adoptServer(_ doc: HoopsSessionDoc) {
        if let local = records[doc.id], local.rev != local.syncedRev { return }
        persist(HoopsLocalRecord(doc: doc, rev: 0, syncedRev: 0, sync: "synced"))
    }

    /// Applies a change to the local session, stamps it, saves it to disk and syncs it soon.
    func mutate(_ id: String, _ change: (inout HoopsLocalRecord) -> Void) {
        guard var r = records[id] else { return }
        change(&r)
        r.doc.clientUpdatedAt = HoopsStamp.next()
        r.rev += 1
        r.sync = "pending"
        r.error = nil
        persist(r)
        scheduleSync(id)
    }

    func remove(_ id: String) {
        timers[id]?.cancel()
        timers[id] = nil
        records[id] = nil
        try? FileManager.default.removeItem(at: file(id))
    }

    /// Deletes the session on the server and here. Throws when the server can't be reached (nothing is lost).
    func deleteEverywhere(_ id: String) async throws {
        let r = records[id]
        do {
            try await API.shared.delete("/api/hoops/sessions/\(id)")
        } catch let e as APIError where e.status == 404 {
        } catch {
            // Never synced: deleting it here is enough.
            if let r, r.syncedRev == 0, r.sync != "synced" { remove(id); return }
            throw error
        }
        remove(id)
    }

    /// Retries every session that still has unsynced changes (app foreground, screen appear).
    func syncPending() {
        for (id, r) in records where r.rev != r.syncedRev || r.sync != "synced" {
            if r.sync != "error" { scheduleSync(id, delay: 0) }
        }
    }

    func scheduleSync(_ id: String, delay: Double = 0.4) {
        timers[id]?.cancel()
        timers[id] = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            await self?.sync(id)
        }
    }

    func sync(_ id: String) async {
        guard !inFlight.contains(id), var r = records[id] else { return }
        if r.rev == r.syncedRev && r.sync == "synced" { return }
        if Config.demo {
            r.syncedRev = r.rev; r.sync = "synced"; r.tombItems = []; r.tombSets = []
            persist(r); return
        }
        inFlight.insert(id)
        defer { inFlight.remove(id) }
        let sentRev = r.rev
        let sentItems = Set(r.tombItems.map(\.id))
        let sentSets = Set(r.tombSets.map(\.id))
        r.sync = "syncing"
        records[id] = r
        do {
            try await API.shared.put("/api/hoops/sessions/\(id)", Self.payload(r))
            guard var now = records[id] else { return }
            now.syncedRev = max(now.syncedRev, sentRev)
            now.tombItems.removeAll { sentItems.contains($0.id) }
            now.tombSets.removeAll { sentSets.contains($0.id) }
            now.sync = now.rev == sentRev ? "synced" : "pending"
            now.error = nil
            persist(now)
            if now.rev != sentRev { scheduleSync(id) }
            if now.doc.status != "InProgress" { Refresh.shared.bump() }
        } catch let e as APIError {
            guard var now = records[id] else { return }
            if e.status == 401 || e.status >= 500 || e.status == 408 || e.status == 429 {
                now.sync = "offline"
                persist(now)
                scheduleSync(id, delay: 20)
            } else {
                // The server refused the data: keep everything on the phone and say why.
                now.sync = "error"
                now.error = e.message
                persist(now)
            }
        } catch {
            guard var now = records[id] else { return }
            now.sync = "offline"
            persist(now)
            scheduleSync(id, delay: 20)
        }
    }

    /// The sync body: the document plus tombstones for rows deleted on the phone.
    private static func payload(_ r: HoopsLocalRecord) -> HoopsSessionDoc {
        var body = r.doc
        body.items = r.doc.items.map { var i = $0; i.deleted = false; return i } + r.tombItems.map { var i = $0; i.deleted = true; return i }
        body.sets = r.doc.sets.map { var s = $0; s.deleted = false; return s } + r.tombSets.map { var s = $0; s.deleted = true; return s }
        return body
    }

    // MARK: disk

    private func file(_ id: String) -> URL {
        let safe = id.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return folder.appendingPathComponent("\(safe).json")
    }

    private func persist(_ r: HoopsLocalRecord) {
        var r = r
        r.savedAt = Date().timeIntervalSince1970
        records[r.doc.id] = r
        if let data = try? JSONEncoder().encode(r) { try? data.write(to: file(r.doc.id), options: .atomic) }
    }

    private func loadAll() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let cutoff = Date().timeIntervalSince1970 - 30 * 86400
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), var r = try? JSONDecoder().decode(HoopsLocalRecord.self, from: data) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            // Finished, synced sessions older than a month only take space; the server has them.
            if r.sync == "synced" && r.rev == r.syncedRev && r.doc.status != "InProgress" && r.savedAt < cutoff {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            if r.sync == "syncing" { r.sync = "pending" }
            records[r.doc.id] = r
        }
    }
}

// MARK: - Live tally (the set being shot), kept on the phone across relaunches

struct HoopsTally: Equatable {
    var makes = 0
    var attempts = 0
    var short = 0
    var long = 0
    var left = 0
    var right = 0
    var misses: Int { attempts - makes }
    var classified: Int { short + long + left + right }

    static func key(_ session: String, _ item: String, _ set: Int) -> String { "hoops.tally.\(session).\(item).\(set)" }

    static func load(_ key: String) -> HoopsTally {
        let a = (UserDefaults.standard.array(forKey: key) as? [Int]) ?? []
        guard a.count == 6 else { return HoopsTally() }
        return HoopsTally(makes: a[0], attempts: a[1], short: a[2], long: a[3], left: a[4], right: a[5])
    }

    func save(_ key: String) {
        if self == HoopsTally() { UserDefaults.standard.removeObject(forKey: key); return }
        UserDefaults.standard.set([makes, attempts, short, long, left, right], forKey: key)
    }

    static func clearAll(session: String) {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("hoops.tally.\(session).") {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }
}

// MARK: - Session logic (ported from web/src/lib/hoops/session-logic.ts)

struct HoopsItemProgress {
    let planned: Int
    let done: Int
    let extra: Int
    let next: Int?
    let complete: Bool
    let skipped: Bool
}

struct HoopsStartOptions {
    var id: String? = nil
    var planSlotId: String? = nil
    var scheduleEntryId: String? = nil
    var plannedFor: String? = nil
    var title: String? = nil
    var kind: String? = nil
    var context: String? = nil
}

extension HoopsSessionDoc {
    static func build(_ template: HoopsTemplate?, _ o: HoopsStartOptions = HoopsStartOptions()) -> HoopsSessionDoc {
        let now = HoopsStamp.next()
        let items: [HoopsSessionItem] = (template?.items ?? []).enumerated().map { position, i in
            HoopsSessionItem(
                id: clientId(), drillId: i.drillId, position: position, name: i.drillName, measure: i.measure, category: i.category,
                zone: i.zone, setZones: i.setZones ?? [], plannedSets: i.sets, target: i.target, seconds: i.seconds, restSeconds: i.restSeconds,
                instructions: i.instructions, cues: i.customCues ?? i.cues, notes: i.notes, completedSets: 0, done: false, clientUpdatedAt: now,
                makesTarget: i.makesTarget, extraSets: 0, skipped: false, restMaxSeconds: i.restMaxSeconds, repRestSeconds: i.repRestSeconds,
                repRestMaxSeconds: i.repRestMaxSeconds, distanceMeters: i.distanceMeters, side: i.side, targetPercent: i.targetPercent,
                intent: i.intent ?? template?.intent, slotKey: i.slotKey, section: i.section,
                setLabels: (i.setLabels ?? []).isEmpty ? nil : i.setLabels)
        }
        return HoopsSessionDoc(
            id: o.id ?? clientId(), planSlotId: o.planSlotId, scheduleEntryId: o.scheduleEntryId, gameFormat: nil, plannedFor: o.plannedFor,
            localDate: DateOnly.today, kind: o.kind ?? template?.kind ?? "Shooting", title: o.title ?? template?.name ?? String(localized: "Shooting"),
            templateId: template?.id, isAssessment: template?.isAssessment ?? false, status: "InProgress", startedAt: HoopsStamp.iso(),
            completedAt: nil, pausedAt: nil, pausedSeconds: 0, plannedMinutes: template?.plannedMinutes, actualMinutes: nil, rpe: nil,
            fatigue: nil, attended: nil, focus: nil, notes: nil, coachFeedback: nil, avgHeartRate: nil, maxHeartRate: nil,
            clientUpdatedAt: now, items: items, sets: [], legFatigue: nil, context: o.context ?? template?.context, contextNote: nil,
            intent: template?.intent, readiness: nil)
    }

    static func item(from d: HoopsDrill, position: Int) -> HoopsSessionItem {
        let intent = d.kind == "Athletic" ? "Speed" : d.kind == "Conditioning" ? "Conditioning" : d.kind == "Shooting" ? "Shooting" : "Skill"
        return HoopsSessionItem(
            id: clientId(), drillId: d.id, position: position, name: d.name, measure: d.measure, category: d.category, zone: d.zone,
            setZones: [], plannedSets: d.defaultSets, target: d.defaultTarget, seconds: d.defaultSeconds, restSeconds: d.defaultRestSeconds,
            instructions: d.instructions, cues: d.cues, notes: nil, completedSets: 0, done: false, clientUpdatedAt: HoopsStamp.next(),
            makesTarget: nil, extraSets: 0, skipped: false, intent: intent)
    }

    static func freeShooting(_ name: String, position: Int, zone: String?) -> HoopsSessionItem {
        HoopsSessionItem(
            id: clientId(), drillId: nil, position: position, name: name, measure: "Shots", category: nil, zone: zone, setZones: [],
            plannedSets: 1, target: 10, seconds: nil, restSeconds: nil, instructions: nil, cues: nil, notes: nil, completedSets: 0,
            done: false, clientUpdatedAt: HoopsStamp.next(), makesTarget: nil, extraSets: 0, skipped: false, intent: "Shooting")
    }

    var sortedItems: [HoopsSessionItem] { items.sorted { $0.position < $1.position } }

    func setsOf(_ itemId: String) -> [HoopsShootingSet] {
        sets.filter { $0.itemId == itemId }.sorted { $0.setNumber != $1.setNumber ? $0.setNumber < $1.setNumber : $0.recordedAt < $1.recordedAt }
    }

    /// Planned sets done (never more than planned), extra sets, and the next planned set ("3 of 2" can't come out of this).
    func progress(_ item: HoopsSessionItem) -> HoopsItemProgress {
        let planned = max(1, item.plannedSets)
        let done: Int
        let extra: Int
        if item.isShots {
            let s = setsOf(item.id)
            done = min(planned, s.filter { !$0.extra }.count)
            extra = s.count - done
        } else {
            done = min(planned, max(0, item.completedSets))
            extra = max(0, item.extraSets ?? 0) + max(0, item.completedSets - planned)
        }
        let skipped = item.isSkipped
        return HoopsItemProgress(planned: planned, done: done, extra: extra, next: done < planned ? done + 1 : nil,
                                 complete: skipped || item.done || done >= planned, skipped: skipped)
    }

    func isComplete(_ item: HoopsSessionItem) -> Bool { progress(item).complete }

    var currentIndex: Int {
        let list = sortedItems
        return list.firstIndex { !isComplete($0) } ?? max(0, list.count - 1)
    }

    func zone(for item: HoopsSessionItem, set: Int) -> String? {
        let z = item.setZones ?? []
        return set - 1 < z.count && set >= 1 ? z[set - 1] : item.zone
    }

    func elapsedSeconds(now: Date = Date()) -> Int {
        guard let s = startedAt.flatMap(API.parseDate) else { return 0 }
        let end = completedAt.flatMap(API.parseDate) ?? now
        var paused = Double(pausedSeconds)
        if completedAt == nil, let p = pausedAt.flatMap(API.parseDate) { paused += now.timeIntervalSince(p) }
        return max(0, Int(end.timeIntervalSince(s) - paused))
    }

    var makes: Int { sets.reduce(0) { $0 + $1.makes } }
    var attempts: Int { sets.reduce(0) { $0 + $1.attempts } }

    var suggestedStatus: String {
        !items.isEmpty && items.allSatisfy { isComplete($0) && !$0.isSkipped } ? "Completed" : "Partial"
    }

    // MARK: changes (each edits in place; the caller saves through the store)

    @discardableResult
    mutating func recordShots(_ itemId: String, attempts: Int, makes: Int, zone: String?, side: String?, extra: Bool,
                              misses: HoopsTally? = nil) -> HoopsShootingSet? {
        guard let item = items.first(where: { $0.id == itemId }), item.isShots, (1...200).contains(attempts) else { return nil }
        if !extra && progress(item).next == nil { return nil }
        let m = max(0, min(makes, attempts))
        var set = HoopsShootingSet(
            id: clientId(), itemId: itemId, setNumber: (setsOf(itemId).map(\.setNumber).max() ?? 0) + 1, zone: zone, category: item.category,
            attempts: attempts, makes: m, recordedAt: HoopsStamp.iso(), clientUpdatedAt: HoopsStamp.next(), isExtra: extra,
            side: side == "Left" || side == "Right" ? side : nil)
        if let misses, misses.classified > 0 {
            var room = attempts - m
            func take(_ n: Int) -> Int? { let v = max(0, min(n, room)); room -= v; return v > 0 ? v : nil }
            set.missShort = take(misses.short)
            set.missLong = take(misses.long)
            set.missLeft = take(misses.left)
            set.missRight = take(misses.right)
        }
        sets.append(set)
        return set
    }

    /// Removes a set; returns it for the tombstone list. Keeps that drill's set numbers contiguous.
    mutating func removeSet(_ id: String) -> HoopsShootingSet? {
        guard let i = sets.firstIndex(where: { $0.id == id }) else { return nil }
        var removed = sets.remove(at: i)
        removed.clientUpdatedAt = HoopsStamp.next()
        for j in sets.indices where sets[j].itemId == removed.itemId && sets[j].setNumber > removed.setNumber {
            sets[j].setNumber -= 1
            sets[j].clientUpdatedAt = HoopsStamp.next()
        }
        return removed
    }

    private mutating func edit(_ itemId: String, _ change: (inout HoopsSessionItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == itemId }) else { return }
        change(&items[i])
        items[i].clientUpdatedAt = HoopsStamp.next()
    }

    @discardableResult
    mutating func completeRepSet(_ itemId: String) -> Bool {
        guard let item = items.first(where: { $0.id == itemId }), !item.isShots else { return false }
        let p = progress(item)
        guard p.next != nil else { return false }
        edit(itemId) { $0.extraSets = p.extra; $0.completedSets = p.done + 1 }
        return true
    }

    @discardableResult
    mutating func addExtraRepSet(_ itemId: String) -> Bool {
        guard let item = items.first(where: { $0.id == itemId }), !item.isShots else { return false }
        let p = progress(item)
        edit(itemId) { $0.completedSets = p.done; $0.extraSets = p.extra + 1 }
        return true
    }

    @discardableResult
    mutating func undoRepSet(_ itemId: String) -> Bool {
        guard let item = items.first(where: { $0.id == itemId }), !item.isShots else { return false }
        let p = progress(item)
        guard p.done + p.extra > 0 else { return false }
        edit(itemId) { $0.completedSets = p.extra > 0 ? p.done : p.done - 1; $0.extraSets = max(0, p.extra - 1); $0.done = false }
        return true
    }

    mutating func skipItem(_ itemId: String) { edit(itemId) { $0.skipped = true; $0.done = false } }
    mutating func finishItem(_ itemId: String) { edit(itemId) { $0.done = true; $0.skipped = false } }
    mutating func reopenItem(_ itemId: String) { edit(itemId) { $0.done = false; $0.skipped = false } }

    mutating func append(_ item: HoopsSessionItem) {
        var item = item
        item.position = (items.map(\.position).max() ?? -1) + 1
        item.clientUpdatedAt = HoopsStamp.next()
        items.append(item)
    }

    /// Ends the clock (folding a running pause in) and marks the session finished.
    mutating func finish(status: String) {
        if let p = pausedAt.flatMap(API.parseDate) {
            pausedSeconds += Int(Date().timeIntervalSince(p).rounded())
            pausedAt = nil
        }
        let elapsed = elapsedSeconds()
        self.status = status
        completedAt = HoopsStamp.iso()
        actualMinutes = max(1, Int((Double(elapsed) / 60).rounded()))
    }
}
