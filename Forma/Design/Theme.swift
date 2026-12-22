import SwiftUI
import UIKit

/// FORMA look: system materials + iOS 26 Liquid Glass. Content stays on plain backgrounds; glass is reserved for
/// controls and floating surfaces (tab bar, toolbars, the talk bar, action buttons), as Apple's HIG asks.
enum Theme {
    // FORMA palette (matches the web app's CSS variables, light / dark).
    static let accent = Color(light: 0x12b76a, dark: 0x30d17c)      // primary / food
    static let strength = Color(light: 0xff6b2c, dark: 0xff7a3d)
    static let hoops = Color(light: 0xd66a06, dark: 0xe0730c)
    static let run = Color(light: 0x0a84ff, dark: 0x409cff)
    static let ride = Color(light: 0x0e9f94, dark: 0x2dd4bf)
    static let food = Color(light: 0x12b76a, dark: 0x30d17c)
    static let urgent = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let ok = Color(light: 0x12b76a, dark: 0x30d17c)
    static let waiting = Color(red: 1.0, green: 0.72, blue: 0.25)

    static func statusColor(_ status: String) -> Color {
        switch status {
        case "Running", "Queued": accent
        case "WaitingApproval", "WaitingOwner", "AwaitingAuthorization", "Uncertain": waiting
        case "Succeeded", "Active", "Done": ok
        case "Failed", "Denied": urgent
        default: .secondary
        }
    }
}

/// A content card: grouped background, continuous corners. Not glass (glass is for controls).
struct Card<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay(alignment: .leading) {
                if let tint { UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22).fill(tint).frame(width: 4) }
            }
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: .capsule)
    }
}

struct SectionHeader: View {
    let title: String
    var count: Int? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            if let count, count > 0 { Text("\(count)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
            Spacer()
        }
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        ContentUnavailableView { Label(title, systemImage: symbol) } description: { Text(detail) }
            .padding(.vertical, 30)
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(Theme.urgent)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.urgent.opacity(0.1), in: .rect(cornerRadius: 14, style: .continuous))
    }
}

/// Floating toast in Liquid Glass.
struct ToastOverlay: View {
    @State private var toaster = Toaster.shared

    var body: some View {
        VStack {
            if let m = toaster.message {
                HStack(spacing: 14) {
                    Label(m, systemImage: toaster.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toaster.isError ? Theme.urgent : .primary)
                        .lineLimit(toaster.undo == nil ? nil : 1)
                        .accessibilityIdentifier("toast")
                    if toaster.undo != nil {
                        Button { toaster.performUndo() } label: {
                            Text(verbatim: CoachL10n.pick("Undo", "ביטול")).fontWeight(.bold).frame(minHeight: 32).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.strength)
                        .accessibilityIdentifier("toast.undo")
                    }
                }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, 6)
        .padding(.horizontal, 12)
        .animation(.spring(duration: 0.35), value: toaster.message)
        .allowsHitTesting(toaster.undo != nil)
    }
}

extension Date {
    var ago: String {
        let s = -timeIntervalSinceNow
        if s < 0 { return "in " + Self.span(-s) }
        if s < 60 { return "just now" }
        return Self.span(s) + " ago"
    }

    var inTime: String {
        let s = timeIntervalSinceNow
        return s <= 0 ? "now" : "in " + Self.span(s)
    }

    static func span(_ s: Double) -> String {
        if s < 3600 { return "\(max(1, Int(s / 60)))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86400))d"
    }

    var clock: String { formatted(date: .omitted, time: .shortened) }
}

extension String {
    /// Hebrew/English mixed text renders with the right direction per paragraph.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Color {
    /// A color that follows light / dark mode, from two 0xRRGGBB values.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { tc in
            let v = tc.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
        })
    }
}
