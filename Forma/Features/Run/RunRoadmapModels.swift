import Foundation
import SwiftUI

// MARK: - Best efforts, PRs, form, predictions (api Modules/Running/RunInsights.cs, TrainingForm.cs)

struct RunEffort: Decodable, Sendable, Identifiable {
    let label: String
    let distanceKm: Double
    let seconds: Double
    let pace: String
    let rank: Int
    let isPr: Bool
    var id: String { label }
}

struct RunPrHistoryPoint: Decodable, Sendable, Identifiable {
    let achievedAt: Date
    let seconds: Double
    let pace: String
    let runId: String
    var id: String { "\(runId)-\(seconds)" }
}

struct RunFormDay: Decodable, Sendable, Identifiable {
    let date: String
    let load: Double
    let fitness: Double
    let fatigue: Double
    let form: Double
    var id: String { date }
}

struct RunForm: Decodable, Sendable {
    let fitness: Double
    let fatigue: Double
    let form: Double
    let status: String
    let loadSource: String
    let days: [RunFormDay]
}

struct RunPredictionPoint: Decodable, Sendable, Identifiable {
    let weekEnd: String
    let vdot: Double?
    let seconds: Double?
    var id: String { weekEnd }
}

struct RunPredictionTrend: Decodable, Sendable {
    let distanceKm: Double
    let note: String
    let points: [RunPredictionPoint]
}

// MARK: - Training log + goals

struct RunLogDay: Decodable, Sendable, Identifiable {
    let date: String
    let distanceKm: Double
    let durationSeconds: Double
    let runs: Int
    let elevationM: Double
    let load: Double
    let mainType: String
    var id: String { date }
}

struct RunLogTotals: Decodable, Sendable {
    let distanceKm: Double
    let durationSeconds: Double
    let runs: Int
    let elevationM: Double
    let activeDays: Int
}

struct RunLogWeek: Decodable, Sendable, Identifiable {
    let weekStart: String
    let totals: RunLogTotals
    var id: String { weekStart }
}

struct RunGoalProgress: Decodable, Sendable, Identifiable {
    let id: String
    let period: String
    let metric: String
    let target: Double
    let current: Double
    let periodStart: String
    let periodEnd: String
    let fraction: Double
}

struct RunTrainingLog: Decodable, Sendable {
    let from: String
    let to: String
    let days: [RunLogDay]
    let weeks: [RunLogWeek]
    let year: Int
    let yearTotals: RunLogTotals
    let previousYearToDate: RunLogTotals?
    let goals: [RunGoalProgress]
}

struct RunGoalPayload: Encodable {
    let period: String
    let metric: String
    let target: Double
}

// MARK: - Segments

struct RunSegmentSummary: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let distanceKm: Double
    let elevationGainM: Double?
    let avgGradePercent: Double?
    let isMine: Bool
    let myEfforts: Int
    let myBestSeconds: Double?
    let createdAt: Date
}

struct RunLeaderboardRow: Decodable, Sendable, Identifiable {
    let rank: Int
    let userId: String
    let displayName: String
    let seconds: Double
    let achievedAt: Date
    let runId: String?
    let isMe: Bool
    var id: String { "\(rank)-\(userId)" }
}

struct RunLocalLegend: Decodable, Sendable {
    let userId: String
    let displayName: String
    let efforts: Int
    let isMe: Bool
}

struct RunSegmentEffort: Decodable, Sendable, Identifiable {
    let id: String
    let runId: String
    let startedAt: Date
    let elapsedSeconds: Double
    let pace: String
    let rank: Int
}

struct RunSegmentDetail: Decodable, Sendable {
    let segment: RunSegmentSummary
    let path: [[Double?]]
    let myEfforts: [RunSegmentEffort]
    let leaderboard: [RunLeaderboardRow]
    let localLegend: RunLocalLegend?
    let legendWindowDays: Int

    var points: [RunTrackPoint] { RunGeo.points(path) }
}

struct RunSegmentOnRun: Decodable, Sendable, Identifiable {
    let effortId: String
    let segmentId: String
    let name: String
    let distanceKm: Double
    let elapsedSeconds: Double
    let pace: String
    let startOffsetSeconds: Double
    let isPr: Bool
    let myRank: Int
    let myEfforts: Int
    var id: String { effortId }
}

struct RunCreateSegmentPayload: Encodable {
    let runId: String
    let startKm: Double
    let endKm: Double
    let name: String
}

struct RunNamePayload: Encodable { let name: String }

// MARK: - Social

struct RunKudosPerson: Decodable, Sendable, Identifiable {
    let userId: String
    let displayName: String
    var id: String { userId }
}

struct RunComment: Decodable, Sendable, Identifiable {
    let id: String
    let userId: String
    let displayName: String
    let body: String
    let createdAt: Date
    let canDelete: Bool
}

struct RunSocial: Decodable, Sendable {
    let kudosCount: Int
    let kudoed: Bool
    let kudos: [RunKudosPerson]
    let comments: [RunComment]
}

struct RunFriendRun: Decodable, Sendable {
    let id: String
    let userId: String
    let displayName: String
    let startedAt: Date
    let type: String
    let distanceKm: Double
    let durationSeconds: Double
    let pace: String
    let elevationGainM: Double?
    let notes: String?
    let splits: [RunSplitDTO]
    let social: RunSocial
}

struct RunCommentPayload: Encodable { let body: String }

// MARK: - Live share (Beacon-style link)

struct RunLiveShareCreated: Decodable, Sendable {
    let id: String
    let token: String
    let path: String
    let expiresAt: Date

    var url: URL { API.shared.url(path) }
}

struct RunLiveStartPayload: Encodable {
    var notifyFriendIds: [String]?
    var hours: Int?
}

struct RunLivePointsPayload: Encodable {
    let points: [[Double?]]
    let distanceKm: Double?
    let elapsedSeconds: Int?
}

// MARK: - Routes

struct RunRouteSummary: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let distanceKm: Double
    let elevationGainM: Double?
    let sourceRunId: String?
    let createdAt: Date
    let preview: [[Double]]
}

struct RunRoute: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let distanceKm: Double
    let elevationGainM: Double?
    let sourceRunId: String?
    let createdAt: Date
    let path: [[Double?]]

    var points: [RunTrackPoint] { RunGeo.points(path) }
}

struct RunCreateRoutePayload: Encodable {
    let name: String
    let waypoints: [[Double]]
    let snap: Bool
}

struct RunRouteFromRunPayload: Encodable { let name: String? }
struct RunPacingPayload: Encodable { let targetSeconds: Int }

struct RunPacingSplit: Decodable, Sendable, Identifiable {
    let km: Int
    let distanceKm: Double
    let seconds: Double
    let pace: String
    let gradePercent: Double
    let elevationChangeM: Double
    var id: Int { km }
}

struct RunPacingPlan: Decodable, Sendable {
    let targetSeconds: Double
    let flatPace: String
    let hasElevation: Bool
    let splits: [RunPacingSplit]
    let note: String
}

// MARK: - Coach: analysis, pace rule, adaptations (api Modules/Coaching)

struct RunStepResult: Decodable, Sendable, Identifiable {
    let index: Int
    let kind: String
    let zone: String?
    let targetFast: Double?
    let targetSlow: Double?
    let plannedKm: Double?
    let plannedSeconds: Double?
    let distanceKm: Double
    let seconds: Double
    let pace: Double?
    /// on, fast, slow or none (no target).
    let verdict: String
    var id: Int { index }
}

struct RunWhyItem: Decodable, Sendable, Identifiable {
    let code: String
    let text: String
    let params: [String: String]
    var id: String { code }
}

struct RunWorkoutAnalysis: Decodable, Sendable {
    let sessionId: String
    let title: String
    let workout: String?
    let type: String
    /// laps, track or summary.
    let source: String
    let steps: [RunStepResult]
    let workSteps: Int
    let workOnTarget: Int
    let overall: String?
    let plannedKm: Double
    let actualKm: Double
    let why: [RunWhyItem]
}

struct RunPaceSuggestion: Decodable, Sendable {
    let direction: String
    let currentVdot: Double
    let suggestedVdot: Double
    let sessionsUsed: Int
    let sessionsIgnored: Int
    let message: String
    let currentZones: RunPaceZones
    let suggestedZones: RunPaceZones
}

struct RunAdaptationResult: Decodable, Sendable {
    let changed: Int
    let code: String
}

struct RunPlanIdResult: Decodable, Sendable { let planId: String }

struct RunAcceptPacePayload: Encodable { let vdot: Double }
struct RunHolidayPayload: Encodable { let from: String; let to: String; let keepRunning: Bool }
struct RunUnwellPayload: Encodable { let days: Int; let sick: Bool }

struct RunPaceAdjust: Decodable, Sendable {
    let fast: Double
    let slow: Double
    let heatFactor: Double
    let gradeFactor: Double
}

// MARK: - Helpers

enum RunGeo {
    /// [[lat, lon, (seconds|elevation)?...]] from the API into track points (times are not needed for drawing).
    static func points(_ raw: [[Double?]]) -> [RunTrackPoint] {
        raw.enumerated().compactMap { i, p in
            guard p.count >= 2, let lat = p[0], let lon = p[1] else { return nil }
            return RunTrackPoint(lat: lat, lon: lon, t: Double(i), ele: p.count > 2 ? p[2] : nil)
        }
    }
}

/// Time zone offset the API expects (`tz` = minutes east of UTC).
enum RunTz {
    static var minutes: Int { TimeZone.current.secondsFromGMT() / 60 }
}

/// Copy for the roadmap features (English, like the rest of the app's run copy).
enum RunCopy2 {
    static func formStatus(_ s: String) -> String {
        switch s {
        case "building": "Building"
        case "overreaching": "Overreaching"
        case "productive": "Productive"
        case "maintaining": "Maintaining"
        case "fresh": "Fresh"
        case "rested": "Rested"
        default: s.capitalized
        }
    }

    static func formHint(_ s: String) -> String {
        switch s {
        case "building": "Not enough recent training to judge form yet. Keep logging runs."
        case "overreaching": "Fatigue is well above your fitness. Take a few genuinely easy days."
        case "productive": "Tired in the good way: this is where fitness gets built."
        case "maintaining": "Balanced load. You're holding your fitness."
        case "fresh": "Fatigue is low. A good time for a hard session or a race."
        case "rested": "Very fresh: a taper, or a break. Fitness slowly fades if it lasts."
        default: ""
        }
    }

    static func formColor(_ s: String) -> Color {
        switch s {
        case "overreaching": Theme.urgent
        case "productive": RunColors.green
        case "fresh", "rested": RunColors.cyan
        default: .secondary
        }
    }

    static func loadSource(_ s: String) -> String {
        switch s {
        case "heartRate": "Load from heart rate."
        case "mixed": "Load from heart rate where recorded, otherwise from time and effort."
        case "effort": "Load from time and how hard each run felt. Add heart rate for more accuracy."
        default: "No runs in this window yet."
        }
    }

    static func adjustment(_ a: String) -> String {
        switch a {
        case "easier": "Made easier"
        case "unwell": "Eased: unwell"
        case "holiday": "Holiday"
        case "return": "Easing back"
        case "moved": "Moved"
        case "repaced": "New paces"
        default: a.capitalized
        }
    }

    static func verdict(_ v: String) -> String {
        switch v {
        case "on": "On target"
        case "fast": "Fast"
        case "slow": "Slow"
        default: "–"
        }
    }

    static func verdictColor(_ v: String) -> Color {
        switch v {
        case "on": RunColors.green
        case "fast": Color(light: 0xff9f0a, dark: 0xff9f0a)
        case "slow": Color(light: 0x0a84ff, dark: 0x409cff)
        default: .secondary
        }
    }

    static func analysisSource(_ s: String) -> String {
        switch s {
        case "laps": "From the steps you recorded."
        case "track": "Steps found from your GPS track."
        default: "Judged on the whole run (no GPS track or laps)."
        }
    }

    static func goalPeriod(_ p: String) -> String {
        switch p { case "week": "This week"; case "month": "This month"; case "year": "This year"; default: p.capitalized }
    }

    static func goalMetric(_ m: String) -> String {
        switch m { case "distance": "Distance"; case "time": "Time"; case "runs": "Runs"; case "elevation": "Elevation"; default: m.capitalized }
    }

    @MainActor static func goalValue(_ metric: String, _ v: Double) -> String {
        switch metric {
        case "distance": "\(RunFmt.dist(v, 1)) \(RunFmt.distUnit)"
        case "time": RunFmt.shortDuration(v * 60)
        case "elevation": "\(Int(v.rounded())) m"
        default: "\(Int(v.rounded()))"
        }
    }

    static func difficulty(_ d: String) -> String {
        switch d { case "easier": "Easier"; case "harder": "Harder"; default: "Standard" }
    }

    static func terrain(_ t: String) -> String {
        switch t { case "rolling": "Rolling"; case "hilly": "Hilly"; default: "Flat" }
    }

    static func strengthTitle(_ category: String) -> String { category == "mobility" ? "Mobility" : "Strength" }
}

/// Downloads a file endpoint (GPX, FIT) into a temp file with the given name, for the share sheet.
enum RunFiles {
    static func download(_ path: String, fileName: String) async throws -> URL {
        let data = try await API.shared.send(API.shared.request("GET", path))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("forma-exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = fileName.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent(safe)
        try data.write(to: url, options: .atomic)
        return url
    }
}

struct RunShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// System share sheet for an exported file.
struct RunActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

extension View {
    /// Presents the share sheet for a downloaded file.
    func runShareSheet(_ file: Binding<RunShareFile?>) -> some View {
        sheet(item: file) { f in RunActivitySheet(items: [f.url]).presentationDetents([.medium, .large]) }
    }
}
