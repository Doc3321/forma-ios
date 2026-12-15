import SwiftUI
import UIKit

/// The More tab: profile header, links to the other areas (Studio, Body, Friends, Notifications, Connections, Media),
/// quick preferences (units, language, Apple Health) and every settings screen, then sign out.
struct MoreView: View {
    @State private var profile = Resource<MoreProfile>("/api/users/me/profile")
    @State private var access = Resource<MoreMediaAccess>("/api/admin/movements/access")
    @State private var requests = Resource<[MoreFriendRequest]>("/api/friends/requests")
    @State private var session = Session.shared
    @State private var health = HealthSync.shared
    @State private var confirmSignOut = false
    @State private var signingOut = false
    @State private var enablingHealth = false
    @State private var coach = CoachAvailability.shared
    @State private var setup = CoachSetupStatus.shared
    @State private var setupOpen = false
    @State private var newGoal = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    MoreAvatar(name: session.me?.displayName ?? "?", size: 56, gradient: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.me?.displayName ?? " ").font(.title3.weight(.semibold)).lineLimit(1)
                        Text(session.me?.email ?? " ").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }

            if let e = profile.error, profile.value == nil {
                Section { ErrorBanner(text: e) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }

            Section {
                NavigationLink { MoreStudioView() } label: { MoreIconRow(title: "Social Studio", symbol: "sparkles", tint: Color(red: 1, green: 0.22, blue: 0.37)) }
                NavigationLink { BodyView() } label: { MoreIconRow(title: "Body", symbol: "ruler", tint: Theme.food) }
                NavigationLink { MoreFriendsView() } label: {
                    MoreIconRow(title: "Friends", symbol: "person.2.fill", tint: Color(red: 1, green: 0.62, blue: 0.04))
                        .badge(requests.value?.count ?? 0)
                }
                NavigationLink { TodayNotificationsView() } label: { MoreIconRow(title: "Notifications", symbol: "bell.fill", tint: Theme.urgent) }
                NavigationLink { MoreConnectionsView() } label: { MoreIconRow(title: "Connections", symbol: "link", tint: Color(red: 0.99, green: 0.30, blue: 0.01)) }
                if access.value?.isAdmin == true {
                    NavigationLink { MoreMediaView() } label: { MoreIconRow(title: "Demonstration media", symbol: "film.stack", tint: Color(red: 0.35, green: 0.34, blue: 0.84)) }
                }
            }

            Section {
                Picker(selection: unitsBinding) {
                    Text("Metric").tag("Metric")
                    Text("Imperial").tag("Imperial")
                } label: { MoreIconRow(title: "Units", symbol: "scalemass", tint: .gray) }
                Picker(selection: localeBinding) {
                    Text("English").tag("en")
                    Text(verbatim: "עברית").tag("he")
                } label: { MoreIconRow(title: "Language", symbol: "globe", tint: Theme.run) }
                Toggle(isOn: healthBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        MoreIconRow(title: "Apple Health", symbol: "heart.fill", tint: Color(red: 1, green: 0.18, blue: 0.33))
                        if !health.available {
                            Text("Health isn't available on this device.").font(.caption).foregroundStyle(.secondary)
                        } else if health.enabled, let last = health.lastSync {
                            Text("Steps synced \(last.ago)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(enablingHealth || !health.available)
                .accessibilityIdentifier("more.health")
            } header: {
                Text("Preferences")
            } footer: {
                Text("Steps, workouts and weight from Apple Health (iPhone and Watch) flow into FORMA; finished FORMA sessions are saved back.")
            }

            if coach.available {
                Section {
                    Button { setupOpen = true } label: {
                        MoreIconRowPlain(title: setup.onboarded == false ? CoachL10n.pick("Finish setting up your plan", "לסיים להגדיר את התוכנית") : CoachL10n.pick("Redo setup", "להגדיר מחדש"),
                                    symbol: setup.onboarded == false ? "sparkles" : "arrow.counterclockwise", tint: CoachStyle.accent)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("more.redoSetup")
                    Button { newGoal = true } label: {
                        MoreIconRowPlain(title: CoachL10n.pick("New goal", "מטרה חדשה"), symbol: "target", tint: Theme.accent)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("more.newGoal")
                } header: {
                    Text(CoachL10n.pick("Your plan", "התוכנית שלך"))
                } footer: {
                    Text(CoachL10n.pick("Redo setup starts from your current answers; nothing changes until you confirm the new plan.",
                                        "ההגדרה מחדש מתחילה מהתשובות הנוכחיות; שום דבר לא משתנה עד שמאשרים את התוכנית החדשה."))
                }
            }

            Section("Settings") {
                NavigationLink { MoreProfileView() } label: { MoreIconRow(title: "Profile & goals", symbol: "person.crop.circle", tint: Theme.accent) }
                NavigationLink { MoreTrainingPrefsView() } label: { MoreIconRow(title: "Training suggestions", symbol: "chart.line.uptrend.xyaxis", tint: Theme.strength) }
                if coach.available {
                    NavigationLink { CoachSettingsView() } label: { MoreIconRow(title: "Coach", symbol: "bubble.left.and.text.bubble.right.fill", tint: CoachStyle.accent) }
                }
                NavigationLink { MoreSharingView() } label: { MoreIconRow(title: "Sharing with friends", symbol: "hand.raised.fill", tint: Theme.ride) }
                NavigationLink { MoreSecurityView() } label: { MoreIconRow(title: "Password & passkeys", symbol: "key.fill", tint: .gray) }
                NavigationLink { MoreJarvisView() } label: { MoreIconRow(title: "Connect to Jarvis", symbol: "cpu", tint: Theme.accent) }
                NavigationLink { MoreAccountView() } label: { MoreIconRow(title: "Account & data", symbol: "externaldrive.fill", tint: .gray) }
            }

            Section {
                Button(role: .destructive) { confirmSignOut = true } label: {
                    HStack {
                        Spacer()
                        if signingOut { ProgressView() } else { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
                        Spacer()
                    }
                }
                .disabled(signingOut)
                .accessibilityIdentifier("more.signOut")
            }
        }
        .navigationTitle("More")
        .fullScreenCover(isPresented: $setupOpen, onDismiss: { Task { await setup.load() } }) {
            CoachOnboardingView(redo: setup.onboarded == true) { Task { await setup.load() } }
        }
        .sheet(isPresented: $newGoal) { NewGoalFlow { Task { await setup.load() } } }
        .task { await setup.load() }
        .live(every: 60) {
            await profile.load()
            await access.load()
            await requests.load()
            await coach.check()
        }
        .confirmationDialog("Sign out of FORMA?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { signOut() }
        }
    }

    private var unitsBinding: Binding<String> {
        Binding(get: { profile.value?.units ?? session.me?.units ?? "Metric" }, set: { v in
            guard var p = profile.value, p.units != v else { return }
            p.units = v
            MoreProfileSaver.save(p)
        })
    }

    private var localeBinding: Binding<String> {
        Binding(get: { profile.value?.locale ?? session.me?.locale ?? "en" }, set: { v in
            guard var p = profile.value, p.locale != v else { return }
            p.locale = v
            MoreProfileSaver.save(p)
        })
    }

    private var healthBinding: Binding<Bool> {
        Binding(get: { health.enabled }, set: { on in
            if on {
                enablingHealth = true
                Task {
                    let ok = await HealthSync.shared.enable()
                    enablingHealth = false
                    if ok {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        Toaster.shared.show("Apple Health connected")
                        Refresh.shared.bump()
                    } else {
                        Toaster.shared.show("Couldn't connect Apple Health.", error: true)
                    }
                }
            } else {
                HealthSync.shared.enabled = false
            }
        })
    }

    private func signOut() {
        signingOut = true
        Task {
            await PushRegistrar.shared.unregister()  // needs the session, so before logging out
            try? await API.shared.post("/api/auth/logout")
            API.shared.signOutLocally()
            signingOut = false
            NotificationCenter.default.post(name: .formaSignedOut, object: nil)
        }
    }
}

/// Saves the full profile and reloads the session (units and language follow it everywhere).
enum MoreProfileSaver {
    @MainActor static func save(_ p: MoreProfile, message: String = "Saved") {
        Task {
            await Toaster.shared.run(message) {
                _ = try await API.shared.put("/api/users/me/profile", p, as: MoreProfile.self)
                await Session.shared.load()
            }
        }
    }
}

// MARK: - Shared row pieces

struct MoreIconRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let tint: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(tint.gradient, in: .rect(cornerRadius: 7, style: .continuous))
        }
    }
}

struct MoreAvatar: View {
    let name: String
    var size: CGFloat = 36
    var gradient = false
    var highlight = false

    var body: some View {
        Text(MoreText.initial(name))
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(gradient || highlight ? .white : .primary)
            .frame(width: size, height: size)
            .background {
                if gradient {
                    Circle().fill(LinearGradient(colors: [Color(red: 0.2, green: 0.78, blue: 0.35), Theme.run], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().fill(highlight ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.secondary.opacity(0.18)))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Profile & goals

struct MoreProfileView: View {
    @State private var profile = Resource<MoreProfile>("/api/users/me/profile")
    @State private var form: MoreProfile?
    @State private var goals = ""
    @State private var height = ""
    @State private var weeklyGoal = ""
    @State private var targetWeight = ""
    @State private var maxHr = ""
    @State private var restingHr = ""
    @State private var hasBirth = false
    @State private var birth = Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        Form {
            if let form {
                Section("Goals") {
                    TextField("What are you training for?", text: $goals, axis: .vertical)
                        .lineLimit(3...8)
                    Picker("Experience", selection: Binding(get: { form.experience }, set: { self.form?.experience = $0 })) {
                        Text("Beginner").tag("Beginner")
                        Text("Intermediate").tag("Intermediate")
                        Text("Advanced").tag("Advanced")
                    }
                }
                Section("Body") {
                    MoreNumberField(title: "Height", unit: "cm", text: $height, decimal: true)
                    Toggle("Birth date", isOn: $hasBirth)
                    if hasBirth {
                        DatePicker("Born", selection: $birth, in: ...Date(), displayedComponents: .date)
                    }
                    MoreNumberField(title: "Target weight", unit: Units.weightUnit, text: $targetWeight, decimal: true)
                }
                Section {
                    MoreNumberField(title: "Weekly workout goal", unit: "per week", text: $weeklyGoal, decimal: false)
                    MoreNumberField(title: "Max heart rate", unit: "bpm", text: $maxHr, decimal: false, placeholder: "Auto")
                    MoreNumberField(title: "Resting heart rate", unit: "bpm", text: $restingHr, decimal: false, placeholder: "–")
                } header: {
                    Text("Training")
                } footer: {
                    Text("Max and resting heart rate set your heart-rate zones. Leave max empty to estimate it from your age.")
                }
                if let error { Section { Text(error).foregroundStyle(Theme.urgent).font(.footnote) } }
            } else if let e = profile.error {
                ErrorBanner(text: e)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Profile & goals")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(form == nil || saving)
            }
        }
        .task {
            await profile.load()
            if let p = profile.value, form == nil { fill(p) }
        }
    }

    private func fill(_ p: MoreProfile) {
        form = p
        goals = p.goals ?? ""
        height = p.heightCm.map { Units.trim($0, 1) } ?? ""
        weeklyGoal = p.weeklyWorkoutGoal.map(String.init) ?? ""
        targetWeight = p.targetWeightKg.map { Units.trim(Units.fromKg($0), 1) } ?? ""
        maxHr = p.maxHeartRate.map(String.init) ?? ""
        restingHr = p.restingHeartRate.map(String.init) ?? ""
        if let b = p.birthDate, let d = DateOnly.parse(b) { hasBirth = true; birth = d }
    }

    private static func num(_ s: String) -> Double? { Double(s.trimmed.replacingOccurrences(of: ",", with: ".")) }

    private func save() {
        guard var p = form else { return }
        error = nil
        p.goals = goals.trimmed.isEmpty ? nil : String(goals.trimmed.prefix(2000))
        p.heightCm = Self.num(height)
        p.weeklyWorkoutGoal = Self.num(weeklyGoal).map { Int($0) }
        p.targetWeightKg = Self.num(targetWeight).map { (Units.toKg($0) * 10).rounded() / 10 }
        p.maxHeartRate = Self.num(maxHr).map { Int($0) }
        p.restingHeartRate = Self.num(restingHr).map { Int($0) }
        p.birthDate = hasBirth ? DateOnly.string(birth) : nil
        if let h = p.heightCm, !(80...260).contains(h) { error = "Height must be between 80 and 260 cm."; return }
        if let g = p.weeklyWorkoutGoal, !(1...14).contains(g) { error = "Weekly goal must be between 1 and 14."; return }
        if let m = p.maxHeartRate, let r = p.restingHeartRate, r >= m - 20 { error = "Resting heart rate must be well below max heart rate."; return }
        saving = true
        Task {
            do {
                let saved = try await API.shared.put("/api/users/me/profile", p, as: MoreProfile.self)
                fill(saved)
                await Session.shared.load()
                Toaster.shared.show("Saved")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch let e as APIError {
                error = e.fields.values.first?.first ?? e.message
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

struct MoreNumberField: View {
    let title: LocalizedStringKey
    let unit: String
    @Binding var text: String
    var decimal = true
    var placeholder = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField(placeholder, text: $text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            Text(unit).foregroundStyle(.secondary).font(.subheadline)
        }
    }
}

// MARK: - Training suggestions

struct MoreTrainingPrefsView: View {
    @State private var prefs = Resource<MoreTrainingPrefs>("/api/users/me/training-preferences")

    private var steps: [Double] { Units.imperial ? [2.5, 5, 10] : [1, 1.25, 2.5, 5] }

    var body: some View {
        Form {
            if let p = prefs.value {
                Section {
                    Toggle(isOn: Binding(get: { p.progressionSuggestions }, set: { v in var n = p; n.progressionSuggestions = v; save(n) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Progression suggestions")
                            Text("Suggest the next weight or reps from your last session.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if p.progressionSuggestions {
                        Picker("Weight step", selection: Binding(get: { currentStep(p) }, set: { v in
                            var n = p
                            n.progressionIncrementKg = v.map { (Units.toKg($0) * 1000).rounded() / 1000 }
                            save(n)
                        })) {
                            Text("By equipment").tag(Double?.none)
                            ForEach(steps, id: \.self) { s in Text("\(Units.trim(s, 2)) \(Units.weightUnit)").tag(Double?.some(s)) }
                        }
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { p.askReadiness }, set: { v in var n = p; n.askReadiness = v; save(n) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Readiness check-in")
                            Text("Ask how you feel before a session and adjust the plan.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if let e = prefs.error {
                ErrorBanner(text: e)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Training suggestions")
        .live(prefs, every: 120)
    }

    private func currentStep(_ p: MoreTrainingPrefs) -> Double? {
        guard let kg = p.progressionIncrementKg else { return nil }
        let shown = Units.fromKg(kg)
        return steps.min(by: { abs($0 - shown) < abs($1 - shown) }).flatMap { abs($0 - shown) < 0.05 ? $0 : nil }
    }

    private func save(_ p: MoreTrainingPrefs) {
        Task { await Toaster.shared.run(nil) { _ = try await API.shared.put("/api/users/me/training-preferences", p, as: MoreTrainingPrefs.self) } }
    }
}

// MARK: - Sharing (privacy)

struct MoreSharingView: View {
    @State private var profile = Resource<MoreProfile>("/api/users/me/profile")

    var body: some View {
        Form {
            if let p = profile.value {
                Section {
                    Toggle("Share personal records", isOn: Binding(get: { p.sharePersonalRecords }, set: { v in var n = p; n.sharePersonalRecords = v; MoreProfileSaver.save(n) }))
                    Toggle("Share workouts", isOn: Binding(get: { p.shareWorkoutActivity }, set: { v in var n = p; n.shareWorkoutActivity = v; MoreProfileSaver.save(n) }))
                    Toggle("Share runs", isOn: Binding(get: { p.shareRunningActivity }, set: { v in var n = p; n.shareRunningActivity = v; MoreProfileSaver.save(n) }))
                } footer: {
                    Text("Only accepted friends see what you share. Challenges always show your totals to the people in them.")
                }
            } else if let e = profile.error {
                ErrorBanner(text: e)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Sharing")
        .live(profile, every: 120)
    }
}

// MARK: - Password & passkeys

struct MoreSecurityView: View {
    @State private var passkeys = Resource<[MorePasskey]>("/api/auth/passkeys")
    @State private var current = ""
    @State private var next = ""
    @State private var busy = false
    @State private var removing: MorePasskey?
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                SecureField("Current password", text: $current).textContentType(.password)
                SecureField("New password (10+ characters)", text: $next).textContentType(.newPassword)
                Button {
                    change()
                } label: {
                    if busy { ProgressView() } else { Text("Change password") }
                }
                .disabled(busy || current.isEmpty || next.count < 10)
            } header: {
                Text("Change password")
            }

            Section {
                if let list = passkeys.value {
                    if list.isEmpty {
                        Text("No passkeys yet.").foregroundStyle(.secondary)
                    }
                    ForEach(list) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            if let d = p.createdAt { Text(d.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary) }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { removing = p }
                        }
                        .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { removing = p } }
                    }
                } else if let e = passkeys.error {
                    Text(e).foregroundStyle(.secondary)
                }
                Button(action: addPasskey) {
                    if adding { ProgressView() } else { Label("Add a passkey on this iPhone", systemImage: "faceid") }
                }
                .disabled(adding || Config.demo)
            } header: {
                Text("Passkeys")
            } footer: {
                Text("Sign in with Face ID or Touch ID instead of a password. Passkeys sync with iCloud Keychain to your other Apple devices.")
            }
        }
        .navigationTitle("Password & passkeys")
        .live(passkeys, every: 120)
        .confirmationDialog("Remove this passkey?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let p = removing else { return }
                let id = p.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? p.id
                Task { await Toaster.shared.run("Passkey removed") { try await API.shared.delete("/api/auth/passkeys/\(id)") } }
            }
        }
    }

    private struct Change: Encodable { let currentPassword: String; let newPassword: String }

    private func addPasskey() {
        adding = true
        Task {
            do {
                _ = try await Passkeys.register(name: UIDevice.current.model)
                Toaster.shared.show("Passkey added")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                await passkeys.load()
            } catch {
                if let m = Passkeys.message(for: error) {
                    Toaster.shared.show(m, error: true)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
            adding = false
        }
    }

    private func change() {
        busy = true
        let body = Change(currentPassword: current, newPassword: next)
        Task {
            do {
                try await API.shared.post("/api/auth/change-password", body)
                current = ""
                next = ""
                Toaster.shared.show("Password changed")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch let e as APIError {
                Toaster.shared.show(e.fields.values.first?.first ?? e.message, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            busy = false
        }
    }
}

// MARK: - Jarvis access tokens

struct MoreJarvisView: View {
    @State private var tokens = Resource<[MoreAccessToken]>("/api/access-tokens")
    @State private var name = "Jarvis"
    @State private var allowWrite = false
    @State private var expiry: Int? = nil
    @State private var created: MoreCreatedToken?
    @State private var busy = false
    @State private var error: String?
    @State private var revoking: MoreAccessToken?

    var body: some View {
        Form {
            Section {
                Text("Let your Jarvis assistant read your training, food and body data (and log for you, if you allow it) with a personal access token.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let created {
                Section {
                    MoreCopyRow(value: created.token, monospaced: true)
                    MoreCopyRow(value: Config.baseURL.absoluteString, monospaced: true)
                    Button("Done") { self.created = nil }
                } header: {
                    Text("Token created")
                } footer: {
                    Text("Copy it now: it's shown only once. Give Jarvis the token and the app address above.")
                }
            } else {
                Section("New token") {
                    TextField("Name", text: $name)
                    Toggle(isOn: $allowWrite) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Allow logging")
                            Text("Jarvis can add body measurements and other entries.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker("Expires", selection: $expiry) {
                        Text("Never").tag(Int?.none)
                        ForEach([30, 90, 365], id: \.self) { d in Text("In \(d) days").tag(Int?.some(d)) }
                    }
                    if let error { Text(error).foregroundStyle(Theme.urgent).font(.footnote) }
                    Button { create() } label: { if busy { ProgressView() } else { Text("Create token") } }
                        .disabled(busy || name.trimmed.isEmpty)
                }
            }
            if let list = tokens.value, !list.isEmpty {
                Section("Tokens") {
                    ForEach(list) { t in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(t.name).font(.body.weight(.medium)).lineLimit(1)
                                StatusPill(text: t.status.capitalized, color: t.status == "active" ? Theme.ok : t.status == "revoked" ? Theme.urgent : .secondary)
                                StatusPill(text: t.scopes.contains("write") ? "Read & log" : "Read only")
                            }
                            Text(verbatim: "\(t.prefix)…").font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(detail(t)).font(.caption).foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            if t.status == "active" { Button("Revoke", role: .destructive) { revoking = t } }
                        }
                    }
                }
            }
        }
        .navigationTitle("Connect to Jarvis")
        .live(tokens, every: 60)
        .confirmationDialog("Revoke this token? Jarvis loses access immediately.", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }), titleVisibility: .visible) {
            Button("Revoke", role: .destructive) {
                guard let t = revoking else { return }
                Task { await Toaster.shared.run("Token revoked") { try await API.shared.post("/api/access-tokens/\(t.id)/revoke") } }
            }
        }
    }

    private func detail(_ t: MoreAccessToken) -> String {
        var parts: [String] = []
        if let c = t.createdAt { parts.append(String(localized: "Created \(c.formatted(date: .abbreviated, time: .omitted))")) }
        parts.append(t.lastUsedAt.map { String(localized: "Last used \($0.ago)") } ?? String(localized: "Never used"))
        if let e = t.expiresAt { parts.append(String(localized: "Expires \(e.formatted(date: .abbreviated, time: .omitted))")) }
        return parts.joined(separator: " · ")
    }

    private struct Create: Encodable { let name: String; let scopes: [String]; let expiresInDays: Int?
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name); try c.encode(scopes, forKey: .scopes); try c.encode(expiresInDays, forKey: .expiresInDays)
        }
        enum CodingKeys: String, CodingKey { case name, scopes, expiresInDays }
    }

    private func create() {
        busy = true
        error = nil
        Task {
            do {
                created = try await API.shared.post("/api/access-tokens", Create(name: name.trimmed, scopes: allowWrite ? ["read", "write"] : ["read"], expiresInDays: expiry), as: MoreCreatedToken.self)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch let e as APIError {
                error = e.fields.values.first?.first ?? e.message
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

struct MoreCopyRow: View {
    let value: String
    var monospaced = false

    var body: some View {
        HStack {
            Text(verbatim: value)
                .font(monospaced ? .footnote.monospaced() : .body)
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer()
            Button {
                UIPasteboard.general.string = value
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Toaster.shared.show("Copied")
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Copy")
        }
    }
}

// MARK: - Account & data

struct MoreAccountView: View {
    @State private var exporting = false
    @State private var exportFile: MoreShareFile?
    @State private var password = ""
    @State private var confirmDelete = false
    @State private var deleting = false

    var body: some View {
        Form {
            Section {
                Button {
                    export()
                } label: {
                    HStack { Label("Export my data", systemImage: "square.and.arrow.up"); Spacer(); if exporting { ProgressView() } }
                }
                .disabled(exporting)
            } footer: {
                Text("Everything you've logged in FORMA, as one JSON file.")
            }
            Section {
                SecureField("Current password", text: $password).textContentType(.password)
                Button("Delete account", role: .destructive) { confirmDelete = true }
                    .disabled(deleting)
            } header: {
                Text("Delete account")
            } footer: {
                Text("Deletes your account and everything in it. This can't be undone. Accounts created with Google can leave the password empty.")
            }
        }
        .navigationTitle("Account & data")
        .sheet(item: $exportFile) { f in MoreActivitySheet(items: [f.url]).presentationDetents([.medium, .large]) }
        .confirmationDialog("Delete your account and all your data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { deleteAccount() }
        }
    }

    private func export() {
        exporting = true
        Task {
            do {
                let data = try await API.shared.send(API.shared.request("GET", "/api/export"))
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("forma-export.json")
                try data.write(to: url, options: .atomic)
                exportFile = MoreShareFile(url: url)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            exporting = false
        }
    }

    private struct Delete: Encodable {
        let password: String?
        func encode(to encoder: Encoder) throws { var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(password, forKey: .password) }
        enum CodingKeys: String, CodingKey { case password }
    }

    private func deleteAccount() {
        deleting = true
        Task {
            do {
                try await API.shared.post("/api/users/me/delete", Delete(password: password.isEmpty ? nil : password))
                API.shared.signOutLocally()
                NotificationCenter.default.post(name: .formaSignedOut, object: nil)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            deleting = false
        }
    }
}

/// A local file handed to the share sheet.
struct MoreShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// UIKit share sheet (files keep their name and PNG transparency).
struct MoreActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
