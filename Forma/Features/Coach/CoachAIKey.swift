import SwiftUI

// Settings → Coach: the owner's Anthropic key (web: components/coach/settings/ai-key-card.tsx). Write-only: the server only ever
// returns where the key comes from and its last four characters. GET/PUT/DELETE /api/coach/chat/key (owner only).

/// GET /api/coach/chat/key.
struct CoachAIKeyState: Decodable, Sendable, Hashable {
    var source: String          // settings | server | none
    var last4: String?
}

extension CoachAPI {
    struct AIKeyBody: Encodable, Sendable { var key: String }

    static func aiKey() async throws -> CoachAIKeyState { try await API.shared.get("/api/coach/chat/key") }
    static func saveAIKey(_ key: String) async throws -> CoachAIKeyState {
        try await API.shared.put("/api/coach/chat/key", AIKeyBody(key: key), as: CoachAIKeyState.self)
    }
    static func removeAIKey() async throws { try await API.shared.delete("/api/coach/chat/key") }
}

/// The key card as Form sections; used inside Settings → Coach and on its own screen (the chat's "Add key" link).
struct CoachAIKeySection: View {
    /// Called after a save or remove (the chat refreshes its AI status).
    var onChange: () -> Void = {}
    @State private var state: CoachAIKeyState?
    @State private var loaded = false
    @State private var editing = false
    @State private var value = ""
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

    var body: some View {
        Section {
            if !loaded {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Text(statusText).font(.subheadline).foregroundStyle(.secondary)
                if showForm {
                    Text(L("Your Anthropic API key turns on the coach chat and AI meal reading. Create one at console.anthropic.com → API Keys, set a monthly limit there, then paste it here.",
                           "מפתח ה-API של Anthropic מפעיל את הצ'אט עם המאמן וזיהוי ארוחות חכם. צרו מפתח ב-console.anthropic.com ← API Keys, הגדירו שם מגבלה חודשית, והדביקו אותו כאן."))
                        .font(.footnote).foregroundStyle(.secondary)
                    SecureField(L("Anthropic API key", "מפתח API של Anthropic"), text: $value, prompt: Text("sk-ant-…"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { save() }
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityIdentifier("coach.aiKey.input")
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent) }
                    Button {
                        save()
                    } label: {
                        if saving { ProgressView() } else { Text(L("Save key", "שמירת המפתח")) }
                    }
                    .disabled(value.trimmed.isEmpty || saving)
                    if editing {
                        Button(L("Cancel", "ביטול"), role: .cancel) { editing = false; value = ""; error = nil }
                    }
                } else {
                    Button(L("Replace key", "החלפת המפתח")) { editing = true; focused = true }
                    if state?.source == "settings" {
                        Button(L("Remove key", "הסרת המפתח"), role: .destructive) { remove() }.disabled(saving)
                    }
                }
            }
        } header: {
            Label(L("AI coach key", "מפתח למאמן החכם"), systemImage: "key.fill")
        } footer: {
            Label(L("Stored encrypted on your FORMA server. It's never shown again, only its last four characters.",
                    "נשמר מוצפן בשרת FORMA שלכם. הוא לא יוצג שוב, רק ארבעת התווים האחרונים."), systemImage: "checkmark.shield")
        }
        .task { await load() }
    }

    private var showForm: Bool { editing || state == nil || state?.source == "none" }

    private var statusText: String {
        if let s = state, let l4 = s.last4, !l4.isEmpty {
            if s.source == "settings" { return L("Active · key ending \(l4)", "פעיל · מפתח שמסתיים ב-\(l4)") }
            if s.source == "server" { return L("Using the server's key (ending \(l4)). A key saved here takes priority.", "בשימוש המפתח של השרת (מסתיים ב-\(l4)). מפתח שנשמר כאן קודם לו.") }
        }
        return L("No key yet: the chat is off, the rest of the coach works.", "עדיין אין מפתח: הצ'אט כבוי, שאר המאמן עובד.")
    }

    private func load() async {
        state = try? await CoachAPI.aiKey()
        loaded = true
    }

    private func save() {
        let key = value.trimmed
        guard !key.isEmpty, !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                state = try await CoachAPI.saveAIKey(key)
                value = ""
                editing = false
                Toaster.shared.show(L("Key saved. The AI coach is on.", "המפתח נשמר. המאמן החכם פעיל."))
                onChange()
            } catch let e as APIError {
                error = e.code == "invalid_key" ? L("That doesn't look like a complete Anthropic key (sk-ant-…).", "זה לא נראה כמו מפתח Anthropic שלם (sk-ant-…).")
                    : L("Couldn't save the key. Try again.", "לא הצלחנו לשמור את המפתח. נסו שוב.")
            } catch {
                self.error = L("Couldn't save the key. Try again.", "לא הצלחנו לשמור את המפתח. נסו שוב.")
            }
        }
    }

    private func remove() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await CoachAPI.removeAIKey()
                state = (try? await CoachAPI.aiKey()) ?? CoachAIKeyState(source: "none", last4: nil)
                Toaster.shared.show(L("Key removed.", "המפתח הוסר."))
                onChange()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}

/// The key on its own screen: the chat's AI-off banner links here ("Add key").
struct CoachAIKeyScreen: View {
    var onChange: () -> Void = {}
    var body: some View {
        Form { CoachAIKeySection(onChange: onChange) }
            .navigationTitle(CoachL10n.pick("AI coach key", "מפתח למאמן החכם"))
            .navigationBarTitleDisplayMode(.inline)
    }
}
