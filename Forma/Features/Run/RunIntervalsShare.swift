import SwiftUI

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Models (GET /api/runs/{id}/intervals)

/// A run's work intervals only: no warm-up, rests or cool-down. Source: laps (the watch's structured-workout laps),
/// effort (free laps told apart by pace and heart rate), plan (the planned steps aligned from the start) or none.
struct RunWorkIntervals: Decodable, Sendable {
    let runId: String
    let startedAt: Date
    let title: String?
    let label: String?
    let source: String
    let intervals: [RunWorkRep]
    let summary: RunWorkSummary
}

struct RunWorkRep: Decodable, Sendable, Identifiable {
    let index: Int
    let startSeconds: Int
    let seconds: Int
    let distanceKm: Double?
    let paceSecondsPerKm: Int?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    let elevationGainM: Double?
    let cadenceSpm: Int?
    /// [secondsIntoRep, bpm]
    let heartRate: [[Int]]?

    var id: Int { index }
    var pace: Double? { paceSecondsPerKm.map { Double($0) } }
}

struct RunWorkSummary: Decodable, Sendable {
    let reps: Int
    let totalSeconds: Int
    let totalKm: Double
    let avgPaceSecondsPerKm: Int?
    let avgHeartRate: Int?
    let peakHeartRate: Int?
    let elevationGainM: Double?
    let bestRepIndex: Int?
}

// MARK: - Run detail section

/// The reps of an interval run (two or more) with a "Share intervals" action: a Strava-style transparent overlay of just the work.
struct RunIntervalsSection: View {
    let runId: String
    /// The run's GPS track, for the route on the overlay (reps drawn thicker).
    var points: [RunTrackPoint] = []
    @State private var data: RunWorkIntervals?
    @State private var sharing = false

    var body: some View {
        Group {
            if let d = data, d.intervals.count >= 2 {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: L("Work intervals", "קטעי עבודה"), count: d.intervals.count)
                    Card {
                        HStack {
                            Text(d.label ?? L("\(d.summary.reps) reps", "\(d.summary.reps) חזרות")).font(.headline)
                            Spacer()
                            if let hr = d.summary.avgHeartRate {
                                Label("\(hr)", systemImage: "heart.fill").font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(RunColors.pink)
                            }
                        }
                        ForEach(d.intervals) { r in
                            Divider()
                            HStack(spacing: 10) {
                                Text("\(r.index)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                                Text(Durations.clock(Double(r.seconds))).font(.subheadline.weight(.semibold).monospacedDigit())
                                Text("\(RunFmt.pace(r.pace)) \(RunFmt.paceUnit)").font(.subheadline.monospacedDigit())
                                    .foregroundStyle(r.index == d.summary.bestRepIndex ? RunColors.green : .primary)
                                Spacer()
                                if let e = r.elevationGainM, e >= 1 {
                                    Text("+\(Int(e.rounded())) m").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Text(r.avgHeartRate.map { "\($0)" } ?? "–").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        }
                        Button { sharing = true } label: {
                            Label(L("Share intervals", "שיתוף האינטרוולים"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.accent)
                        .padding(.top, 4)
                    }
                }
                .sheet(isPresented: $sharing) { RunIntervalsShareSheet(data: d, points: points) }
            }
        }
        .task { data = try? await API.shared.get("/api/runs/\(runId)/intervals", as: RunWorkIntervals.self) }
    }
}

// MARK: - Share sheet

struct RunIntervalsShareSheet: View {
    let data: RunWorkIntervals
    let points: [RunTrackPoint]
    @Environment(\.dismiss) private var dismiss
    @State private var share: RunShareFile?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Preview over a photo-like backdrop: the image itself is transparent.
                    RunIntervalsOverlay(data: data, points: points)
                        .scaleEffect(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            LinearGradient(colors: [Color(red: 0.36, green: 0.45, blue: 0.52), Color(red: 0.55, green: 0.47, blue: 0.36),
                                                    Color(red: 0.22, green: 0.26, blue: 0.22)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: .rect(cornerRadius: 22, style: .continuous))

                    Button { export() } label: {
                        Label(L("Share image", "שיתוף תמונה"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .tint(Theme.accent)

                    Button { copy() } label: {
                        Label(L("Copy for Instagram story", "העתקה לסטורי באינסטגרם"), systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)

                    Text(L("A transparent sticker of just the work intervals: put it over your own photo. Rests, warm-up and cool-down are left out.",
                           "מדבקה שקופה של קטעי העבודה בלבד, לשים מעל תמונה שלך. בלי מנוחות, חימום ושחרור."))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .navigationTitle(L("Share intervals", "שיתוף האינטרוולים"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close", "סגירה")) { dismiss() }
                }
            }
            .runShareSheet($share)
        }
    }

    /// The overlay as a PNG with alpha, at 3x.
    private func png() -> Data? {
        let overlay = RunIntervalsOverlay(data: data, points: points)
            .environment(\.layoutDirection, CoachL10n.isHebrew ? .rightToLeft : .leftToRight)
        let renderer = ImageRenderer(content: overlay)
        renderer.scale = 3
        renderer.isOpaque = false
        return renderer.uiImage?.pngData()
    }

    private func export() {
        guard let png = png() else {
            Toaster.shared.show(L("The image couldn't be created.", "לא ניתן היה ליצור את התמונה."), error: true)
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("forma-intervals-\(DateOnly.string(data.startedAt)).png")
        do {
            try png.write(to: url, options: .atomic)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            share = RunShareFile(url: url)
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }

    /// Instagram pastes a copied PNG as a story sticker (alpha kept).
    private func copy() {
        guard let png = png() else {
            Toaster.shared.show(L("The image couldn't be created.", "לא ניתן היה ליצור את התמונה."), error: true)
            return
        }
        UIPasteboard.general.setData(png, forPasteboardType: "public.png")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toaster.shared.show(L("Copied. Paste it into your Instagram story.", "הועתק. אפשר להדביק בסטורי באינסטגרם."))
    }
}

// MARK: - The overlay

/// Strava-style transparent overlay of the reps only: title in FORMA green, the workout ("6 × 60 s"), three stacked stats
/// (rep pace, peak heart rate, climb), the route with the reps drawn thicker in green, and a small wordmark. A soft dark
/// shadow keeps it readable on any photo. Plain stacks and shapes only (ImageRenderer draws no lazy views).
struct RunIntervalsOverlay: View {
    let data: RunWorkIntervals
    let points: [RunTrackPoint]

    /// FORMA green (Theme.accent, dark variant 0x30d17c), fixed: the overlay goes on photos, not on the app background.
    private var green: Color { Color(red: 0.188, green: 0.820, blue: 0.486) }

    private struct Stat: Identifiable {
        let id: Int
        let label: String
        let value: String
        let unit: String
    }

    private var stats: [Stat] {
        let s = data.summary
        var out: [Stat] = []
        if let p = s.avgPaceSecondsPerKm {
            out.append(Stat(id: 0, label: L("Rep pace", "קצב חזרות"), value: RunFmt.pace(Double(p)), unit: RunFmt.paceUnit))
        }
        if let hr = s.peakHeartRate {
            out.append(Stat(id: 1, label: L("Peak HR", "דופק שיא"), value: "\(hr)", unit: "bpm"))
        }
        if let e = s.elevationGainM {
            out.append(Stat(id: 2, label: L("Climb", "טיפוס"), value: "\(Int(max(0, e).rounded()))", unit: "m"))
        }
        return out
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                if let t = data.title, !t.isEmpty {
                    Text(t.uppercased())
                        .font(.system(size: 15, weight: .heavy)).tracking(1.5)
                        .foregroundStyle(green).lineLimit(1).minimumScaleFactor(0.6)
                }
                Text(data.label ?? L("\(data.summary.reps) reps", "\(data.summary.reps) חזרות"))
                    .font(.system(size: 40, weight: .black).width(.condensed))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            }
            ForEach(stats) { s in
                VStack(spacing: 0) {
                    Text(s.label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(s.value).font(.system(size: 36, weight: .bold).monospacedDigit())
                        Text(s.unit).font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                }
            }
            if points.count >= 2 {
                RunIntervalsRoute(points: points, reps: data.intervals, green: green, size: CGSize(width: 220, height: 150))
                    .padding(.top, 4)
            }
            Text(verbatim: "FORMA")
                .font(.system(size: 12, weight: .heavy)).tracking(3)
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(24)
        .frame(width: 320)
        .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 1)
        .environment(\.colorScheme, .dark)
    }
}

/// The run's route: the whole run as a thin white line, the work reps over it thicker in green, a white dot at the start.
struct RunIntervalsRoute: View {
    let points: [RunTrackPoint]
    let reps: [RunWorkRep]
    let green: Color
    let size: CGSize

    private struct P {
        let pt: CGPoint
        let t: Double
    }

    /// Equirectangular projection fitted into the frame, aspect kept; thinned to at most ~1500 points.
    private var projected: [P] {
        let step = max(1, points.count / 1500)
        let pts = stride(from: 0, to: points.count, by: step).map { points[$0] }
        guard let minLat = pts.map(\.lat).min(), let maxLat = pts.map(\.lat).max(),
              let minLon = pts.map(\.lon).min(), let maxLon = pts.map(\.lon).max() else { return [] }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * k, 1e-9)
        let h = max(maxLat - minLat, 1e-9)
        let pad = 8.0
        let scale = min((Double(size.width) - 2 * pad) / w, (Double(size.height) - 2 * pad) / h)
        let ox = (Double(size.width) - w * scale) / 2
        let oy = (Double(size.height) - h * scale) / 2
        return pts.map { p in
            P(pt: CGPoint(x: ox + (p.lon - minLon) * k * scale, y: oy + (maxLat - p.lat) * scale), t: p.t)
        }
    }

    private func line(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        return path
    }

    var body: some View {
        let all = projected
        let segments: [[CGPoint]] = reps.map { r in
            let from = Double(r.startSeconds)
            let to = from + Double(r.seconds)
            return all.filter { $0.t >= from && $0.t <= to }.map(\.pt)
        }
        ZStack(alignment: .topLeading) {
            line(all.map(\.pt))
                .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                line(seg).stroke(green, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let start = all.first {
                Circle().fill(Color.white).frame(width: 9, height: 9).position(start.pt)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
