import SwiftUI

// Settings → Coach: the owner's Anthropic key (web: components/coach/settings/ai-key-card.tsx). Write-only: the server only ever
// returns where the key comes from and its last four characters. GET/PUT/DELETE /api/coach/chat/key: the owner's server key, or each other user's own.

/// GET /api/coach/chat/key.
struct CoachAIKeyState: Decodable, Sendable, Hashable {
    var source: String          // settings | server | none
    var last4: String?
    /// False for everyone but the server's owner: their key is their own and only runs their AI.
    var owner: Bool? = nil
    /// The owner's name (sent to everyone else), for "not sure? Message …".
    var ownerName: String? = nil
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
                    if state?.owner == false {
                        friendGuide
                    } else {
                        Text(L("Your Anthropic API key turns on the coach chat and AI meal reading. Create one at console.anthropic.com → API Keys, set a monthly limit there, then paste it here.",
                               "מפתח ה-API של Anthropic מפעיל את הצ'אט עם המאמן וזיהוי ארוחות חכם. צרו מפתח ב-console.anthropic.com ← API Keys, הגדירו שם מגבלה חודשית, והדביקו אותו כאן."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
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
            Label(L("Stored encrypted on the FORMA server and used only for your own coach. It's never shown again, only its last four characters.",
                    "נשמר מוצפן בשרת של FORMA ומשמש רק את המאמן שלכם. הוא לא יוצג שוב, רק ארבעת התווים האחרונים."), systemImage: "checkmark.shield")
        }
        .task { await load() }
    }

    /// For a friend of the owner: what the key is, how to get one in three steps, and who to ask.
    @ViewBuilder private var friendGuide: some View {
        let who = (state?.ownerName?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 }
        VStack(alignment: .leading, spacing: 8) {
            Text(L("The plan, cards and suggestions work without a key. The AI chat and AI meal reading run on your own Anthropic API key, so you pay only for what you use (usually cents a day).",
                   "התוכנית, הכרטיסים וההצעות עובדים גם בלי מפתח. הצ'אט עם המאמן החכם וזיהוי הארוחות עובדים עם מפתח API אישי של Anthropic, כך שמשלמים רק על מה שמשתמשים (בדרך כלל כמה אגורות ביום)."))
            Text(L("1. Sign up at console.anthropic.com\n2. Billing: add a little credit and set a monthly limit\n3. API Keys → Create key, copy it and paste it here",
                   "1. נרשמים ב-console.anthropic.com\n2. ב-Billing מוסיפים קצת קרדיט ומגדירים מגבלה חודשית\n3. ב-API Keys יוצרים מפתח (Create key), מעתיקים ומדביקים כאן"))
            Text(who.map { L("Don't know what this is? Message \($0).", "לא יודעים מה זה? שלחו הודעה ל\($0).") }
                 ?? L("Don't know what this is? Send me a message.", "לא יודעים מה זה? שלחו לי הודעה."))
                .fontWeight(.semibold)
        }
        .font(.footnote).foregroundStyle(.secondary)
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
