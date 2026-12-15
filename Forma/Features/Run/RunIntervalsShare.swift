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

/// The reps of an interval run (two or more) with a "Share intervals" action: opens the share screen on the reps-only stickers (RunShare.swift).
struct RunIntervalsSection: View {
    let runId: String
    /// The whole run, so the share screen also offers the whole-run stickers.
    var run: RunActivity?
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
                .sheet(isPresented: $sharing) { RunShareView(run: run, points: points, intervals: d, initial: "reps") }
            }
        }
        .task { data = try? await API.shared.get("/api/runs/\(runId)/intervals", as: RunWorkIntervals.self) }
    }
}
