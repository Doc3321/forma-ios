import SwiftUI

/// Owner-only Garmin Personal API link (web: /coach/connect): paste the key and its expiry, test, sync now, disconnect.
/// The key is write-only: FORMA only ever shows its last four characters.
struct GarminConnectView: View {
    @State private var status = Resource<GarminStatus>("/api/garmin/status")
    @State private var apiKey = ""
    @State private var expires = Calendar.current.date(byAdding: .day, value: 364, to: .now) ?? .now
    @State private var editingKey = false
    @State private var saving = false
    @State private var testing = false
    @State private var formError: String?
    @State private var confirmDisconnect = false

    private static let accent = CoachStyle.accent

    var body: some View {
        List {
            if let s = status.value {
                if !s.available {
                    Text("The personal coach is available to this server's owner only.").foregroundStyle(.secondary)
                } else {
                    if s.connected { linkSection(s) }
                    if !s.connected || s.needsNewKey || editingKey { keySection } else {
                        Section { Button { editingKey = true } label: { Label("Replace key", systemImage: "key") } }
                    }
                    Section {
                        Label("The key is encrypted at rest and never shown again: only its last four characters. Personal API data is yours alone.", systemImage: "lock.shield")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else if let e = status.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Garmin")
        .live(status, every: (status.value?.backfilling ?? false) || (status.value?.syncRequested ?? false) ? 5 : 30)
        .confirmationDialog("Disconnect Garmin?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                Task { await Toaster.shared.run(String(localized: "Garmin disconnected. Synced history stays.")) { try await API.shared.delete("/api/garmin/") } }
            }
        } message: {
            Text("FORMA forgets the key. Everything already synced stays.")
        }
    }

    private func stateColor(_ state: String?) -> Color {
        switch state {
        case "Connected": return Theme.ok
        case "Revoked": return Theme.urgent
        default: return CoachStyle.load
        }
    }

    private func stateName(_ state: String?) -> String {
        switch state {
        case "Connected": return String(localized: "Connected")
        case "Expired": return String(localized: "Key expired")
        case "Revoked": return String(localized: "Key revoked")
        default: return String(localized: "Connection problem")
        }
    }

    private func stateHelp(_ state: String?) -> String {
        switch state {
        case "Connected": return String(localized: "Syncing activities and wellness automatically.")
        case "Expired": return String(localized: "The key reached its expiry date. Create a new one and paste it below.")
        case "Revoked": return String(localized: "Garmin no longer accepts this key. Create a new one and paste it below.")
        default: return String(localized: "Garmin hasn't answered for a while. FORMA keeps retrying with back-off.")
        }
    }

    static func errorText(_ code: String) -> String {
        switch code {
        case "key_invalid": return String(localized: "Paste the whole key (it is shown only once in Garmin Connect).")
        case "expiry_invalid": return String(localized: "Pick the key's expiry date, within the next year.")
        case "garmin_key_rejected", "key_rejected": return String(localized: "Garmin didn't accept this key. Check it was copied completely.")
        case "garmin_rate_limited", "rate_limited": return String(localized: "Garmin asked us to slow down. Try again in a few minutes.")
        case "key_expired": return String(localized: "The key has expired.")
        case "timeout": return String(localized: "Garmin timed out.")
        case "server_error": return String(localized: "Garmin server error.")
        case "forbidden": return String(localized: "Garmin refused one of the data types.")
        default: return String(localized: "Couldn't reach Garmin. Try again shortly.")
        }
    }

    private func when(_ d: Date?) -> String { d?.formatted(.dateTime.day().month(.abbreviated).hour().minute()) ?? "–" }

    @ViewBuilder private func linkSection(_ s: GarminStatus) -> some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "applewatch").font(.title3).foregroundStyle(Color(.systemBackground))
                    .frame(width: 44, height: 44).background(Color.primary, in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Garmin Connect").font(.headline)
                    if let last4 = s.keyLast4 { Text(verbatim: "····\(last4)").font(.subheadline.monospaced()).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(stateName(s.state)).font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .foregroundStyle(stateColor(s.state))
                    .background(stateColor(s.state).opacity(0.15), in: .capsule)
            }
            Text(stateHelp(s.state)).font(.subheadline).foregroundStyle(.secondary)
            if s.expiringSoon && s.state == "Connected" {
                Label(String(localized: "Expires in \(s.expiresInDays ?? 0) days. Create a new key in Garmin Connect and paste it here."), systemImage: "calendar.badge.exclamationmark")
                    .font(.subheadline).foregroundStyle(CoachStyle.load)
            }
            LabeledContent("Activities synced", value: when(s.lastActivitySyncAt))
            LabeledContent("Wellness synced", value: when(s.lastWellnessSyncAt))
            LabeledContent("History", value: s.backfill == "Done" ? String(localized: "Complete") : String(localized: "Importing, now at \(s.backfillReachedDate ?? "…")"))
            if let exp = s.keyExpiresOn { LabeledContent("Key expires", value: "\(CoachStyle.day(exp)) · \(s.expiresInDays ?? 0)d") }
            Text("\(s.activitiesStored) activities, \(s.nightsStored) nights · \(s.importedActivities) new to FORMA").font(.footnote).foregroundStyle(.secondary)
            if let err = s.lastError { Text(Self.errorText(err)).font(.footnote).foregroundStyle(Theme.urgent) }
            if !s.needsNewKey {
                Button {
                    Task { await Toaster.shared.run(String(localized: "Sync started")) { try await API.shared.post("/api/garmin/sync") } }
                } label: {
                    HStack {
                        Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if s.syncRequested { ProgressView() }
                    }
                }
                .disabled(s.syncRequested)
            }
            Button { test() } label: {
                HStack {
                    Label("Test connection", systemImage: "checkmark.seal")
                    Spacer()
                    if testing { ProgressView() }
                }
            }
            .disabled(testing)
            Button("Disconnect", role: .destructive) { confirmDisconnect = true }
        }
    }

    private var keySection: some View {
        Section {
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(i + 1)").font(.caption.bold())
                        .frame(width: 24, height: 24)
                        .background(Color.secondary.opacity(0.15), in: .circle)
                    Text(step).font(.subheadline)
                }
            }
            SecureField("Personal API key", text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            DatePicker("Key expires on", selection: $expires,
                       in: (Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)...(Calendar.current.date(byAdding: .day, value: 366, to: .now) ?? .now),
                       displayedComponents: .date)
            if let formError { Text(formError).font(.footnote).foregroundStyle(Theme.urgent) }
            Button { save() } label: {
                Group { if saving { ProgressView().tint(.white) } else { Text("Save and connect").font(.headline) } }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(Self.accent)
            .disabled(saving || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).count < 16)
            .listRowSeparator(.hidden)
        } header: {
            Text("Garmin Connect Personal API")
        }
    }

    private static let steps = [
        String(localized: "Open Garmin Connect on the web → Settings → Personal API (or the developer page Garmin linked you to)."),
        String(localized: "Create a key with a 1-year expiry. Copy it: Garmin shows it only once."),
        String(localized: "Paste it here with the expiry date, then Save. FORMA checks it with Garmin before storing it, encrypted."),
    ]

    private static func dateOnly(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private func save() {
        saving = true
        formError = nil
        let body = GarminKeyBody(apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines), expiresOn: Self.dateOnly(expires))
        Task {
            do {
                _ = try await API.shared.put("/api/garmin/key", body, as: GarminStatus.self)
                apiKey = ""
                editingKey = false
                Toaster.shared.show(String(localized: "Garmin accepted the key"))
                Refresh.shared.bump()
            } catch {
                formError = error.localizedDescription
            }
            saving = false
        }
    }

    private func test() {
        testing = true
        Task {
            do {
                let r = try await API.shared.post("/api/garmin/test", as: GarminTestResult.self)
                if r.ok { Toaster.shared.show(String(localized: "Garmin accepted the key")) }
                else { Toaster.shared.show(String(localized: "Test failed: \(Self.errorText(r.error ?? "unreachable"))"), error: true) }
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            testing = false
        }
    }
}
