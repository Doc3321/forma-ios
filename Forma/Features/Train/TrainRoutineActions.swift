import SwiftUI

// MARK: - Conflicts that carry data

/// A 409 whose body has more than the error (the active workout, the schedules planning a routine).
struct TrainConflict<Payload> {
    let error: APIError
    let payload: Payload?
}

enum TrainRaw {
    /// Sends a request like `API.shared` does, but hands back a 409 with its decoded body instead of throwing.
    /// Other failures throw `APIError` as usual; nil means it succeeded.
    static func send<P: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil,
                                   conflict: P.Type) async throws -> TrainConflict<P>? {
        let request = API.shared.request(method, path, body: body)
        let (data, response) = try await API.shared.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 409 {
            return TrainConflict(error: API.error(status: status, data: data), payload: try? API.decoder.decode(P.self, from: data))
        }
        if status == 401 {
            NotificationCenter.default.post(name: .formaSignedOut, object: nil)
            throw APIError(status: 401, code: "unauthorized", message: String(localized: "Please sign in again."))
        }
        guard (200..<300).contains(status) else { throw API.error(status: status, data: data) }
        return nil
    }
}

// MARK: - Routines

/// A schedule that still plans a routine (409 template_in_schedule).
struct TrainScheduleRef: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
}

private struct TrainTemplateInUse: Decodable {
    let schedules: [TrainScheduleRef]?
}

private struct TrainFavoriteBody: Encodable {
    let favorite: Bool
}

enum TrainRoutineAPI {
    /// Star or unstar a routine (idempotent).
    static func setFavorite(_ id: String, _ favorite: Bool) async throws {
        try await API.shared.put("/api/templates/\(id)/favorite", TrainFavoriteBody(favorite: favorite))
    }

    /// Deletes a routine. Returns the schedules still planning it when the server refuses (send `force` to delete
    /// anyway: its schedule sessions are taken off from today, past dates keep it); nil when it's deleted.
    static func delete(_ id: String, force: Bool) async throws -> [TrainScheduleRef]? {
        let path = "/api/templates/\(id)?today=\(DateOnly.today)" + (force ? "&force=true" : "")
        guard let conflict = try await TrainRaw.send("DELETE", path, conflict: TrainTemplateInUse.self) else { return nil }
        if conflict.error.code == "template_in_schedule" { return conflict.payload?.schedules ?? [] }
        throw conflict.error
    }
}

private struct TrainRoutineInUse: Identifiable {
    let template: TrainTemplate
    let schedules: [TrainScheduleRef]
    var id: String { template.id }
}

/// Confirms a routine delete; when a schedule still plans it, lists the schedules and offers to delete anyway.
private struct TrainRoutineDeleteModifier: ViewModifier {
    @Binding var target: TrainTemplate?
    let onDeleted: () -> Void
    @State private var inUse: TrainRoutineInUse?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Delete this routine?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                                titleVisibility: .visible, presenting: target) { t in
                Button("Delete routine", role: .destructive) { Task { await delete(t, force: false) } }
            } message: { _ in
                Text("Past workouts stay in your history.")
            }
            .alert("This routine is in your schedule", isPresented: Binding(get: { inUse != nil }, set: { if !$0 { inUse = nil } }),
                   presenting: inUse) { u in
                Button("Delete anyway", role: .destructive) { Task { await delete(u.template, force: true) } }
                Button("Keep it", role: .cancel) {}
            } message: { u in
                Text("“\(u.template.name)” is planned in \(names(u.schedules)). Deleting it takes it off from today; past days and logged workouts stay.")
            }
    }

    private func names(_ list: [TrainScheduleRef]) -> String {
        let names = list.map { "“\($0.name)”" }
        if names.isEmpty { return String(localized: "a schedule") }
        return names.formatted(.list(type: .and))
    }

    @MainActor
    private func delete(_ t: TrainTemplate, force: Bool) async {
        do {
            if let schedules = try await TrainRoutineAPI.delete(t.id, force: force) {
                TrainHaptics.warning()
                inUse = TrainRoutineInUse(template: t, schedules: schedules)
                return
            }
            UserDefaults.standard.removeObject(forKey: "train.routineDraft.\(t.id)")
            TrainHaptics.success()
            Toaster.shared.show(String(localized: "Routine deleted"))
            Refresh.shared.bump()
            onDeleted()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            TrainHaptics.error()
        }
    }
}

extension View {
    /// Delete-routine confirmation (and the "it's in a schedule" follow-up) for `target`.
    func trainRoutineDelete(_ target: Binding<TrainTemplate?>, onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(TrainRoutineDeleteModifier(target: target, onDeleted: onDeleted))
    }
}

/// The star on a routine: toggles with a haptic and remembers the choice until the list reloads.
@MainActor
enum TrainFavorites {
    static func toggle(_ t: TrainTemplate, current: Bool, set: @escaping (Bool) -> Void) {
        let next = !current
        set(next)
        TrainHaptics.tick()
        Task {
            await Toaster.shared.run(next ? String(localized: "Added to favorites") : String(localized: "Removed from favorites")) {
                do {
                    try await TrainRoutineAPI.setFavorite(t.id, next)
                } catch {
                    set(current)
                    throw error
                }
            }
        }
    }
}
