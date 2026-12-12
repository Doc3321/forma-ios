import Foundation

/// Typed calls for the top-level coach (docs/coach-api.md). Everything goes through `API.shared`, so the session
/// cookie, the CSRF header, demo mode and the error envelope work exactly like the rest of the app.
enum CoachAPI {
    static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? s }

    // MARK: Chat (§1)

    static func status() async throws -> CoachChatStatus { try await API.shared.get("/api/coach/chat/status") }
    static func threads() async throws -> [CoachThread] { try await API.shared.get("/api/coach/chat/threads", as: CoachThreadList.self).threads }
    static func newThread(title: String? = nil) async throws -> CoachThread {
        try await API.shared.post("/api/coach/chat/threads", CoachNewThreadBody(title: title), as: CoachThread.self)
    }
    static func deleteThread(_ id: String) async throws { try await API.shared.delete("/api/coach/chat/\(id)") }
    static func thread(_ id: String, after: String? = nil) async throws -> CoachThreadDetail {
        let suffix = after.map { "?after=\(q($0))" } ?? ""
        return try await API.shared.get("/api/coach/chat/\(id)\(suffix)", as: CoachThreadDetail.self)
    }
    static func cancel(thread: String, message: String) async throws {
        try await API.shared.post("/api/coach/chat/\(thread)/messages/\(message)/cancel")
    }

    // MARK: Proposals (§2)

    static func accept(_ id: String) async throws -> CoachProposalView {
        try await API.shared.post("/api/coach/me/proposals/\(id)/accept", EmptyBody(), as: CoachProposalView.self)
    }
    static func decline(_ id: String, reason: String?) async throws -> CoachProposalView {
        try await API.shared.post("/api/coach/me/proposals/\(id)/decline", CoachDeclineBody(reason: reason), as: CoachProposalView.self)
    }
    static func undo(_ id: String) async throws -> CoachProposalView {
        try await API.shared.post("/api/coach/me/proposals/\(id)/undo", EmptyBody(), as: CoachProposalView.self)
    }
    static func edit(_ id: String, _ body: CoachProposalEditBody) async throws -> CoachProposalView {
        try await API.shared.put("/api/coach/me/proposals/\(id)", body, as: CoachProposalView.self)
    }
    static func proposals(state: String = "Pending") async throws -> [CoachProposalView] {
        try await API.shared.get("/api/coach/me/proposals?state=\(q(state))", as: CoachProposalList.self).proposals
    }

    // MARK: Plan (§3)

    struct ScheduleBody: Encodable, Sendable { var date: String; var startTime: String?; var doc: WorkoutDoc; var reason: String? }
    struct StatusBody: Encodable, Sendable { var status: String }

    static func plan(from: String, to: String) async throws -> [CoachSessionView] {
        try await API.shared.get("/api/coach/me/plan?from=\(from)&to=\(to)", as: CoachPlan.self).sessions
    }
    static func schedule(_ doc: WorkoutDoc, date: String, startTime: String? = nil) async throws -> CoachProposalView {
        try await API.shared.post("/api/coach/me/sessions", ScheduleBody(date: date, startTime: startTime, doc: doc, reason: nil), as: CoachProposalView.self)
    }
    static func setSessionStatus(_ id: String, _ status: String) async throws -> CoachSessionView {
        try await API.shared.put("/api/coach/me/sessions/\(id)/status", StatusBody(status: status), as: CoachSessionView.self)
    }

    // MARK: Check-ins, RPE, memory, usage (§4)

    static func checkin(date: String, _ body: CoachCheckinBody) async throws -> CoachCheckinResult {
        try await API.shared.put("/api/coach/me/checkins/\(date)", body, as: CoachCheckinResult.self)
    }
    static func rpe(_ body: CoachRpeBody) async throws -> CoachRpeResult {
        try await API.shared.put("/api/coach/me/rpe", body, as: CoachRpeResult.self)
    }
    static func memories() async throws -> [CoachMemory] { try await API.shared.get("/api/coach/me/memory", as: CoachMemoryList.self).memories }
    static func updateMemory(_ id: String, value: JSONValue) async throws {
        try await API.shared.put("/api/coach/me/memory/\(id)", CoachMemoryUpdate(value: value))
    }
    static func deleteMemory(_ id: String) async throws { try await API.shared.delete("/api/coach/me/memory/\(id)") }
    static func usage() async throws -> CoachUsage { try await API.shared.get("/api/coach/me/usage") }

    // MARK: Settings + onboarding (§5)

    static func schema() async throws -> CoachSettingsSchema { try await API.shared.get("/api/coach/settings/schema") }
    static func settings() async throws -> CoachSettingsValues { try await API.shared.get("/api/coach/me/settings") }
    static func saveSettings(_ values: [String: JSONValue]) async throws -> CoachSettingsValues {
        try await API.shared.put("/api/coach/me/settings", CoachSettingsBody(values: values), as: CoachSettingsValues.self)
    }
    static func onboard(_ values: [String: JSONValue]) async throws -> CoachSettingsValues {
        try await API.shared.post("/api/coach/me/onboarding", CoachSettingsBody(values: values), as: CoachSettingsValues.self)
    }

    // MARK: Workout builder (§6)

    struct DocBody: Encodable, Sendable { var doc: WorkoutDoc }
    struct CreateBody: Encodable, Sendable { var doc: WorkoutDoc; var clientId: String? }
    struct UpdateBody: Encodable, Sendable { var doc: WorkoutDoc; var version: Int }
    struct ScaleBody: Encodable, Sendable { var doc: WorkoutDoc; var minutes: Int }
    struct CompileBody: Encodable, Sendable { var date: String? }
    struct VisibilityBody: Encodable, Sendable { var visibility: String }

    static func library(kind: String?, query: String, equipment: Set<String>, space: String?, level: Int?, limit: Int = 40) async throws -> [CoachLibraryItem] {
        var parts = ["limit=\(limit)"]
        if let kind { parts.append("kind=\(q(kind))") }
        if !query.trimmed.isEmpty { parts.append("q=\(q(query.trimmed))") }
        if !equipment.isEmpty { parts.append("equipment=\(q(equipment.sorted().joined(separator: ",")))") }
        if let space { parts.append("space=\(q(space))") }
        if let level { parts.append("level=\(level)") }
        return try await API.shared.get("/api/coach/library?" + parts.joined(separator: "&"), as: CoachLibrary.self).items
    }
    static func validate(_ doc: WorkoutDoc) async throws -> WorkoutValidation {
        try await API.shared.post("/api/workouts/custom/validate", DocBody(doc: doc), as: WorkoutValidation.self)
    }
    static func customWorkouts() async throws -> [CustomWorkoutSummary] {
        try await API.shared.get("/api/workouts/custom", as: CustomWorkoutList.self).workouts
    }
    static func customWorkout(_ id: String) async throws -> CustomWorkoutView { try await API.shared.get("/api/workouts/custom/\(id)") }
    static func createCustom(_ doc: WorkoutDoc, clientId: String?) async throws -> CustomWorkoutView {
        try await API.shared.post("/api/workouts/custom", CreateBody(doc: doc, clientId: clientId), as: CustomWorkoutView.self)
    }
    static func updateCustom(_ id: String, _ doc: WorkoutDoc, version: Int) async throws -> CustomWorkoutView {
        try await API.shared.put("/api/workouts/custom/\(id)", UpdateBody(doc: doc, version: version), as: CustomWorkoutView.self)
    }
    static func deleteCustom(_ id: String) async throws { try await API.shared.delete("/api/workouts/custom/\(id)") }
    static func scale(_ doc: WorkoutDoc, minutes: Int) async throws -> WorkoutValidation {
        try await API.shared.post("/api/workouts/custom/scale", ScaleBody(doc: doc, minutes: minutes), as: WorkoutValidation.self)
    }
    static func duplicate(_ id: String) async throws -> CustomWorkoutView {
        try await API.shared.post("/api/workouts/custom/\(id)/duplicate", EmptyBody(), as: CustomWorkoutView.self)
    }
    static func compile(_ id: String, date: String?) async throws -> CustomWorkoutCompileResult {
        try await API.shared.post("/api/workouts/custom/\(id)/compile", CompileBody(date: date), as: CustomWorkoutCompileResult.self)
    }
    static func setVisibility(_ id: String, _ visibility: String) async throws -> CustomWorkoutView {
        try await API.shared.put("/api/workouts/custom/\(id)/visibility", VisibilityBody(visibility: visibility), as: CustomWorkoutView.self)
    }
    static func templates() async throws -> [CustomWorkoutTemplate] {
        try await API.shared.get("/api/workouts/custom/templates", as: CustomWorkoutTemplates.self).templates
    }

    /// Absolute share URL for a `/w/{token}` path.
    static func shareURL(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return API.shared.url(path)
    }

    /// Network trouble (offline, timeouts, 5xx) vs a real rejection: offline edits are kept and retried.
    static func isTransient(_ error: Error) -> Bool {
        if let e = error as? APIError { return e.status == 0 || e.status == 408 || e.status == 429 || e.status >= 500 }
        if error is URLError { return true }
        return false
    }
}

private extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var s = CharacterSet.urlQueryAllowed
        s.remove(charactersIn: "&=+?#,")
        return s
    }()
}
