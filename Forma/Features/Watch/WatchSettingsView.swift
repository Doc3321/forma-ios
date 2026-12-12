import SwiftUI

// MARK: - Models (/api/watch/status)

struct WatchDeviceInfo: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var model: String?
    var appVersion: String?
    var state: String              // Active | Revoked
    var tokenLast4: String
    var createdAt: Date
    var lastSeenAt: Date?
    var lastResultAt: Date?
    var revokedAt: Date?
}

struct WatchResultInfo: Codable, Sendable, Hashable, Identifiable {
    var clientId: String
    var sessionKey: String
    var sport: String
    var state: String              // Applied | Stored | Unmatched
    var appliedKind: String?
    var note: String?
    var startedAt: Date
    var rpe: Int?
    var receivedAt: Date
    var id: String { clientId }
}

struct IntervalsEventInfo: Codable, Sendable, Hashable {
    var date: String
    var name: String
    var state: String
    var lastError: String?
}

struct IntervalsStatusInfo: Codable, Sendable, Hashable {
    var connected: Bool
    var state: String?             // Connected | Revoked | Error
    var keyLast4: String?
    var athleteId: String?
    var athleteName: String?
    var connectedAt: Date?
    var lastTestedAt: Date?
    var lastSyncAt: Date?
    var lastError: String?
    var retryAfter: Date?
    var syncRequested: Bool
    var pushDays: Int
    var synced: Int
    var pending: Int
    var failed: Int
    var upcoming: [IntervalsEventInfo]
}

struct WatchStatusInfo: Codable, Sendable, Hashable {
    var available: Bool
    var devices: [WatchDeviceInfo]
    var recentResults: [WatchResultInfo]
    var intervals: IntervalsStatusInfo
}

private struct ClaimBody: Encodable { var code: String; var name: String? }
private struct ClaimResult: Decodable { var state: String; var deviceName: String }
private struct IntervalsKeyBody: Encodable { var apiKey: String; var athleteId: String }
private struct IntervalsTestResult: Decodable { var ok: Bool; var error: String? }

// MARK: - View

/// More → Connections → Garmin watch app (web: /more/watch). Owner only: type the code the FORMA watch app shows,
/// see and revoke watches, see results from the watch, and connect intervals.icu for runs and rides on the Garmin calendar.
struct WatchSettingsView: View {
    @State private var status = Resource<WatchStatusInfo>("/api/watch/status")
    @State private var code = ""
    @State private var name = ""
    @State private var pairing = false
    @State private var pairError: String?
    @State private var apiKey = ""
    @State private var athleteId = ""
    @State private var editingKey = false
    @State private var saving = false
    @State private var testing = false
    @State private var keyError: String?
    @State private var revoking: WatchDeviceInfo?
    @State private var confirmDisconnect = false

    private static let accent = Color(red: 1.0, green: 0.36, blue: 0.16)
    private static let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    var body: some View {
        List {
            if let s = status.value {
                if !s.available {
                    Text("The watch app is available to this server's owner.").foregroundStyle(.secondary)
                } else {
                    pairSection
                    devicesSection(s.devices)
                    resultsSection(s.recentResults)
                    intervalsSection(s.intervals)
                }
            } else if let e = status.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Watch")
        .live(status, every: (status.value?.intervals.syncRequested ?? false) ? 4 : 30)
        .confirmationDialog("Revoke this watch?", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }), titleVisibility: .visible) {
            Button("Revoke access", role: .destructive) {
                guard let d = revoking else { return }
                Task { await Toaster.shared.run(String(localized: "Watch revoked")) { try await API.shared.delete("/api/watch/devices/\(d.id)") } }
            }
        } message: {
            Text("The watch can't reach FORMA any more. Pair it again with a new code.")
        }
        .confirmationDialog("Disconnect intervals.icu?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                Task { await Toaster.shared.run(String(localized: "intervals.icu disconnected")) { try await API.shared.delete("/api/watch/intervals") } }
            }
        } message: {
            Text("FORMA forgets the key. Workouts already on intervals.icu stay there.")
        }
    }

    // MARK: Pairing

    /// Uppercased, without spaces or dashes, at most 6 characters (matches the web and the server).
    static func cleanCode(_ raw: String) -> String {
        String(raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }.prefix(6))
    }

    static func isComplete(_ code: String) -> Bool { code.count == 6 && code.allSatisfy { alphabet.contains($0) } }

    private var pairSection: some View {
        Section {
            ForEach(Array(Self.pairSteps.enumerated()), id: \.offset) { i, step in stepRow(i, step) }
            TextField("ABC 234", text: Binding(get: { code }, set: { code = Self.cleanCode($0) }))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.title2.monospaced().weight(.semibold))
                .multilineTextAlignment(.center)
            TextField("Name (optional)", text: $name)
            if let pairError { Text(pairError).font(.footnote).foregroundStyle(Theme.urgent) }
            Button { pair() } label: {
                Group { if pairing { ProgressView().tint(.white) } else { Text("Pair").font(.headline) } }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(Self.accent)
            .disabled(pairing || code.count < 6)
            .listRowSeparator(.hidden)
        } header: {
            Text("Pair a watch")
        }
    }

    private static let pairSteps = [
        String(localized: "Install FORMA on your watch from Connect IQ."),
        String(localized: "Open it: the watch shows a 6-character code."),
        String(localized: "Type the code here. The watch connects within a few seconds."),
    ]

    private func stepRow(_ i: Int, _ step: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(i + 1)").font(.caption.bold())
                .frame(width: 24, height: 24)
                .background(Color.secondary.opacity(0.15), in: .circle)
            Text(step).font(.subheadline)
        }
    }

    private func pair() {
        pairError = nil
        guard Self.isComplete(code) else {
            pairError = String(localized: "Codes have 6 letters and digits.")
            return
        }
        pairing = true
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                _ = try await API.shared.post("/api/watch/pairings/claim", ClaimBody(code: code, name: trimmed.isEmpty ? nil : trimmed), as: ClaimResult.self)
                code = ""
                name = ""
                Toaster.shared.show(String(localized: "Code accepted. Your watch finishes pairing in a few seconds."))
                Refresh.shared.bump()
            } catch let e as APIError {
                pairError = Self.pairErrorText(e)
            } catch {
                pairError = error.localizedDescription
            }
            pairing = false
        }
    }

    private static func pairErrorText(_ e: APIError) -> String {
        switch e.code {
        case "code_invalid": return String(localized: "Codes have 6 letters and digits.")
        case "code_not_found": return String(localized: "No watch is showing that code. Check it, or open FORMA on the watch for a new one.")
        case "too_many_devices": return String(localized: "You have 5 watches paired. Revoke one first.")
        case "name_invalid": return String(localized: "Use up to 40 characters for the name.")
        default: return e.message
        }
    }

    // MARK: Devices and results

    private func lastSeen(_ d: Date?) -> String {
        guard let d else { return String(localized: "Not seen yet") }
        if Date.now.timeIntervalSince(d) < 120 { return String(localized: "Active now") }
        return String(localized: "Seen \(d.formatted(.relative(presentation: .named)))")
    }

    @ViewBuilder private func devicesSection(_ devices: [WatchDeviceInfo]) -> some View {
        let active = devices.filter { $0.state == "Active" }
        let revoked = devices.filter { $0.state == "Revoked" }
        Section {
            if active.isEmpty { Text("No watches paired yet.").foregroundStyle(.secondary) }
            ForEach(active) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.name).font(.headline)
                    Text([d.model, lastSeen(d.lastSeenAt), d.appVersion.map { "v\($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: "····\(d.tokenLast4)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Revoke", role: .destructive) { revoking = d }
                }
                .contextMenu {
                    Button("Revoke", role: .destructive) { revoking = d }
                }
            }
        } header: {
            Text("Watches")
        } footer: {
            if !revoked.isEmpty { Text("Revoked: \(revoked.map(\.name).joined(separator: ", "))") }
        }
    }

    private static func sportName(_ sport: String) -> String {
        switch sport {
        case "run": return String(localized: "Run")
        case "ride": return String(localized: "Ride")
        case "basketball": return String(localized: "Basketball")
        case "strength": return String(localized: "Strength")
        case "mobility": return String(localized: "Mobility")
        default: return String(localized: "Session")
        }
    }

    private static func resultState(_ state: String) -> (String, Color) {
        switch state {
        case "Applied": return (String(localized: "Saved"), Theme.ok)
        case "Stored": return (String(localized: "Waiting"), CoachStyle.load)
        default: return (String(localized: "Not matched"), .secondary)
        }
    }

    private static func noteText(_ note: String) -> String {
        switch note {
        case "waiting_for_run": return String(localized: "Waiting for the run to sync from Garmin")
        case "waiting_for_ride": return String(localized: "Waiting for the ride to sync from Garmin")
        case "run_never_synced": return String(localized: "The run never arrived from Garmin")
        case "already_logged": return String(localized: "This session was already logged")
        case "session_not_found": return String(localized: "The session was moved or removed")
        default: return note
        }
    }

    @ViewBuilder private func resultsSection(_ results: [WatchResultInfo]) -> some View {
        Section("From the watch") {
            if results.isEmpty { Text("Sessions you finish on the watch appear here.").foregroundStyle(.secondary) }
            ForEach(results.prefix(8)) { r in
                let (label, color) = Self.resultState(r.state)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.rpe.map { "\(Self.sportName(r.sport)) · RPE \($0)" } ?? Self.sportName(r.sport)).font(.subheadline.weight(.medium))
                        Text([r.startedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()), r.note.map(Self.noteText)].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(label).font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(color)
                        .background(color.opacity(0.15), in: .capsule)
                }
            }
        }
    }

    // MARK: intervals.icu

    /// "i" + digits; a bare number gets the "i" (like the server).
    static func normalizeAthleteId(_ raw: String) -> String? {
        let v = raw.trimmingCharacters(in: .whitespaces)
        var digits = Substring(v)
        if let first = v.first, first == "i" || first == "I" { digits = v.dropFirst() }
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber), digits.contains(where: { $0 != "0" }) else { return nil }
        return "i" + digits
    }

    private static func intervalsError(_ code: String) -> String {
        switch code {
        case "intervals_key_rejected", "key_rejected": return String(localized: "intervals.icu rejected this API key or athlete id.")
        case "athlete_invalid": return String(localized: "The athlete id looks like i123456.")
        case "key_invalid": return String(localized: "That doesn't look like an intervals.icu API key.")
        case "intervals_rate_limited", "rate_limited": return String(localized: "intervals.icu asked us to slow down. Try again in a minute.")
        case "intervals_key_needed": return String(localized: "Paste a new API key first.")
        case "key_unreadable": return String(localized: "The stored key can't be read. Paste it again.")
        default: return String(localized: "Couldn't reach intervals.icu. Try again shortly.")
        }
    }

    private static func intervalsStateName(_ state: String?) -> (String, Color) {
        switch state {
        case "Connected": return (String(localized: "Connected"), Theme.ok)
        case "Revoked": return (String(localized: "Key rejected"), Theme.urgent)
        default: return (String(localized: "Having trouble"), CoachStyle.load)
        }
    }

    @ViewBuilder private func intervalsSection(_ s: IntervalsStatusInfo) -> some View {
        Section {
            Text("Puts your planned runs and rides on your Garmin calendar as structured workouts, through intervals.icu.")
                .font(.subheadline).foregroundStyle(.secondary)
            if s.connected {
                let (label, color) = Self.intervalsStateName(s.state)
                HStack {
                    Text([s.athleteName, s.athleteId, s.keyLast4.map { "····\($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                    Spacer()
                    Text(label).font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(color)
                        .background(color.opacity(0.15), in: .capsule)
                }
                LabeledContent("Last sync", value: s.lastSyncAt?.formatted(.dateTime.day().month(.abbreviated).hour().minute()) ?? "–")
                Text("\(s.synced) synced · \(s.pending) waiting · \(s.failed) failed · next \(s.pushDays) days").font(.footnote).foregroundStyle(.secondary)
                ForEach(s.upcoming.prefix(5), id: \.self) { e in
                    LabeledContent(e.name, value: e.date).font(.footnote)
                }
                if let err = s.lastError { Text(Self.intervalsError(err)).font(.footnote).foregroundStyle(Theme.urgent) }
                if s.state != "Revoked" {
                    Button {
                        Task { await Toaster.shared.run(String(localized: "Sync started")) { try await API.shared.post("/api/watch/intervals/sync") } }
                    } label: {
                        HStack {
                            Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if s.syncRequested { ProgressView() }
                        }
                    }
                    .disabled(s.syncRequested)
                }
                Button { testIntervals() } label: {
                    HStack {
                        Label("Test connection", systemImage: "checkmark.seal")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing)
                Button("Disconnect", role: .destructive) { confirmDisconnect = true }
            }
            if !s.connected || s.state == "Revoked" || editingKey {
                ForEach(Array(Self.intervalsSteps.enumerated()), id: \.offset) { i, step in stepRow(i, step) }
                SecureField("API key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                TextField("Athlete id (i123456)", text: $athleteId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                if let keyError { Text(keyError).font(.footnote).foregroundStyle(Theme.urgent) }
                Button { saveIntervals() } label: {
                    Group { if saving { ProgressView().tint(.white) } else { Text("Connect").font(.headline) } }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Self.accent)
                .disabled(saving || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 || athleteId.isEmpty)
                .listRowSeparator(.hidden)
            } else {
                Button { athleteId = s.athleteId ?? ""; editingKey = true } label: { Label("Replace key", systemImage: "key") }
            }
            Label("Strength and basketball stay in the FORMA watch app: intervals.icu can't carry exercise names, reps or makes.", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "intervals.icu")
        }
    }

    private static let intervalsSteps = [
        String(localized: "Create a free account at intervals.icu, connect Garmin Connect there and turn on sending planned workouts to Garmin."),
        String(localized: "In intervals.icu open Settings → Developer Settings and copy your API key and athlete id."),
        String(localized: "Paste both here."),
    ]

    private func saveIntervals() {
        keyError = nil
        guard let id = Self.normalizeAthleteId(athleteId) else {
            keyError = Self.intervalsError("athlete_invalid")
            return
        }
        saving = true
        let body = IntervalsKeyBody(apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines), athleteId: id)
        Task {
            do {
                _ = try await API.shared.put("/api/watch/intervals", body, as: IntervalsStatusInfo.self)
                apiKey = ""
                editingKey = false
                Toaster.shared.show(String(localized: "intervals.icu accepted the key"))
                Refresh.shared.bump()
            } catch let e as APIError {
                keyError = Self.intervalsError(e.code)
            } catch {
                keyError = error.localizedDescription
            }
            saving = false
        }
    }

    private func testIntervals() {
        testing = true
        Task {
            do {
                let r = try await API.shared.post("/api/watch/intervals/test", as: IntervalsTestResult.self)
                if r.ok { Toaster.shared.show(String(localized: "intervals.icu accepted the key")) }
                else { Toaster.shared.show(String(localized: "Test failed: \(Self.intervalsError(r.error ?? "unreachable"))"), error: true) }
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            testing = false
        }
    }
}
