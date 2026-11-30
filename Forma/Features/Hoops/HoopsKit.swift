import SwiftUI
import UIKit

// MARK: - Constants

enum HoopsConst {
    /// Attempts before a percentage counts as reliable (mirrors HoopsLogic.ReliableAttempts).
    static let reliable = 20
    static let zones = ["Rim", "Paint", "FreeThrow", "LeftBaseline", "LeftElbow", "TopKey", "RightElbow", "RightBaseline",
                        "LeftCorner3", "LeftWing3", "Top3", "RightWing3", "RightCorner3"]
    static let categories = ["FreeThrow", "Close", "MidRange", "ThreePoint", "CatchAndShoot", "PullUp", "OffDribble", "OnMove", "Finishing", "Form"]
    static let contexts = ["Fresh", "Normal", "PostStrength", "PostAthletic", "Fatigued", "Recovery", "Custom"]
    static let contextGroups = ["fresh", "tired", "recovery", "custom", "unset"]
    static let hoopsCategories = ["Shooting", "Skills", "Athletic", "Finishing", "BallHandling", "Defense", "Footwork", "Recovery", "Mixed", "Custom"]
    static let intents = ["Speed", "Power", "Skill", "Conditioning", "Technique", "Shooting", "Recovery"]
    static let intensities = ["Light", "Moderate", "Hard"]
    static let sides = ["Left", "Right", "Both", "Alternate"]
    static let drillKinds = ["Shooting", "Skill", "Athletic", "Conditioning"]
    static let measures = ["Shots", "Reps", "Time"]
    static let distances = ["Close", "Mid", "Three", "FreeThrow"]
    static let skills = ["shooting", "finishing", "ballHandling", "passing", "decisionMaking", "perimeterDefense", "physicalDefense",
                         "speed", "driving", "rebounding", "endurance"]
    static let goalTypes = ["ShootingPercentage", "WeeklyShots", "WeeklySessions", "Metric", "Custom"]
    static let filmKinds = ["Observation", "Strength", "Weakness", "CoachFeedback", "Learning"]
    static let filmSides = ["Offense", "Defense", "General"]
    static let metricCategories = ["Jump", "Speed", "Agility", "Strength", "Conditioning", "Custom"]
    static let gameFormats = ["3v3", "4v4", "5v5", "1v1", "2v2", "custom"]
    static let lowerLifts = ["Trap Bar Deadlift", "Barbell Back Squat", "Front Squat", "Conventional Deadlift", "Romanian Deadlift",
                             "Bulgarian Split Squat", "Hip Thrust", "Leg Press", "Smith Machine Squat"]

    static func fullRecovery(_ intent: String?) -> Bool { intent == "Speed" || intent == "Power" }
}

// MARK: - Labels (English copy from web/src/lib/i18n/en.ts)

enum HoopsText {
    static func zone(_ z: String?) -> String {
        switch z ?? "" {
        case "Rim": return String(localized: "At the rim")
        case "Paint": return String(localized: "Paint")
        case "FreeThrow": return String(localized: "Free-throw line")
        case "LeftBaseline": return String(localized: "Left baseline")
        case "LeftElbow": return String(localized: "Left elbow")
        case "TopKey": return String(localized: "Top of the key")
        case "RightElbow": return String(localized: "Right elbow")
        case "RightBaseline": return String(localized: "Right baseline")
        case "LeftCorner3": return String(localized: "Left corner three")
        case "LeftWing3": return String(localized: "Left wing three")
        case "Top3": return String(localized: "Top three")
        case "RightWing3": return String(localized: "Right wing three")
        case "RightCorner3": return String(localized: "Right corner three")
        default: return z ?? ""
        }
    }

    static func category(_ c: String?) -> String {
        switch c ?? "" {
        case "Form": return String(localized: "Form shooting")
        case "Close": return String(localized: "Close range")
        case "MidRange": return String(localized: "Mid-range")
        case "ThreePoint": return String(localized: "Three-point")
        case "FreeThrow": return String(localized: "Free throws")
        case "CatchAndShoot": return String(localized: "Catch and shoot")
        case "PullUp": return String(localized: "Pull-up")
        case "OffDribble": return String(localized: "Off the dribble")
        case "OnMove": return String(localized: "On the move")
        case "Finishing": return String(localized: "Finishing")
        default: return c ?? ""
        }
    }

    static func distance(_ d: String) -> String {
        switch d {
        case "Close": return String(localized: "Close")
        case "Mid": return String(localized: "Mid-range")
        case "Three": return String(localized: "Three")
        case "FreeThrow": return String(localized: "Free throws")
        default: return d
        }
    }

    static func kind(_ k: String) -> String {
        switch k {
        case "Shooting": return String(localized: "Shooting")
        case "Skills": return String(localized: "Skills")
        case "Athletic": return String(localized: "Athletic")
        case "TeamPractice": return String(localized: "Team practice")
        case "Strength": return String(localized: "Strength")
        case "Recovery": return String(localized: "Recovery")
        case "Assessment": return String(localized: "Assessment")
        case "Game": return String(localized: "Game")
        default: return String(localized: "Custom")
        }
    }

    static func status(_ s: String) -> String {
        switch s {
        case "Scheduled": return String(localized: "Planned")
        case "InProgress": return String(localized: "In progress")
        case "Completed": return String(localized: "Completed")
        case "Partial": return String(localized: "Partially completed")
        case "Skipped": return String(localized: "Skipped")
        default: return s
        }
    }

    static func context(_ c: String?) -> String {
        switch c ?? "" {
        case "Fresh": return String(localized: "Fresh")
        case "Normal": return String(localized: "Normal")
        case "PostStrength": return String(localized: "After strength")
        case "PostAthletic": return String(localized: "After athletic work")
        case "Fatigued": return String(localized: "Tired")
        case "Recovery": return String(localized: "Recovery day")
        case "Custom": return String(localized: "Other")
        default: return c ?? ""
        }
    }

    static func contextGroup(_ g: String) -> String {
        switch g {
        case "fresh": return String(localized: "Fresh / normal")
        case "tired": return String(localized: "Tired / after training")
        case "recovery": return String(localized: "Recovery days")
        case "custom": return String(localized: "Other")
        default: return String(localized: "Not recorded")
        }
    }

    static func hoopsCategory(_ c: String) -> String {
        c == "BallHandling" ? String(localized: "Ball handling") : c
    }

    static func intent(_ i: String) -> String { i }
    static func intensity(_ i: String) -> String { i }

    static func side(_ s: String) -> String {
        switch s {
        case "Left": return String(localized: "Left")
        case "Right": return String(localized: "Right")
        case "Both": return String(localized: "Both sides")
        case "Alternate": return String(localized: "Alternating")
        default: return s
        }
    }

    static func measure(_ m: String) -> String {
        switch m {
        case "Shots": return String(localized: "Shots")
        case "Reps": return String(localized: "Reps")
        default: return String(localized: "Time")
        }
    }

    static func goalType(_ t: String) -> String {
        switch t {
        case "ShootingPercentage": return String(localized: "Shooting accuracy")
        case "WeeklyShots": return String(localized: "Shots per week")
        case "WeeklySessions": return String(localized: "Basketball sessions per week")
        case "Metric": return String(localized: "Athletic test")
        default: return String(localized: "Other")
        }
    }

    static func filmKind(_ k: String) -> String {
        k == "CoachFeedback" ? String(localized: "Coach feedback") : k
    }

    static func skill(_ s: String) -> String {
        switch s {
        case "shooting": return String(localized: "Shooting")
        case "finishing": return String(localized: "Finishing")
        case "ballHandling": return String(localized: "Ball handling")
        case "passing": return String(localized: "Passing")
        case "decisionMaking": return String(localized: "Decision-making")
        case "perimeterDefense": return String(localized: "Perimeter defense")
        case "physicalDefense": return String(localized: "Physical defense")
        case "speed": return String(localized: "Speed")
        case "driving": return String(localized: "Driving")
        case "rebounding": return String(localized: "Rebounding")
        default: return String(localized: "Basketball endurance")
        }
    }

    static func planState(_ s: String) -> String {
        switch s {
        case "done": return String(localized: "Done")
        case "partial": return String(localized: "Partial")
        case "inProgress": return String(localized: "In progress")
        case "skipped": return String(localized: "Skipped")
        case "missed": return String(localized: "Missed")
        case "moved": return String(localized: "Moved")
        case "rest": return String(localized: "Rest")
        default: return String(localized: "Planned")
        }
    }

    static func pct(_ makes: Int, _ attempts: Int) -> String {
        attempts > 0 ? "\(Int((Double(makes) / Double(attempts) * 100).rounded()))%" : "–"
    }

    /// "{name} done" with values filled in.
    static func fmt(_ template: String, _ values: [String: String]) -> String {
        var out = template
        for (k, v) in values { out = out.replacingOccurrences(of: "{\(k)}", with: v) }
        return out
    }

    /// Insight text from its code and values (observations and suggestions).
    static func insight(_ i: HoopsInsight) -> String? {
        var v = i.values ?? [:]
        if let z = v["zone"] { v["zone"] = zone(z) }
        if let zs = v["zones"] { v["zones"] = zs.split(separator: ",").map { zone(String($0)) }.joined(separator: ", ") }
        if let d = v["date"] { v["date"] = HoopsDay.weekday(d) }
        let t: String
        switch i.code {
        case "zone_improving", "zone_declining": t = String(localized: "{zone}: {from}% → {to}% (last 4 weeks vs the 4 before, {after} and {before} shots).")
        case "ft_stable": t = String(localized: "Free throws are steady at {pct}% over {attempts} shots in the last 4 weeks.")
        case "volume_up": t = String(localized: "Last week you took {last} shots, up from about {avg} a week before that.")
        case "volume_down": t = String(localized: "Last week you took {last} shots, down from about {avg} a week before that.")
        case "consistency_up": t = String(localized: "You completed {now}% of planned sessions in the last two weeks, up from {before}%.")
        case "consistency_down": t = String(localized: "You completed {now}% of planned sessions in the last two weeks, down from {before}%.")
        case "after_heavy_lower": t = String(localized: "{session} on {date} came the day after a heavy lower-body day ({workout}, {sets} sets).")
        case "practice_zones": t = String(localized: "Few shots from {zones} in the last 4 weeks. Consider adding a set from there.")
        case "first_assessment": t = String(localized: "Take the 100-shot baseline to measure where you're starting from.")
        case "reassess": t = String(localized: "Your last baseline was {days} days ago. Re-test from the same spots to see progress.")
        default: return nil
        }
        return fmt(t, v)
    }

    /// A value safe to put in a query string (encodes &, +, = and ? too).
    static func query(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func rest(_ seconds: Int?, _ max: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        if let max, max > seconds { return "\(seconds)–\(max) s" }
        return "\(seconds) s"
    }
}

// MARK: - Dates ("yyyy-MM-dd" from the API)

enum HoopsDay {
    static func date(_ s: String) -> Date? { DateOnly.parse(String(s.prefix(10))) }
    static func short(_ s: String) -> String { date(s)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? s }
    static func long(_ s: String) -> String { date(s)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? s }
    static func dayMonth(_ s: String) -> String { date(s)?.formatted(.dateTime.day().month(.abbreviated)) ?? s }
    static func full(_ s: String) -> String { date(s)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? s }
    static func weekday(_ s: String) -> String { date(s)?.formatted(.dateTime.weekday(.wide)) ?? s }
    static func weekdayShort(_ s: String) -> String { date(s)?.formatted(.dateTime.weekday(.narrow)) ?? s }
    static func monthYear(_ s: String) -> String { date(s)?.formatted(.dateTime.month(.wide).year()) ?? s }
    static func dayNumber(_ s: String) -> String { date(s)?.formatted(.dateTime.day()) ?? s }

    static func add(_ s: String, days: Int) -> String {
        guard let d = date(s), let n = Calendar.current.date(byAdding: .day, value: days, to: d) else { return s }
        return DateOnly.string(n)
    }

    /// The first day of the week holding `s`, following the phone's first weekday.
    static func weekStart(_ s: String) -> String {
        guard let d = date(s) else { return s }
        let cal = Calendar.current
        let dow = cal.component(.weekday, from: d)
        let back = (dow - cal.firstWeekday + 7) % 7
        return add(s, days: -back)
    }

    /// Minutes east of UTC, so the server puts gym workouts on the right local day.
    static var tz: Int { TimeZone.current.secondsFromGMT() / 60 }
}

// MARK: - Small views

/// A percentage that always carries its sample; below the reliability threshold it is muted.
struct HoopsPct: View {
    let makes: Int
    let attempts: Int
    var big = false
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        if attempts == 0 {
            Text("–").foregroundStyle(.secondary)
        } else {
            VStack(alignment: alignment, spacing: 1) {
                Text(HoopsText.pct(makes, attempts))
                    .font(big ? .largeTitle.weight(.bold).monospacedDigit() : .headline.monospacedDigit())
                    .foregroundStyle(attempts >= HoopsConst.reliable ? Color.primary : Color.secondary)
                Text(attempts >= HoopsConst.reliable ? "\(makes)/\(attempts)" : "\(makes)/\(attempts) · \(String(localized: "small sample"))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct HoopsKindIcon: View {
    let kind: String
    var size: CGFloat = 36

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "Shooting": return "basketball.fill"
        case "Skills": return "figure.basketball"
        case "Athletic": return "bolt.fill"
        case "TeamPractice": return "person.3.fill"
        case "Strength": return "dumbbell.fill"
        case "Recovery": return "leaf.fill"
        case "Assessment": return "list.clipboard.fill"
        case "Game": return "trophy.fill"
        default: return "star.fill"
        }
    }

    static func color(_ kind: String) -> Color {
        switch kind {
        case "TeamPractice", "Game": return Theme.run
        case "Athletic": return .purple
        case "Strength": return Theme.strength
        case "Recovery": return Theme.ride
        case "Assessment": return .indigo
        default: return Theme.hoops
        }
    }

    var body: some View {
        Image(systemName: Self.symbol(kind))
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(Self.color(kind))
            .frame(width: size, height: size)
            .background(Self.color(kind).opacity(0.14), in: .circle)
            .accessibilityHidden(true)
    }
}

/// Label, bar and percentage with its sample.
struct HoopsBarRow: View {
    let label: String
    let makes: Int
    let attempts: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.subheadline.weight(.medium))
                Spacer()
                Text(attempts > 0 ? "\(HoopsText.pct(makes, attempts)) · \(makes)/\(attempts)" : "–")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(attempts >= HoopsConst.reliable ? Color.primary : Color.secondary)
            }
            ProgressBar(value: Double(makes), total: Double(max(1, attempts)), tint: attempts >= HoopsConst.reliable ? Theme.hoops : .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A tap scale (1…count); tapping the chosen value again clears it.
struct HoopsTapScale: View {
    let label: LocalizedStringKey
    let count: Int
    @Binding var value: Int?
    var hint: LocalizedStringKey? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(1...count, id: \.self) { v in
                    Button {
                        value = value == v ? nil : v
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Text("\(v)")
                            .font(.body.weight(.bold).monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(value == v ? Color.white : Color.primary)
                            .background(value == v ? Theme.hoops : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(value == v ? .isSelected : [])
                }
            }
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct HoopsChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 36)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background(isOn ? Theme.hoops : Color(.tertiarySystemFill), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Wrapping row of chips.
struct HoopsFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

struct HoopsSyncPill: View {
    let record: HoopsLocalRecord?

    var body: some View {
        if let r = record {
            switch r.sync {
            case "synced": StatusPill(text: String(localized: "Saved"), color: Theme.ok)
            case "syncing": StatusPill(text: String(localized: "Saving…"), color: .secondary)
            case "offline": StatusPill(text: String(localized: "Offline · saved on phone"), color: Theme.waiting)
            case "error": StatusPill(text: String(localized: "Not synced"), color: Theme.urgent)
            default: StatusPill(text: String(localized: "Saved on phone"), color: .secondary)
            }
        }
    }
}

// MARK: - Court (half court, basket at the top; FIBA geometry in cm from web/src/lib/hoops/court.ts)

struct HoopsCourtView: View {
    var data: [String: HoopsBucket] = [:]
    var selected: String? = nil
    /// Show zone names instead of percentages (picking a spot).
    var picking = false
    var onSelect: ((String) -> Void)? = nil

    private static let labels: [String: CGPoint] = [
        "Rim": CGPoint(x: 750, y: 250), "Paint": CGPoint(x: 750, y: 440), "FreeThrow": CGPoint(x: 750, y: 585),
        "LeftBaseline": CGPoint(x: 300, y: 175), "LeftElbow": CGPoint(x: 330, y: 520), "TopKey": CGPoint(x: 750, y: 740),
        "RightElbow": CGPoint(x: 1170, y: 520), "RightBaseline": CGPoint(x: 1200, y: 175), "LeftCorner3": CGPoint(x: 90, y: 330),
        "LeftWing3": CGPoint(x: 170, y: 720), "Top3": CGPoint(x: 750, y: 890), "RightWing3": CGPoint(x: 1330, y: 720),
        "RightCorner3": CGPoint(x: 1410, y: 330),
    ]

    private static func shortName(_ z: String) -> String {
        switch z {
        case "Rim": return String(localized: "Rim")
        case "Paint": return String(localized: "Paint")
        case "FreeThrow": return String(localized: "FT")
        case "LeftBaseline": return String(localized: "L base")
        case "RightBaseline": return String(localized: "R base")
        case "LeftElbow": return String(localized: "L elbow")
        case "RightElbow": return String(localized: "R elbow")
        case "TopKey": return String(localized: "Top key")
        case "LeftCorner3": return String(localized: "L corner")
        case "RightCorner3": return String(localized: "R corner")
        case "LeftWing3": return String(localized: "L wing")
        case "RightWing3": return String(localized: "R wing")
        default: return String(localized: "Top 3")
        }
    }

    private func color(_ z: String) -> Color {
        if picking { return selected == z ? Theme.hoops : Color.secondary.opacity(0.35) }
        guard let b = data[z], b.attempts > 0 else { return Color.secondary.opacity(0.25) }
        if b.attempts < HoopsConst.reliable { return Color.secondary.opacity(0.5) }
        let p = Double(b.makes) / Double(b.attempts)
        return p >= 0.5 ? Theme.ok : p >= 0.35 ? Theme.waiting : Theme.urgent
    }

    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 1500
            ZStack(alignment: .topLeading) {
                Self.lines(scale: s)
                    .stroke(Color.secondary.opacity(0.5), lineWidth: 1.5)
                ForEach(HoopsConst.zones, id: \.self) { z in
                    let p = Self.labels[z] ?? .zero
                    let b = data[z]
                    Button {
                        onSelect?(z)
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        VStack(spacing: 0) {
                            if picking {
                                Text(Self.shortName(z)).font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                            } else {
                                Text(b.map { HoopsText.pct($0.makes, $0.attempts) } ?? "–").font(.caption.weight(.bold).monospacedDigit())
                                if let b, b.attempts > 0 { Text("\(b.attempts)").font(.system(size: 9).monospacedDigit()).opacity(0.8) }
                            }
                        }
                        .foregroundStyle(picking && selected != z ? Color.primary : Color.white)
                        .frame(width: 58, height: 44)
                        .background(color(z), in: .capsule)
                        .overlay(Capsule().stroke(selected == z ? Color.primary : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .disabled(onSelect == nil)
                    .position(x: p.x * s, y: p.y * s)
                    .accessibilityLabel(HoopsText.zone(z))
                    .accessibilityValue(b.map { "\(HoopsText.pct($0.makes, $0.attempts)), \($0.makes)/\($0.attempts)" } ?? "")
                }
            }
        }
        .aspectRatio(1500 / 960, contentMode: .fit)
    }

    private static func lines(scale s: CGFloat) -> Path {
        Path { p in
            p.addRect(CGRect(x: 0, y: 0, width: 1500 * s, height: 960 * s))
            p.addRect(CGRect(x: 505 * s, y: 0, width: 490 * s, height: 580 * s))
            p.addEllipse(in: CGRect(x: (750 - 180) * s, y: (580 - 180) * s, width: 360 * s, height: 360 * s))
            p.addEllipse(in: CGRect(x: (750 - 23) * s, y: (157.5 - 23) * s, width: 46 * s, height: 46 * s))
            p.move(to: CGPoint(x: 660 * s, y: 120 * s)); p.addLine(to: CGPoint(x: 840 * s, y: 120 * s))
            // Three-point line: straight corners, then the 6.75 m arc around the basket.
            let cornerY = 157.5 + (675.0 * 675.0 - 660.0 * 660.0).squareRoot()
            p.move(to: CGPoint(x: 90 * s, y: 0)); p.addLine(to: CGPoint(x: 90 * s, y: cornerY * s))
            let a1 = atan2(cornerY - 157.5, 90 - 750.0)
            let a2 = atan2(cornerY - 157.5, 1410 - 750.0)
            let steps = 48
            for i in 0...steps {
                let a = a1 + (a2 - a1) * Double(i) / Double(steps)
                p.addLine(to: CGPoint(x: (750 + 675 * cos(a)) * s, y: (157.5 + 675 * sin(a)) * s))
            }
            p.addLine(to: CGPoint(x: 1410 * s, y: 0))
        }
    }
}

// MARK: - Starting sessions

@MainActor
enum HoopsStarter {
    /// Builds a session on the phone (works offline) and returns its id to open. One live session at a time:
    /// the running one is resumed instead of starting a second.
    static func start(_ template: HoopsTemplate?, _ options: HoopsStartOptions = HoopsStartOptions()) -> String {
        if let running = HoopsSessionStore.shared.running {
            Toaster.shared.show(String(localized: "Finish or resume the session you already started."))
            return running.doc.id
        }
        let doc = HoopsSessionDoc.build(template, options)
        HoopsSessionStore.shared.create(doc)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return doc.id
    }
}

/// Lets a screen open a session by setting a session id.
struct HoopsSessionRoute: Hashable, Identifiable {
    let id: String
}

extension View {
    func hoopsSessionDestination(_ route: Binding<HoopsSessionRoute?>) -> some View {
        navigationDestination(item: route) { r in HoopsSessionView(id: r.id) }
    }
}

/// Workouts and drills, cached on the phone (raw JSON) so a session can be started with no signal at the gym.
@MainActor @Observable
final class HoopsLibrary {
    static let shared = HoopsLibrary()
    private(set) var templates: [HoopsTemplate]?
    private(set) var drills: [HoopsDrill]?
    private(set) var error: String?

    init() {
        templates = Self.cached("templates")
        drills = Self.cached("drills")
    }

    func load() async {
        if let t: [HoopsTemplate] = await fetch("/api/hoops/templates", key: "templates") { templates = t }
        if let d: [HoopsDrill] = await fetch("/api/hoops/drills", key: "drills") { drills = d }
    }

    func template(_ id: String?) -> HoopsTemplate? {
        guard let id else { return nil }
        return templates?.first { $0.id == id }
    }

    private func fetch<T: Decodable>(_ path: String, key: String) async -> T? {
        do {
            let data = try await API.shared.send(API.shared.request("GET", path))
            let value = try API.decoder.decode(T.self, from: data)
            try? data.write(to: Self.file(key), options: .atomic)
            error = nil
            return value
        } catch is CancellationError {
            return nil
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    private static func file(_ key: String) -> URL {
        let base = (try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("hoops-\(key).json")
    }

    private static func cached<T: Decodable>(_ key: String) -> T? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? API.decoder.decode(T.self, from: data)
    }
}
