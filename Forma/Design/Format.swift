import SwiftUI

/// Units and number formatting shared by every screen. The API always stores metric (kg, cm, meters, seconds);
/// these convert for display when the user picked Imperial (Session.shared.me?.units).
enum Units {
    @MainActor static var imperial: Bool { Session.shared.me?.imperial ?? false }

    @MainActor static func weight(_ kg: Double?, decimals: Int = 1) -> String {
        guard let kg else { return "–" }
        return imperial ? "\(trim(kg / 0.45359237, decimals)) lb" : "\(trim(kg, decimals)) kg"
    }
    @MainActor static var weightUnit: String { imperial ? "lb" : "kg" }
    @MainActor static func toKg(_ v: Double) -> Double { imperial ? v * 0.45359237 : v }
    @MainActor static func fromKg(_ kg: Double) -> Double { imperial ? kg / 0.45359237 : kg }

    @MainActor static func distance(_ meters: Double?, decimals: Int = 2) -> String {
        guard let m = meters else { return "–" }
        return imperial ? "\(trim(m / 1609.344, decimals)) mi" : "\(trim(m / 1000, decimals)) km"
    }
    @MainActor static var distanceUnit: String { imperial ? "mi" : "km" }

    /// Pace per km (or mile) from seconds per km.
    @MainActor static func pace(secondsPerKm: Double?) -> String {
        guard let s = secondsPerKm, s > 0, s.isFinite else { return "–" }
        let per = imperial ? s * 1.609344 : s
        return "\(Int(per) / 60):\(String(format: "%02d", Int(per) % 60)) /\(imperial ? "mi" : "km")"
    }

    @MainActor static func length(_ cm: Double?) -> String {
        guard let cm else { return "–" }
        return imperial ? "\(trim(cm / 2.54, 1)) in" : "\(trim(cm, 1)) cm"
    }

    static func trim(_ v: Double, _ decimals: Int) -> String {
        let f = NumberFormatter()
        f.maximumFractionDigits = decimals
        f.minimumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}

enum Durations {
    /// 1:05:09 / 5:09 from seconds.
    static func clock(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s >= 0 else { return "–" }
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    /// "1h 5m" / "12m".
    static func short(minutes: Double?) -> String {
        guard let m = minutes, m.isFinite else { return "–" }
        let t = Int(m.rounded())
        return t >= 60 ? "\(t / 60)h \(t % 60)m" : "\(t)m"
    }
}

extension Double {
    var clean: String { Units.trim(self, 1) }
}

/// A big number with a caption (dashboards, summaries).
struct StatTile: View {
    let value: String
    let label: String
    var tint: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(tint).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

/// Simple horizontal progress bar (targets, macros, goals).
struct ProgressBar: View {
    let value: Double
    let total: Double
    var tint: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.15))
                Capsule().fill(tint.gradient).frame(width: max(0, min(1, total > 0 ? value / total : 0)) * g.size.width)
            }
        }
        .frame(height: 8)
    }
}
