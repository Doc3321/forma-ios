import SwiftUI

@main
struct FormaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .preferredColorScheme(ProcessInfo.processInfo.environment["FORMA_DARK"] == "1" ? .dark : nil)
        }
    }
}

struct Me: Codable, Sendable, Hashable {
    let id: String
    let email: String
    let displayName: String
    let locale: String
    let units: String          // "Metric" | "Imperial"
    var imperial: Bool { units == "Imperial" }
}

/// App-wide signed-in user (units, name), loaded once and refreshed on demand.
@MainActor @Observable
final class Session {
    static let shared = Session()
    var me: Me?
    func load() async { me = try? await API.shared.get("/api/auth/me", as: Me.self) }
}

/// The selected tab, shared so any screen can switch tabs (e.g. Today's week card opens Plan).
/// Values: "today", "plan", "move" (Train), "food", "more".
@MainActor @Observable
final class AppTabs {
    static let shared = AppTabs()
    var selected = Config.demo ? (ProcessInfo.processInfo.environment["FORMA_TAB"] ?? "today") : "today"
}

struct RootView: View {
    @State private var signedIn = API.shared.hasSession
    @State private var tabs = AppTabs.shared
    @State private var pushRouter = PushRouter.shared
    @Environment(\.scenePhase) private var phase
    /// Every account that hasn't set up its plan (and hasn't chosen "Skip setup") gets the setup right after signing in, on
    /// any device; the answer comes from the server per account (OnboardingGate), never from a device-wide flag.
    @State private var firstSetup = false

    var body: some View {
        Group {
            if signedIn {
                TabView(selection: $tabs.selected) {
                    Tab("Today", systemImage: "sun.max", value: "today") { NavigationStack { TodayView() } }
                    // What's today, then what's this week (the coach plan's Monday–Sunday week), then the do/log tabs.
                    Tab(CoachL10n.pick("Plan", "תוכנית"), systemImage: "calendar", value: "plan") {
                        NavigationStack { TrainCalendarView(planTab: true) }
                    }
                    Tab("Train", systemImage: "figure.run", value: "move") { NavigationStack { MoveView() } }
                    Tab("Food", systemImage: "fork.knife", value: "food") { NavigationStack { FoodView() } }
                    Tab("More", systemImage: "square.grid.2x2", value: "more") { NavigationStack { MoreView() } }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                // Ask the coach from any tab, about whatever is open (the session sheet sets the context).
                .overlay(alignment: .bottomTrailing) { CoachFloatingButton() }
                .task {
                    await Session.shared.load()
                    await openFirstSetupIfNeeded()
                    // The setup asks for notifications on its own screen (with context); otherwise ask now.
                    if !firstSetup { await PushRegistrar.shared.start() }
                    await HealthSync.shared.syncIfAllowed()
                }
                .fullScreenCover(isPresented: $firstSetup, onDismiss: {
                    Task {
                        await PushRegistrar.shared.start()
                        await CoachSetupStatus.shared.load()
                    }
                }) { CoachOnboardingView(redo: false) {} }
                // A tapped push opens its screen from the Today tab.
                .onChange(of: pushRouter.pending) { if pushRouter.pending != nil { tabs.selected = "today" } }
            } else {
                LoginView { withAnimation { signedIn = true } }
            }
        }
        .overlay { ToastOverlay() }
        .onReceive(NotificationCenter.default.publisher(for: .formaSignedOut)) { _ in
            // The next account starts clean: its own setup state and goal.
            CoachSetupStatus.shared.onboarded = nil
            CoachSetupStatus.shared.goal = nil
            if !Config.demo { withAnimation { signedIn = false } }
        }
        // Back in the foreground: pick up a notification permission granted in Settings meanwhile, and re-send the token
        // (APNs hands out the same token again unless it rotated; the server upserts it).
        .onChange(of: phase) {
            if phase == .active && signedIn && !firstSetup {
                Task {
                    await PushRegistrar.shared.start()
                    await HealthSync.shared.syncIfAllowed()
                }
            }
        }
    }

    /// An account whose plan isn't set up and that didn't skip the setup: open it (it resumes a half-finished draft).
    private func openFirstSetupIfNeeded() async {
        guard !Config.demo, let settings = try? await CoachAPI.settings() else { return }
        CoachSetupStatus.shared.onboarded = settings.onboarded
        if OnboardingGate.shouldOpen(settings) { firstSetup = true }
    }
}

/// Sign in, create an account, or reset a password.
struct LoginView: View {
    var onSignedIn: () -> Void
    enum Mode { case signIn, register, forgot }
    @State private var mode = Mode.signIn
    @State private var server = ""
    @State private var askServer = !Config.hasServer
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var invite = ""
    @State private var busy = false
    @State private var message: String?
    @State private var error: String?

    init(onSignedIn: @escaping () -> Void) { self.onSignedIn = onSignedIn }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.run.opacity(0.18), Color(.systemBackground)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    Spacer(minLength: 60)
                    Image(systemName: "flame.fill")
                        .font(.system(size: 50, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 104, height: 104)
                        .glassEffect(.regular.tint(Theme.accent.opacity(0.55)), in: .circle)
                    VStack(spacing: 4) {
                        Text("FORMA").font(.largeTitle.weight(.heavy))
                        Text(mode == .register ? "Create your account" : mode == .forgot ? "Reset your password" : "Train, eat, recover.").foregroundStyle(.secondary)
                    }
                    VStack(spacing: 12) {
                        if askServer { field("Server (e.g. forma.example.com)", text: $server, url: true) }
                        if mode == .signIn {
                            Button(action: passkey) {
                                Label("Sign in with passkey", systemImage: "faceid").font(.headline)
                                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.glassProminent).controlSize(.large).disabled(busy)
                            Text("or use your email and password").font(.footnote).foregroundStyle(.secondary)
                        }
                        if mode == .register { field("Your name", text: $name) }
                        field("Email", text: $email, email: true)
                        if mode != .forgot {
                            SecureField("Password", text: $password)
                                .textContentType(mode == .register ? .newPassword : .password)
                                .padding(.horizontal, 18).padding(.vertical, 15)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        if mode == .register { field("Invite code (from whoever invited you)", text: $invite) }
                        if let error { Text(error).font(.footnote).foregroundStyle(Theme.urgent).multilineTextAlignment(.center) }
                        if let message { Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                        Button(action: submit) {
                            Group { if busy { ProgressView() } else { Text(mode == .register ? "Create account" : mode == .forgot ? "Send reset link" : "Sign in").font(.headline) } }
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent).controlSize(.large)
                        .disabled(busy || email.isEmpty || (mode != .forgot && password.isEmpty))
                        HStack {
                            if mode != .signIn { Button("Sign in instead") { mode = .signIn } }
                            if mode == .signIn {
                                Button("Create account") { mode = .register }
                                Spacer()
                                Button("Forgot password?") { mode = .forgot }
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, 26)
                }
            }
        }
        // Offer saved passkeys in the email field's QuickType bar too (cancelled when the mode changes or the view goes).
        .task(id: mode) {
            guard mode == .signIn, !askServer, !Config.demo else { return }
            do { try await Passkeys.signIn(autoFill: true); onSignedIn() } catch let e as APIError { error = Passkeys.message(for: e) } catch {}
        }
    }

    private func passkey() {
        if askServer, !Config.setServer(server) { error = "Enter your FORMA address (https)."; return }
        busy = true; error = nil; message = nil
        Task {
            do { try await Passkeys.signIn(); onSignedIn() } catch { self.error = Passkeys.message(for: error) }
            busy = false
        }
    }

    private func field(_ title: String, text: Binding<String>, email: Bool = false, url: Bool = false) -> some View {
        TextField(title, text: text)
            .textContentType(email ? .username : url ? .URL : nil)
            .keyboardType(email ? .emailAddress : url ? .URL : .default)
            .textInputAutocapitalization(email || url ? .never : .words)
            .autocorrectionDisabled()
            .padding(.horizontal, 18).padding(.vertical, 15)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    private struct Login: Encodable { let email: String; let password: String; let rememberMe: Bool }
    private struct Register: Encodable { let email: String; let password: String; let displayName: String; let inviteCode: String? }
    private struct Forgot: Encodable { let email: String }

    private func submit() {
        if askServer, !Config.setServer(server) { error = "Enter your FORMA address (https)."; return }
        busy = true; error = nil; message = nil
        Task {
            do {
                switch mode {
                case .signIn: try await API.shared.post("/api/auth/login", Login(email: email.trimmed, password: password, rememberMe: true)); onSignedIn()
                case .register: try await API.shared.post("/api/auth/register", Register(email: email.trimmed, password: password, displayName: name.trimmed, inviteCode: invite.trimmed.isEmpty ? nil : invite.trimmed)); onSignedIn()
                case .forgot: try await API.shared.post("/api/auth/forgot-password", Forgot(email: email.trimmed)); message = "If that email has an account, a reset link is on its way."
                }
            } catch let e as APIError {
                error = e.status == 401 ? "Wrong email or password." : e.status == 429 ? "Too many tries. Wait a minute." : (e.fields.values.first?.first ?? e.message)
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
