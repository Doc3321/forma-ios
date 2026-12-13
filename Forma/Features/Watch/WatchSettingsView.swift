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
                    Text(CoachL10n.pick("The watch app is available to this server's owner.", "אפליקציית השעון זמינה לבעלים של השרת הזה.")).foregroundStyle(.secondary)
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
        .navigationTitle(CoachL10n.pick("Watch", "שעון"))
        .live(status, every: (status.value?.intervals.syncRequested ?? false) ? 4 : 30)
        .confirmationDialog(CoachL10n.pick("Revoke this watch?", "לבטל את הגישה של השעון?"), isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }), titleVisibility: .visible) {
            Button(CoachL10n.pick("Revoke access", "לבטל את הגישה"), role: .destructive) {
                guard let d = revoking else { return }
                Task { await Toaster.shared.run(CoachL10n.pick("Watch revoked", "הגישה של השעון בוטלה")) { try await API.shared.delete("/api/watch/devices/\(d.id)") } }
            }
        } message: {
            Text(CoachL10n.pick("The watch can't reach FORMA any more. Pair it again with a new code.", "השעון כבר לא יכול להתחבר ל-FORMA. מצמדים אותו שוב עם קוד חדש."))
        }
        .confirmationDialog(CoachL10n.pick("Disconnect intervals.icu?", "לנתק את intervals.icu?"), isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button(CoachL10n.pick("Disconnect", "ניתוק"), role: .destructive) {
                Task { await Toaster.shared.run(CoachL10n.pick("intervals.icu disconnected", "intervals.icu נותק")) { try await API.shared.delete("/api/watch/intervals") } }
            }
        } message: {
            Text(CoachL10n.pick("FORMA forgets the key. Workouts already on intervals.icu stay there.", "FORMA שוכח את המפתח. אימונים שכבר ב-intervals.icu נשארים שם."))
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
            TextField(CoachL10n.pick("Name (optional)", "שם (לא חובה)"), text: $name)
            if let pairError { Text(pairError).font(.footnote).foregroundStyle(Theme.urgent) }
            Button { pair() } label: {
                Group { if pairing { ProgressView().tint(.white) } else { Text(CoachL10n.pick("Pair", "צימוד")).font(.headline) } }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(Self.accent)
            .disabled(pairing || code.count < 6)
            .listRowSeparator(.hidden)
        } header: {
            Text(CoachL10n.pick("Pair a watch", "צימוד שעון"))
        }
    }

    private static let pairSteps = [
        CoachL10n.pick("Install FORMA on your watch from Connect IQ.", "מתקינים את FORMA בשעון מ-Connect IQ."),
        CoachL10n.pick("Open it: the watch shows a 6-character code.", "פותחים אותה: השעון מציג קוד של 6 תווים."),
        CoachL10n.pick("Type the code here. The watch connects within a few seconds.", "מקלידים את הקוד כאן. השעון מתחבר תוך כמה שניות."),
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
            pairError = CoachL10n.pick("Codes have 6 letters and digits.", "לקוד יש 6 אותיות וספרות.")
            return
        }
        pairing = true
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                _ = try await API.shared.post("/api/watch/pairings/claim", ClaimBody(code: code, name: trimmed.isEmpty ? nil : trimmed), as: ClaimResult.self)
                code = ""
                name = ""
                Toaster.shared.show(CoachL10n.pick("Code accepted. Your watch finishes pairing in a few seconds.", "הקוד התקבל. השעון יסיים את הצימוד בעוד כמה שניות."))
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
        case "code_invalid": return CoachL10n.pick("Codes have 6 letters and digits.", "לקוד יש 6 אותיות וספרות.")
        case "code_not_found": return CoachL10n.pick("No watch is showing that code. Check it, or open FORMA on the watch for a new one.", "אף שעון לא מציג את הקוד הזה. בדקו אותו, או פתחו את FORMA בשעון לקוד חדש.")
        case "too_many_devices": return CoachL10n.pick("You have 5 watches paired. Revoke one first.", "יש לכם 5 שעונים מצומדים. בטלו אחד קודם.")
        case "name_invalid": return CoachL10n.pick("Use up to 40 characters for the name.", "עד 40 תווים לשם.")
        default: return e.message
        }
    }

    // MARK: Devices and results

    private func lastSeen(_ d: Date?) -> String {
        guard let d else { return CoachL10n.pick("Not seen yet", "עדיין לא נראה") }
        if Date.now.timeIntervalSince(d) < 120 { return CoachL10n.pick("Active now", "פעיל עכשיו") }
        return CoachL10n.pick("Seen \(d.formatted(.relative(presentation: .named)))", "נראה \(d.formatted(.relative(presentation: .named)))")
    }

    @ViewBuilder private func devicesSection(_ devices: [WatchDeviceInfo]) -> some View {
        let active = devices.filter { $0.state == "Active" }
        let revoked = devices.filter { $0.state == "Revoked" }
        Section {
            if active.isEmpty { Text(CoachL10n.pick("No watches paired yet.", "עדיין אין שעונים מצומדים.")).foregroundStyle(.secondary) }
            ForEach(active) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.name).font(.headline)
                    Text([d.model, lastSeen(d.lastSeenAt), d.appVersion.map { "v\($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: "····\(d.tokenLast4)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button(CoachL10n.pick("Revoke", "ביטול גישה"), role: .destructive) { revoking = d }
                }
                .contextMenu {
                    Button(CoachL10n.pick("Revoke", "ביטול גישה"), role: .destructive) { revoking = d }
                }
            }
        } header: {
            Text(CoachL10n.pick("Watches", "שעונים"))
        } footer: {
            if !revoked.isEmpty { Text(CoachL10n.pick("Revoked: \(revoked.map(\.name).joined(separator: ", "))", "בוטל: \(revoked.map(\.name).joined(separator: ", "))")) }
        }
    }

    private static func sportName(_ sport: String) -> String {
        switch sport {
        case "run": return CoachL10n.pick("Run", "ריצה")
        case "ride": return CoachL10n.pick("Ride", "רכיבה")
        case "basketball": return CoachL10n.pick("Basketball", "כדורסל")
        case "strength": return CoachL10n.pick("Strength", "כוח")
        case "mobility": return CoachL10n.pick("Mobility", "מוביליטי")
        default: return CoachL10n.pick("Session", "אימון")
        }
    }

    private static func resultState(_ state: String) -> (String, Color) {
        switch state {
        case "Applied": return (CoachL10n.pick("Saved", "נשמר"), Theme.ok)
        case "Stored": return (CoachL10n.pick("Waiting", "ממתין"), CoachStyle.load)
        default: return (CoachL10n.pick("Not matched", "לא הותאם"), .secondary)
        }
    }

    private static func noteText(_ note: String) -> String {
        switch note {
        case "waiting_for_run": return CoachL10n.pick("Waiting for the run to sync from Garmin", "ממתין שהריצה תסתנכרן מ-Garmin")
        case "waiting_for_ride": return CoachL10n.pick("Waiting for the ride to sync from Garmin", "ממתין שהרכיבה תסתנכרן מ-Garmin")
        case "run_never_synced": return CoachL10n.pick("The run never arrived from Garmin", "הריצה לא הגיעה מ-Garmin")
        case "already_logged": return CoachL10n.pick("This session was already logged", "האימון הזה כבר נרשם")
        case "session_not_found": return CoachL10n.pick("The session was moved or removed", "האימון הוזז או נמחק")
        default: return note
        }
    }

    @ViewBuilder private func resultsSection(_ results: [WatchResultInfo]) -> some View {
        Section(CoachL10n.pick("From the watch", "מהשעון")) {
            if results.isEmpty { Text(CoachL10n.pick("Sessions you finish on the watch appear here.", "אימונים שמסיימים בשעון יופיעו כאן.")).foregroundStyle(.secondary) }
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
        case "intervals_key_rejected", "key_rejected": return CoachL10n.pick("intervals.icu rejected this API key or athlete id.", "intervals.icu דחה את מפתח ה-API או את מזהה הספורטאי.")
        case "athlete_invalid": return CoachL10n.pick("The athlete id looks like i123456.", "מזהה הספורטאי נראה כמו i123456.")
        case "key_invalid": return CoachL10n.pick("That doesn't look like an intervals.icu API key.", "זה לא נראה כמו מפתח API של intervals.icu.")
        case "intervals_rate_limited", "rate_limited": return CoachL10n.pick("intervals.icu asked us to slow down. Try again in a minute.", "intervals.icu ביקש להאט. נסו שוב בעוד דקה.")
        case "intervals_key_needed": return CoachL10n.pick("Paste a new API key first.", "קודם מדביקים מפתח API חדש.")
        case "key_unreadable": return CoachL10n.pick("The stored key can't be read. Paste it again.", "המפתח השמור לא קריא: הדביקו אותו שוב.")
        default: return CoachL10n.pick("Couldn't reach intervals.icu. Try again shortly.", "אין חיבור ל-intervals.icu. נסו שוב.")
        }
    }

    private static func intervalsStateName(_ state: String?) -> (String, Color) {
        switch state {
        case "Connected": return (CoachL10n.pick("Connected", "מחובר"), Theme.ok)
        case "Revoked": return (CoachL10n.pick("Key rejected", "המפתח נדחה"), Theme.urgent)
        default: return (CoachL10n.pick("Having trouble", "יש בעיה"), CoachStyle.load)
        }
    }

    @ViewBuilder private func intervalsSection(_ s: IntervalsStatusInfo) -> some View {
        Section {
            Text(CoachL10n.pick("Puts your planned runs and rides on your Garmin calendar as structured workouts, through intervals.icu.", "מעביר את הריצות והרכיבות המתוכננות ללוח של ה-Garmin כאימונים מובנים, דרך intervals.icu."))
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
                LabeledContent(CoachL10n.pick("Last sync", "סנכרון אחרון"), value: s.lastSyncAt?.formatted(.dateTime.day().month(.abbreviated).hour().minute()) ?? "–")
                Text(CoachL10n.pick("\(s.synced) synced · \(s.pending) waiting · \(s.failed) failed · next \(s.pushDays) days", "\(s.synced) מסונכרנים · \(s.pending) ממתינים · \(s.failed) נכשלו · \(s.pushDays) הימים הבאים")).font(.footnote).foregroundStyle(.secondary)
                ForEach(s.upcoming.prefix(5), id: \.self) { e in
                    LabeledContent(e.name, value: e.date).font(.footnote)
                }
                if let err = s.lastError { Text(Self.intervalsError(err)).font(.footnote).foregroundStyle(Theme.urgent) }
                if s.state != "Revoked" {
                    Button {
                        Task { await Toaster.shared.run(CoachL10n.pick("Sync started", "הסנכרון התחיל")) { try await API.shared.post("/api/watch/intervals/sync") } }
                    } label: {
                        HStack {
                            Label(CoachL10n.pick("Sync now", "סנכרון עכשיו"), systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if s.syncRequested { ProgressView() }
                        }
                    }
                    .disabled(s.syncRequested)
                }
                Button { testIntervals() } label: {
                    HStack {
                        Label(CoachL10n.pick("Test connection", "בדיקת חיבור"), systemImage: "checkmark.seal")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing)
                Button(CoachL10n.pick("Disconnect", "ניתוק"), role: .destructive) { confirmDisconnect = true }
            }
            if !s.connected || s.state == "Revoked" || editingKey {
                ForEach(Array(Self.intervalsSteps.enumerated()), id: \.offset) { i, step in stepRow(i, step) }
                SecureField(CoachL10n.pick("API key", "מפתח API"), text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                TextField(CoachL10n.pick("Athlete id (i123456)", "מזהה ספורטאי (i123456)"), text: $athleteId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                if let keyError { Text(keyError).font(.footnote).foregroundStyle(Theme.urgent) }
                Button { saveIntervals() } label: {
                    Group { if saving { ProgressView().tint(.white) } else { Text(CoachL10n.pick("Connect", "חיבור")).font(.headline) } }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Self.accent)
                .disabled(saving || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 || athleteId.isEmpty)
                .listRowSeparator(.hidden)
            } else {
                Button { athleteId = s.athleteId ?? ""; editingKey = true } label: { Label(CoachL10n.pick("Replace key", "החלפת מפתח"), systemImage: "key") }
            }
            Label(CoachL10n.pick("Strength and basketball stay in the FORMA watch app: intervals.icu can't carry exercise names, reps or makes.", "אימוני כוח וכדורסל נשארים באפליקציית השעון של FORMA: intervals.icu לא מעביר שמות תרגילים, חזרות או קליעות."), systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "intervals.icu")
        }
    }

    private static let intervalsSteps = [
        CoachL10n.pick("Create a free account at intervals.icu, connect Garmin Connect there and turn on sending planned workouts to Garmin.", "פותחים חשבון חינמי ב-intervals.icu, מחברים שם את Garmin Connect ומפעילים שליחת אימונים מתוכננים ל-Garmin."),
        CoachL10n.pick("In intervals.icu open Settings → Developer Settings and copy your API key and athlete id.", "ב-intervals.icu פותחים Settings ← Developer Settings ומעתיקים את מפתח ה-API ואת מזהה הספורטאי."),
        CoachL10n.pick("Paste both here.", "מדביקים את שניהם כאן."),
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
                Toaster.shared.show(CoachL10n.pick("intervals.icu accepted the key", "intervals.icu קיבל את המפתח"))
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
                if r.ok { Toaster.shared.show(CoachL10n.pick("intervals.icu accepted the key", "intervals.icu קיבל את המפתח")) }
                else { Toaster.shared.show(CoachL10n.pick("Test failed: \(Self.intervalsError(r.error ?? "unreachable"))", "הבדיקה נכשלה: \(Self.intervalsError(r.error ?? "unreachable"))"), error: true) }
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            testing = false
        }
    }
}
