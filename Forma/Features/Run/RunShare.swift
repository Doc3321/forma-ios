import SwiftUI

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Entry point

/// Share a run: whole-run stickers (stats + route, route, big number, compact row, splits) and, for interval runs,
/// the reps-only stickers (rep bars, reps on the route, big rep pace). Loads the run's work intervals itself when
/// they weren't passed in. Units follow the user's metric/imperial setting; labels are English or Hebrew.
struct RunShareView: View {
    var run: RunActivity?
    let points: [RunTrackPoint]
    var intervals: RunWorkIntervals?
    var initial: String?

    @State private var loaded: RunWorkIntervals?

    private var reps: RunWorkIntervals? {
        let d = intervals ?? loaded
        return (d?.intervals.count ?? 0) >= 2 ? d : nil
    }

    var body: some View {
        ShareComposer(title: run == nil ? L("Share intervals", "שיתוף האינטרוולים") : L("Share run", "שיתוף הריצה"),
                      fileStem: "forma-run-\(DateOnly.string(run?.startedAt ?? intervals?.startedAt ?? Date()))",
                      templates: templates, initial: initial,
                      footnote: reps != nil ? L("Rep stickers show only the work: rests, warm-up and cool-down are left out.",
                                                "מדבקות החזרות מציגות רק את קטעי העבודה, בלי מנוחות, חימום ושחרור.") : nil)
            .task {
                guard intervals == nil, let id = run?.id else { return }
                loaded = try? await API.shared.get("/api/runs/\(id)/intervals", as: RunWorkIntervals.self)
            }
    }

    private var templates: [ShareTemplate] {
        var out: [ShareTemplate] = []
        let hasRoute = points.count >= 2
        if let r = run {
            let s = RunShareStats(run: r)
            if hasRoute {
                out.append(ShareTemplate(id: "stack", title: L("Stats + route", "נתונים + מסלול")) { RunStickerStack(s: s, points: points) })
                out.append(ShareTemplate(id: "route", title: L("Route", "מסלול")) { RunStickerRoute(s: s, points: points) })
            } else {
                out.append(ShareTemplate(id: "stack", title: L("Stats", "נתונים")) { RunStickerStack(s: s, points: []) })
            }
            out.append(ShareTemplate(id: "big", title: L("Big number", "מספר גדול")) { RunStickerBig(s: s) })
            out.append(ShareTemplate(id: "row", title: L("Compact", "שורה"), width: 360) { RunStickerRow(s: s) })
            let splits = r.splitList.filter { $0.distanceKm > 0 && $0.durationSeconds > 0 }
            if splits.count >= 2 && splits.count <= 26 {
                out.append(ShareTemplate(id: "splits", title: L("Splits", "ספליטים")) { RunStickerSplits(s: s, splits: splits) })
            }
        }
        if let d = reps {
            out.append(ShareTemplate(id: "reps", title: L("Reps", "חזרות")) { RunStickerReps(d: d) })
            if hasRoute {
                out.append(ShareTemplate(id: "repsRoute", title: L("Reps on route", "חזרות על המסלול")) { RunStickerRepsRoute(d: d, points: points) })
            }
            out.append(ShareTemplate(id: "repsBig", title: L("Rep pace", "קצב חזרות")) { RunStickerRepsBig(d: d) })
        }
        return out
    }
}

// MARK: - Formatting

/// A run's sticker numbers in the user's units.
@MainActor
struct RunShareStats {
    let title: String
    let date: String
    let distance: String
    let distanceUnit: String
    let distanceWord: String
    let pace: String
    let paceUnit: String
    let time: String
    let elevation: String?
    let elevationUnit: String
    let heartRate: Int?

    init(run r: RunActivity) {
        title = RunShareText.typeName(r.type)
        date = r.startedAt.formatted(.dateTime.day().month(.abbreviated).year())
        let unitDistance = RunFmt.toUnit(r.distanceKm)
        distance = RunFmt.dist(r.distanceKm, unitDistance >= 100 ? 1 : 2)
        distanceUnit = RunFmt.distUnit
        distanceWord = RunFmt.imperial ? L("Miles", "מייל") : L("Kilometers", "קילומטר")
        pace = RunFmt.pace(r.secondsPerKm)
        paceUnit = RunFmt.paceUnit
        time = Durations.clock(r.durationSeconds)
        elevation = r.elevationGainM.flatMap { $0 >= 1 ? RunShareText.elevation($0) : nil }
        elevationUnit = RunShareText.elevationUnit
        heartRate = (r.avgHeartRate ?? 0) > 0 ? r.avgHeartRate : nil
    }
}

@MainActor
enum RunShareText {
    static func typeName(_ t: String) -> String {
        switch t {
        case "Easy": L("Easy run", "ריצה קלה")
        case "Tempo": L("Tempo run", "ריצת טמפו")
        case "Threshold": L("Threshold run", "ריצת סף")
        case "Interval": L("Intervals", "אינטרוולים")
        case "Long": L("Long run", "ריצה ארוכה")
        case "Race": L("Race", "מרוץ")
        case "Recovery": L("Recovery run", "ריצת התאוששות")
        default: L("Run", "ריצה")
        }
    }

    static var elevationUnit: String { RunFmt.imperial ? "ft" : "m" }
    static func elevation(_ m: Double) -> String { "\(Int((RunFmt.imperial ? m * 3.28084 : m).rounded()))" }

    static var distanceLabel: String { L("Distance", "מרחק") }
    static var paceLabel: String { L("Pace", "קצב") }
    static var timeLabel: String { L("Time", "זמן") }
    static var elevationLabel: String { L("Elev gain", "טיפוס") }
    static var heartLabel: String { L("Avg HR", "דופק ממוצע") }
}

/// A label above a value, centred or leading.
private struct RunStickerStat: View {
    let label: String
    let value: String
    var unit: String?
    var size: CGFloat = 46
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            ShareLabel(label)
            ShareValue(value: value, unit: unit, size: size)
        }
    }
}

// MARK: - Whole-run stickers

/// Strava-style stacked sticker: three stats, the route, the mark.
struct RunStickerStack: View {
    let s: RunShareStats
    let points: [RunTrackPoint]

    var body: some View {
        VStack(spacing: 10) {
            ShareLabel(s.title, size: 14, color: ShareInk.green)
            RunStickerStat(label: RunShareText.distanceLabel, value: s.distance, unit: s.distanceUnit)
            RunStickerStat(label: RunShareText.paceLabel, value: s.pace, unit: s.paceUnit)
            RunStickerStat(label: RunShareText.timeLabel, value: s.time)
            if points.count >= 2 {
                ShareRoute(points: points, lineWidth: 4.5)
                    .frame(width: 240, height: 170)
                    .padding(.top, 4)
            }
            ShareBrandMark().padding(.top, 6)
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .shareLegible()
    }
}

/// The route large, one line of numbers under it.
struct RunStickerRoute: View {
    let s: RunShareStats
    let points: [RunTrackPoint]

    var body: some View {
        VStack(spacing: 14) {
            ShareRoute(points: points, lineWidth: 6)
                .frame(width: 300, height: 300)
            HStack(spacing: 10) {
                ShareValue(value: s.distance, unit: s.distanceUnit, size: 30)
                dot
                ShareValue(value: s.pace, unit: s.paceUnit, size: 30)
                dot
                ShareValue(value: s.time, size: 30)
            }
            .environment(\.layoutDirection, .leftToRight)
            ShareBrandMark(size: 12)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .shareLegible()
    }

    private var dot: some View { Circle().fill(ShareInk.green).frame(width: 5, height: 5) }
}

/// Nike Run Club-style hero: the distance huge, three numbers under a hairline.
struct RunStickerBig: View {
    let s: RunShareStats

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ShareLabel(s.title, size: 15, color: ShareInk.green)
                Spacer(minLength: 8)
                ShareLabel(s.date, size: 13)
            }
            Text(s.distance)
                .font(ShareFont.display(150, .heavy))
                .monospacedDigit()
                .foregroundStyle(ShareInk.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, -6)
                .padding(.bottom, -18)
                .environment(\.layoutDirection, .leftToRight)
            ShareLabel(s.distanceWord, size: 20, color: ShareInk.white)
            Rectangle().fill(ShareInk.white.opacity(0.45)).frame(height: 1).padding(.vertical, 14)
            HStack(alignment: .top, spacing: 0) {
                RunStickerStat(label: RunShareText.paceLabel, value: s.pace, size: 34, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RunStickerStat(label: RunShareText.timeLabel, value: s.time, size: 34, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let e = s.elevation {
                    RunStickerStat(label: RunShareText.elevationLabel, value: e, unit: s.elevationUnit, size: 34, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let hr = s.heartRate {
                    RunStickerStat(label: RunShareText.heartLabel, value: "\(hr)", size: 34, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ShareBrandMark(size: 12).padding(.top, 18)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 12)
        .shareLegible()
    }
}

/// One horizontal row of three numbers between hairlines: sits under a face or a finish-line photo.
struct RunStickerRow: View {
    let s: RunShareStats

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                RunStickerStat(label: RunShareText.distanceLabel, value: s.distance, unit: s.distanceUnit, size: 36)
                    .frame(maxWidth: .infinity)
                rule
                RunStickerStat(label: RunShareText.paceLabel, value: s.pace, unit: s.paceUnit, size: 36)
                    .frame(maxWidth: .infinity)
                rule
                RunStickerStat(label: RunShareText.timeLabel, value: s.time, size: 36)
                    .frame(maxWidth: .infinity)
            }
            ShareBrandMark(size: 11)
        }
        .padding(.vertical, 10)
        .shareLegible()
    }

    private var rule: some View { Rectangle().fill(ShareInk.white.opacity(0.45)).frame(width: 1, height: 44) }
}

/// Per-split pace bars (longer = faster), the fastest in green.
struct RunStickerSplits: View {
    let s: RunShareStats
    let splits: [RunSplitDTO]

    var body: some View {
        let paces = splits.map { $0.durationSeconds / $0.distanceKm }
        let fastest = paces.min() ?? 0
        let slowest = paces.max() ?? 0
        let fastestIndex = paces.firstIndex(of: fastest)
        let rowHeight: CGFloat = splits.count > 14 ? 13 : 18
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    ShareLabel(L("Splits", "ספליטים") + " · " + s.distanceUnit, size: 14, color: ShareInk.green)
                    ShareValue(value: s.distance, unit: s.distanceUnit, size: 40)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    ShareLabel(RunShareText.paceLabel)
                    ShareValue(value: s.pace, unit: s.paceUnit, size: 28)
                }
            }
            VStack(spacing: splits.count > 14 ? 3 : 5) {
                ForEach(Array(splits.enumerated()), id: \.offset) { i, split in
                    let width = slowest > fastest ? 0.35 + 0.65 * (slowest - paces[i]) / (slowest - fastest) : 1
                    let best = i == fastestIndex && splits.count > 1
                    HStack(spacing: 8) {
                        Text(split.distanceKm < RunFmt.splitKm * 0.95 ? String(format: "%.1f", RunFmt.toUnit(split.distanceKm)) : "\(i + 1)")
                            .font(ShareFont.display(rowHeight * 0.85, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(ShareInk.dim)
                            .frame(width: 24, alignment: .leading)
                        GeometryReader { g in
                            Capsule()
                                .fill(best ? ShareInk.green : ShareInk.white.opacity(0.9))
                                .frame(width: max(rowHeight, g.size.width * width), height: rowHeight * 0.62)
                                .frame(maxHeight: .infinity)
                        }
                        .frame(height: rowHeight)
                        Text(RunFmt.pace(paces[i]))
                            .font(ShareFont.display(rowHeight * 0.95, .bold))
                            .monospacedDigit()
                            .foregroundStyle(best ? ShareInk.green : ShareInk.white)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
            }
            ShareBrandMark(size: 12).frame(maxWidth: .infinity).padding(.top, 4)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 12)
        .shareLegible()
    }
}

// MARK: - Interval stickers (work reps only)

@MainActor
private enum RepText {
    static func headline(_ d: RunWorkIntervals) -> String { d.label ?? L("\(d.summary.reps) reps", "\(d.summary.reps) חזרות") }
    static func title(_ d: RunWorkIntervals) -> String {
        if let t = d.title, !t.isEmpty { return t }
        return L("Intervals", "אינטרוולים")
    }
    static var repPace: String { L("Rep pace", "קצב חזרות") }
    static var work: String { L("Work", "עבודה") }
    static var peak: String { L("Peak HR", "דופק שיא") }
}

/// The reps as bars (taller = faster), the best rep green, rep pace / work time / peak HR under them.
struct RunStickerReps: View {
    let d: RunWorkIntervals

    var body: some View {
        let reps = d.intervals
        let paces = reps.map { $0.pace ?? 0 }
        let valid = paces.filter { $0 > 0 }
        let fastest = valid.min() ?? 0
        let slowest = valid.max() ?? 0
        let showValues = reps.count <= 8
        let barWidth = min(34, max(8, (300 - CGFloat(reps.count - 1) * 6) / CGFloat(max(reps.count, 1))))
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                ShareLabel(RepText.title(d), size: 14, color: ShareInk.green)
                Text(RepText.headline(d))
                    .font(ShareFont.display(48, .heavy))
                    .foregroundStyle(ShareInk.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(reps.enumerated()), id: \.offset) { i, r in
                    let p = paces[i]
                    let h: CGFloat = p > 0 && slowest > fastest ? 0.4 + 0.6 * (slowest - p) / (slowest - fastest) : (p > 0 ? 1 : 0.15)
                    let best = r.index == d.summary.bestRepIndex
                    VStack(spacing: 4) {
                        if showValues {
                            Text(RunFmt.pace(r.pace))
                                .font(ShareFont.display(14, .bold))
                                .monospacedDigit()
                                .foregroundStyle(best ? ShareInk.green : ShareInk.white)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        RoundedRectangle(cornerRadius: min(6, barWidth / 2), style: .continuous)
                            .fill(best ? ShareInk.green : ShareInk.white.opacity(0.92))
                            .frame(width: barWidth, height: 120 * h)
                    }
                }
            }
            .frame(height: showValues ? 142 : 122, alignment: .bottom)
            .environment(\.layoutDirection, .leftToRight)
            HStack(alignment: .top, spacing: 0) {
                if let p = d.summary.avgPaceSecondsPerKm {
                    RunStickerStat(label: RepText.repPace, value: RunFmt.pace(Double(p)), unit: RunFmt.paceUnit, size: 32)
                        .frame(maxWidth: .infinity)
                }
                RunStickerStat(label: RepText.work, value: Durations.clock(Double(d.summary.totalSeconds)), size: 32)
                    .frame(maxWidth: .infinity)
                if let hr = d.summary.peakHeartRate {
                    RunStickerStat(label: RepText.peak, value: "\(hr)", size: 32)
                        .frame(maxWidth: .infinity)
                }
            }
            ShareBrandMark(size: 12).padding(.top, 2)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .shareLegible()
    }
}

/// Stacked rep stats over the route, with only the reps drawn in green.
struct RunStickerRepsRoute: View {
    let d: RunWorkIntervals
    let points: [RunTrackPoint]

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                ShareLabel(RepText.title(d), size: 14, color: ShareInk.green)
                Text(RepText.headline(d))
                    .font(ShareFont.display(44, .heavy))
                    .foregroundStyle(ShareInk.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            if let p = d.summary.avgPaceSecondsPerKm {
                RunStickerStat(label: RepText.repPace, value: RunFmt.pace(Double(p)), unit: RunFmt.paceUnit)
            }
            if let hr = d.summary.peakHeartRate {
                RunStickerStat(label: RepText.peak, value: "\(hr)", unit: "bpm")
            } else {
                RunStickerStat(label: RepText.work, value: Durations.clock(Double(d.summary.totalSeconds)))
            }
            ShareRoute(points: points, highlights: d.intervals.map { Double($0.startSeconds)...Double($0.startSeconds + $0.seconds) }, lineWidth: 4.5)
                .frame(width: 240, height: 170)
                .padding(.top, 4)
            ShareBrandMark().padding(.top, 6)
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .shareLegible()
    }
}

/// The average rep pace huge, the workout under it.
struct RunStickerRepsBig: View {
    let d: RunWorkIntervals

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShareLabel(RepText.title(d), size: 15, color: ShareInk.green)
            Text(RunFmt.pace(d.summary.avgPaceSecondsPerKm.map { Double($0) }))
                .font(ShareFont.display(140, .heavy))
                .monospacedDigit()
                .foregroundStyle(ShareInk.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, -4)
                .padding(.bottom, -16)
                .environment(\.layoutDirection, .leftToRight)
            ShareLabel("\(RepText.repPace) \(RunFmt.paceUnit)", size: 20, color: ShareInk.white)
            Rectangle().fill(ShareInk.white.opacity(0.45)).frame(height: 1).padding(.vertical, 14)
            HStack(alignment: .top, spacing: 0) {
                RunStickerStat(label: L("Workout", "אימון"), value: RepText.headline(d), size: 32, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let hr = d.summary.peakHeartRate {
                    RunStickerStat(label: RepText.peak, value: "\(hr)", size: 32, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    RunStickerStat(label: RepText.work, value: Durations.clock(Double(d.summary.totalSeconds)), size: 32, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ShareBrandMark(size: 12).padding(.top, 18)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 12)
        .shareLegible()
    }
}
