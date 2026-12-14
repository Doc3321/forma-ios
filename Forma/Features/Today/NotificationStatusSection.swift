import SwiftUI
import UIKit
import UserNotifications

/// GET /api/notifications/diagnostics: per channel, whether push is set up on the server, the account's devices, last
/// delivered and last error (no tokens).
struct NotificationDiagnostics: Decodable, Sendable {
    struct Device: Decodable, Sendable {
        let id: String
        let kind: String
        let environment: String?
        let lastSuccessAt: Date?
        let lastFailureAt: Date?
        let lastError: String?
    }

    struct Channel: Decodable, Sendable {
        let configured: Bool
        let status: String
        let detail: String?
        let devices: [Device]
        let lastSentAt: Date?
        let lastErrorAt: Date?
        let lastError: String?
    }

    struct Schedule: Decodable, Sendable {
        let timeZone: String
        let preSessionReminder: String?
        let quietFrom: String?
        let quietTo: String?
        let inQuietHours: Bool
    }

    let web: Channel
    let apns: Channel
    let schedule: Schedule
}

/// POST /api/notifications/test
struct TestNotificationResult: Decodable, Sendable {
    struct Push: Decodable, Sendable {
        let delivered: Int
        let apnsEnabled: Bool
        let apnsSkipped: Int
    }

    let outcome: String
    let push: Push
}

/// The bottom of the Notifications screen: is push allowed on this iPhone, is this iPhone registered, is iPhone push set up
/// on the server, when did the last one arrive, the last error, and a "Send test notification" button.
struct NotificationStatusSection: View {
    @State private var diagnostics = Resource<NotificationDiagnostics>("/api/notifications/diagnostics")
    @State private var permission: UNAuthorizationStatus?
    @State private var sending = false
    @Environment(\.openURL) private var openURL

    private func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

    private var allowed: Bool {
        guard let permission else { return false }
        return permission == .authorized || permission == .provisional || permission == .ephemeral
    }

    private var permissionText: String {
        guard let permission else { return "…" }
        switch permission {
        case .authorized, .provisional, .ephemeral: return L("Yes", "כן")
        case .denied: return L("Off in Settings", "כבוי בהגדרות")
        case .notDetermined: return L("Not asked yet", "עוד לא נשאל")
        @unknown default: return "…"
        }
    }

    private func serverText(_ channel: NotificationDiagnostics.Channel) -> String {
        if channel.configured { return L("On", "פעיל") }
        return channel.status == "invalid_key" ? L("Key can't be read", "המפתח לא נקרא") : L("Not set up", "לא הוגדר")
    }

    var body: some View {
        Section {
            row(L("Allowed on this iPhone", "מותר באייפון הזה"), permissionText, ok: allowed)
            row(L("This iPhone registered", "האייפון הזה רשום"),
                PushRegistrar.registeredToken != nil ? L("Yes", "כן") : L("No", "לא"), ok: PushRegistrar.registeredToken != nil)
            if let d = diagnostics.value {
                row(L("iPhone push on the server", "התראות iPhone בשרת"), serverText(d.apns), ok: d.apns.configured)
                if let detail = d.apns.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Text(d.apns.lastSentAt.map { L("Last delivered \($0.ago)", "נמסרה לאחרונה \($0.ago)") } ?? L("Nothing delivered yet", "עוד לא נמסרה התראה"))
                    .font(.caption).foregroundStyle(.secondary)
                if let error = d.apns.lastError, let at = d.apns.lastErrorAt {
                    Text(L("Last error \(at.ago): \(error)", "שגיאה אחרונה \(at.ago): \(error)")).font(.caption).foregroundStyle(Theme.urgent)
                }
            }
            if let problem = PushRegistrar.lastProblem {
                Text(problem).font(.caption).foregroundStyle(Theme.urgent)
            }
            if permission == .denied {
                Button(L("Open Settings", "פתיחת הגדרות")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button(action: sendTest) {
                HStack {
                    Label(L("Send test notification", "שליחת התראת בדיקה"), systemImage: "bell.badge")
                    Spacer()
                    if sending { ProgressView() }
                }
            }
            .disabled(sending)
            .accessibilityIdentifier("notifications.test")
        } header: {
            Text(L("Delivery", "מסירה"))
        } footer: {
            if let s = diagnostics.value?.schedule {
                Text(footer(s))
            }
        }
        .task {
            permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            await diagnostics.load()
        }
    }

    private func footer(_ s: NotificationDiagnostics.Schedule) -> String {
        var parts = [L("Time zone \(s.timeZone)", "אזור זמן \(s.timeZone)")]
        if let lead = s.preSessionReminder {
            parts.append(lead == "off" ? L("Session reminders off", "תזכורות לפני אימון כבויות") : L("Reminder \(lead) min before a session", "תזכורת \(lead) דק׳ לפני אימון"))
        }
        if let from = s.quietFrom, let to = s.quietTo {
            parts.append(L("Quiet hours \(from)–\(to)", "שעות שקט \(from)–\(to)") + (s.inQuietHours ? L(" (now)", " (עכשיו)") : ""))
        }
        return parts.joined(separator: " · ")
    }

    private func row(_ title: String, _ value: String, ok: Bool) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(ok ? Theme.food : Theme.urgent)
        }
        .accessibilityElement(children: .combine)
    }

    private func sendTest() {
        sending = true
        Task {
            do {
                let result = try await API.shared.post("/api/notifications/test", as: TestNotificationResult.self)
                switch result.outcome {
                case "delivered":
                    Toaster.shared.show(L("Sent to \(result.push.delivered) device(s). It should appear in a few seconds.",
                                          "נשלחה ל-\(result.push.delivered) מכשירים. היא אמורה להופיע בעוד כמה שניות."))
                case "no_devices":
                    Toaster.shared.show(L("No device is registered for push.", "אין מכשיר רשום להתראות."), error: true)
                default:
                    Toaster.shared.show(result.push.apnsEnabled
                        ? L("Saved in the inbox, but no device received it.", "נשמרה בתיבת ההתראות, אבל אף מכשיר לא קיבל אותה.")
                        : L("Saved in the inbox. iPhone push isn't set up on the server yet.", "נשמרה בתיבת ההתראות. התראות iPhone עוד לא הוגדרו בשרת."),
                        error: true)
                }
            } catch let e as APIError where e.status == 429 {
                Toaster.shared.show(L("Wait a few seconds before testing again.", "חכה כמה שניות לפני בדיקה נוספת."), error: true)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            sending = false
            await diagnostics.load()
            Refresh.shared.bump()
        }
    }
}
