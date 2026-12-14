import SwiftUI
import UIKit
import UserNotifications

/// UIKit hooks SwiftUI doesn't offer: the APNs device token and the notification-center delegate
/// (show pushes while the app is open, open a push's `link` when it's tapped).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Set before launch finishes so a tap that launched the app is delivered here.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in await PushRegistrar.shared.upload(token: token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Simulator, no network, or the push entitlement missing from the build. Retried on the next launch or foreground;
        // the Notifications screen shows the reason meanwhile.
        print("FORMA push: registration failed: \(error.localizedDescription)")
        UserDefaults.standard.set(error.localizedDescription, forKey: PushRegistrar.registrationErrorKey)
    }

    /// Server pushes show as a banner even with FORMA open. The app's own local notifications (rest timer,
    /// supplements) keep their current behaviour: the screen that scheduled them already shows the moment.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.trigger is UNPushNotificationTrigger ? [.banner, .list, .sound] : []
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let link = response.notification.request.content.userInfo["link"] as? String
        await MainActor.run { PushRouter.shared.open(link: link) }
    }
}

/// A tapped push's `link` ("/food/supplements") waiting for the Today tab to open the matching screen.
@MainActor @Observable
final class PushRouter {
    static let shared = PushRouter()
    var pending: TodayRoute?

    func open(link: String?) {
        guard let route = TodayRoute.from(link: link) else { return }
        pending = route
    }
}

/// Registers this iPhone for push with the FORMA server.
///
/// States: not asked → (prompt once, at sign-in) → allowed: register with APNs on every launch and every return to the
/// foreground, and send the token to the server / denied: do nothing, never prompt again (the user can turn it on in
/// Settings; the next foreground picks that up). Sign-out removes the token from the server before the session ends.
@MainActor
final class PushRegistrar {
    static let shared = PushRegistrar()

    nonisolated static let registrationErrorKey = "push.registrationError"

    private enum Key {
        static let token = "push.apnsToken"
        static let serverReminders = "push.serverReminders"
        static let serverStatus = "push.serverStatus"
        static let uploadError = "push.uploadError"
    }

    /// What the server said about iPhone push at the last registration: "ok", "not_configured", "incomplete", "invalid_key".
    nonisolated static var serverStatus: String? { UserDefaults.standard.string(forKey: Key.serverStatus) }
    /// This phone's token as last sent to the server (nil: never registered).
    nonisolated static var registeredToken: String? { UserDefaults.standard.string(forKey: Key.token) }
    /// Why the last registration didn't happen (APNs refused, or the upload to FORMA failed); nil when it worked.
    nonisolated static var lastProblem: String? {
        UserDefaults.standard.string(forKey: registrationErrorKey) ?? UserDefaults.standard.string(forKey: Key.uploadError)
    }

    #if DEBUG
    private static let environment = "sandbox"
    #else
    private static let environment = "production"
    #endif

    /// The server sends supplement reminders to this phone, so the app doesn't schedule its own local copies
    /// (they would arrive twice). Only true after the server confirmed it has an APNs key.
    nonisolated static var serverDeliversReminders: Bool { UserDefaults.standard.bool(forKey: Key.serverReminders) }

    private struct Register: Encodable { let token: String; let environment: String }
    private struct Unregister: Encodable { let token: String }
    private struct Registered: Decodable { let enabled: Bool; let status: String? }

    /// After sign-in and on every launch while signed in.
    func start() async {
        guard !Config.demo, API.shared.hasSession else { return }
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            // The system shows this prompt once; afterwards the answer comes back without asking.
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            status = await center.notificationSettings().authorizationStatus
        }
        switch status {
        case .authorized, .provisional, .ephemeral:
            UIApplication.shared.registerForRemoteNotifications()
        default:
            // Denied: pushes can't show, so local reminders take over again (they won't show either until allowed).
            UserDefaults.standard.set(false, forKey: Key.serverReminders)
        }
    }

    /// The device token from APNs (it can change; the server upserts it).
    func upload(token: String) async {
        guard !Config.demo, API.shared.hasSession else { return }
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.registrationErrorKey)
        do {
            let result = try await API.shared.post("/api/notifications/push/apns/register",
                                                   Register(token: token, environment: Self.environment), as: Registered.self)
            defaults.set(token, forKey: Key.token)
            defaults.set(result.status ?? (result.enabled ? "ok" : "not_configured"), forKey: Key.serverStatus)
            defaults.removeObject(forKey: Key.uploadError)
            let wasServer = Self.serverDeliversReminders
            defaults.set(result.enabled, forKey: Key.serverReminders)
            // Reminders and the coach's notifications follow the stored time zone; keep it the phone's.
            try? await API.shared.put("/api/nutrition/preferences", FoodPreferencesPayload(timeZone: TimeZone.current.identifier))
            if result.enabled, !wasServer { await FoodReminders.clear() }
        } catch {
            // Offline or server error: try again on the next foreground. Local reminders keep working meanwhile.
            defaults.set(error.localizedDescription, forKey: Key.uploadError)
        }
    }

    /// Before signing out (the request needs the session). Best effort: a token left behind moves to whoever
    /// signs in next on this phone.
    func unregister() async {
        let defaults = UserDefaults.standard
        if let token = defaults.string(forKey: Key.token), !Config.demo {
            try? await API.shared.post("/api/notifications/push/apns/unregister", Unregister(token: token))
        }
        defaults.removeObject(forKey: Key.token)
        defaults.removeObject(forKey: Key.serverReminders)
        defaults.removeObject(forKey: Key.serverStatus)
        defaults.removeObject(forKey: Key.uploadError)
        defaults.removeObject(forKey: Self.registrationErrorKey)
    }
}
