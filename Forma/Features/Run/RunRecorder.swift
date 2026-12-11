import AVFoundation
import CoreLocation
import Foundation
import Observation
import UIKit

/// GPS recording for runs and rides (port of web/src/lib/run/recorder.ts). Location samples are folded into a
/// `RunRecording` (distance, splits, elevation, guided-workout step progress). Recording keeps going with the screen
/// locked (background location mode + CLBackgroundActivitySession) and is mirrored to disk, so a crash or a killed app
/// never loses a run: it comes back paused on next launch.

enum RunRecKind: String, Codable, Sendable { case run, ride }
enum RunRecStatus: String, Codable, Sendable { case running, paused, finished }
enum RunGpsStatus: Sendable { case acquiring, good, weak, denied }

struct RunRecSplit: Codable, Sendable {
    var distanceKm: Double
    var durationSeconds: Double
    var elevationGainM: Double
}

struct RunRecording: Codable, Sendable {
    var id: String
    var kind: RunRecKind
    var sessionId: String?
    var startedAt: Date
    var finishedAt: Date?
    var savedAt: Date?
    var status: RunRecStatus
    /// Moving seconds banked before the current running segment.
    var accumulated: Double
    /// Wall clock when the current running segment began; nil while paused.
    var resumedAt: Date?
    var points: [RunTrackPoint]
    var distanceKm: Double
    var elevationGainM: Double
    var maxSpeedKmh: Double
    var currentSpeedKmh: Double
    var splits: [RunRecSplit]
    var splitStartKm: Double
    var splitStartT: Double
    var splitStartGain: Double
    /// The next accepted point starts a new segment (after a pause) and adds no distance.
    var breakNext: Bool
    var lastEle: Double?
    var stepIndex: Int
    var stepStartKm: Double
    var stepStartT: Double
    /// One lap per finished workout step (sent with the run for exact step-vs-target analysis). Optional so recordings
    /// saved by older builds still load.
    var laps: [RunLapPayload]?
    /// Live share link (Beacon-style) while it's on, and the last track second already sent.
    var liveShareId: String?
    var livePath: String?
    var liveSentT: Double?

    init(kind: RunRecKind, sessionId: String?, now: Date) {
        id = UUID().uuidString.lowercased()
        self.kind = kind
        self.sessionId = sessionId
        startedAt = now
        status = .running
        accumulated = 0
        resumedAt = now
        points = []
        distanceKm = 0
        elevationGainM = 0
        maxSpeedKmh = 0
        currentSpeedKmh = 0
        splits = []
        splitStartKm = 0
        splitStartT = 0
        splitStartGain = 0
        breakNext = false
        stepIndex = 0
        stepStartKm = 0
        stepStartT = 0
    }

    func elapsed(at now: Date) -> Double {
        guard status == .running, let r = resumedAt else { return accumulated }
        return accumulated + max(0, now.timeIntervalSince(r))
    }

    var trackPayload: [[Double?]]? { points.count >= 2 ? points.map(\.array) : nil }
}

struct RunStepState {
    let index: Int
    let step: RunStep?
    let progress: Double
    let remaining: Double
    let byDistance: Bool
    let done: Bool
}

private enum RunRecEvent {
    case split(index: Int, seconds: Double)
    case step(index: Int)
    case workoutDone
}

/// Where the current pace sits against the step's target range.
enum RunPaceBand: Sendable { case slow, onTarget, fast }

@MainActor @Observable
final class RunRecorder {
    static let run = RunRecorder(kind: .run)
    static let ride = RunRecorder(kind: .ride)

    let kind: RunRecKind
    private(set) var rec: RunRecording?
    private(set) var gps: RunGpsStatus = .acquiring
    private(set) var accuracy: Double?
    private(set) var now = Date()
    /// Flattened steps of the guided workout (empty for an open run).
    var steps: [RunStep] = []
    var voice: Bool { didSet { UserDefaults.standard.set(!voice, forKey: "forma.\(kind.rawValue).voiceOff") } }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let helper = RunLocationHelper()
    @ObservationIgnored private let speech = AVSpeechSynthesizer()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var lastPaceCue = Date.distantPast
    @ObservationIgnored private var outOfRangeSince: Date?
    @ObservationIgnored private var outOfRangeBand: RunPaceBand?
    @ObservationIgnored private var halfwayCued: Int?
    @ObservationIgnored private var liveSending = false
    @ObservationIgnored private var lastLiveSend = Date.distantPast
    /// The public live link while sharing (shown with ShareLink).
    private(set) var liveURL: URL?
    private(set) var liveError: String?

    private var maxAccuracy: Double { kind == .run ? 35 : 30 }
    /// Faster than this between two samples is a GPS glitch (m/s): ~43 km/h running, ~90 km/h riding.
    private var maxSpeed: Double { kind == .run ? 12 : 25 }
    private let minMove = 3.0

    private init(kind: RunRecKind) {
        self.kind = kind
        voice = !UserDefaults.standard.bool(forKey: "forma.\(kind.rawValue).voiceOff")
        helper.owner = self
        manager.delegate = helper
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = kind == .run ? .fitness : .otherNavigation
        speech.delegate = helper
        rec = Self.load(kind)
        if let path = rec?.livePath { liveURL = API.shared.url(path) }
        // A recording that was running when the app died comes back paused at the last saved moment.
        if var r = rec, r.status == .running {
            let until = r.savedAt ?? r.resumedAt ?? Date()
            r.accumulated += max(0, until.timeIntervalSince(r.resumedAt ?? until))
            r.resumedAt = nil
            r.status = .paused
            rec = r
            persist(force: true)
        }
        updateAuthorization()
    }

    var isActive: Bool { rec != nil && rec?.status != .finished }
    var elapsed: Double { rec?.elapsed(at: now) ?? 0 }
    var splitKm: Double { RunFmt.splitKm }

    // MARK: lifecycle

    /// Starts GPS so the fix is ready at Start (call when the record screen appears).
    func warmUp() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        if !watching {
            watching = true
            manager.startUpdatingLocation()
        }
        startTimer()
    }

    /// Stops GPS when the record screen goes away and nothing is being recorded.
    func coolDown() {
        guard rec?.status != .running else { return }
        stopWatching()
    }

    func start(sessionId: String?) {
        let n = Date()
        rec = RunRecording(kind: kind, sessionId: sessionId, now: n)
        now = n
        beginBackground()
        warmUp()
        persist(force: true)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        if let first = steps.first { speak(spokenStep(first)) }
    }

    func pause() {
        guard var r = rec, r.status == .running else { return }
        let n = Date()
        r.accumulated = r.elapsed(at: n)
        r.resumedAt = nil
        r.status = .paused
        r.currentSpeedKmh = 0
        rec = r
        persist(force: true)
        speak("Paused.")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func resume() {
        guard var r = rec, r.status == .paused else { return }
        r.status = .running
        r.resumedAt = Date()
        r.breakNext = true
        rec = r
        beginBackground()
        warmUp()
        persist(force: true)
        speak("Resumed.")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Closes the recording and adds the final partial split.
    func finish() {
        guard var r = rec, r.status != .finished else { return }
        let n = Date()
        r.accumulated = r.elapsed(at: n)
        r.resumedAt = nil
        let rest = r.distanceKm - r.splitStartKm
        if rest > 0.05 {
            r.splits.append(RunRecSplit(distanceKm: (rest * 1000).rounded() / 1000,
                                        durationSeconds: max(1, (r.accumulated - r.splitStartT).rounded()),
                                        elevationGainM: ((r.elevationGainM - r.splitStartGain) * 10).rounded() / 10))
        }
        if r.stepIndex < steps.count, r.accumulated - r.stepStartT >= 1 {
            r.laps = (r.laps ?? []) + [RunLapPayload(step: r.stepIndex, seconds: Int((r.accumulated - r.stepStartT).rounded()),
                                                     distanceKm: ((r.distanceKm - r.stepStartKm) * 1000).rounded() / 1000)]
        }
        r.status = .finished
        r.finishedAt = n
        r.currentSpeedKmh = 0
        rec = r
        persist(force: true)
        Task { await stopLiveShare() }
        endBackground()
        stopWatching()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func discard() {
        if rec?.liveShareId != nil { Task { await stopLiveShare() } }
        liveURL = nil
        rec = nil
        steps = []
        Self.remove(kind)
        endBackground()
        stopWatching()
    }

    // MARK: state

    func stepState() -> RunStepState? {
        guard let r = rec, !steps.isEmpty else { return nil }
        return Self.stepState(r, steps, now)
    }

    /// Pace over the last ~20 s of samples, s/km; nil when standing or not enough data.
    var currentPace: Double? {
        guard let pts = rec?.points, pts.count >= 2, rec?.status == .running else { return nil }
        let end = pts[pts.count - 1]
        var meters = 0.0
        var i = pts.count - 1
        while i > 0 && end.t - pts[i - 1].t <= 20 {
            meters += RunTrack.haversineM(pts[i - 1].lat, pts[i - 1].lon, pts[i].lat, pts[i].lon)
            i -= 1
        }
        let secs = end.t - pts[i].t
        if secs < 4 || meters < 8 { return nil }
        let pace = secs / (meters / 1000)
        return pace > 1800 ? nil : pace
    }

    var averagePace: Double? {
        guard let r = rec, r.distanceKm > 0.02 else { return nil }
        return elapsed / r.distanceKm
    }

    /// Lap button: ends the current step now (whatever is left of it) and moves to the next.
    func skipStep() {
        guard var r = rec, r.status == .running, r.stepIndex < steps.count else { return }
        let n = Date()
        let t = r.elapsed(at: n)
        r.laps = (r.laps ?? []) + [RunLapPayload(step: r.stepIndex, seconds: max(Int((t - r.stepStartT).rounded()), 1),
                                                 distanceKm: (max(r.distanceKm - r.stepStartKm, 0) * 1000).rounded() / 1000)]
        r.stepIndex += 1
        r.stepStartKm = r.distanceKm
        r.stepStartT = t
        rec = r
        outOfRangeSince = nil
        persist(force: true)
        handle([r.stepIndex < steps.count ? .step(index: r.stepIndex) : .workoutDone])
    }

    /// Current pace against the active step's range (nil without a paced step or a pace yet).
    var paceBand: RunPaceBand? {
        guard let s = stepState()?.step, let pace = currentPace, let fast = s.paceFast, let slow = s.paceSlow, fast > 0, slow > 0 else { return nil }
        if pace > slow + 5 { return .slow }
        if pace < fast - 5 { return .fast }
        return .onTarget
    }

    // MARK: live share

    /// Starts a live share link; points are sent about every 20 s while recording.
    func startLiveShare(notify friendIds: [String] = []) async {
        guard var r = rec, r.liveShareId == nil else { return }
        do {
            let created = try await API.shared.post("/api/live", RunLiveStartPayload(notifyFriendIds: friendIds.isEmpty ? nil : friendIds, hours: 6),
                                                    as: RunLiveShareCreated.self)
            r = rec ?? r
            r.liveShareId = created.id
            r.livePath = created.path
            r.liveSentT = -1
            rec = r
            liveURL = created.url
            liveError = nil
            persist(force: true)
            await sendLivePoints(force: true)
        } catch {
            liveError = error.localizedDescription
        }
    }

    func stopLiveShare() async {
        guard var r = rec, let id = r.liveShareId else { liveURL = nil; return }
        await sendLivePoints(force: true)
        try? await API.shared.post("/api/live/\(id)/end")
        r = rec ?? r
        r.liveShareId = nil
        r.livePath = nil
        r.liveSentT = nil
        rec = r
        liveURL = nil
        persist(force: true)
    }

    private func sendLivePoints(force: Bool) async {
        guard let r = rec, let id = r.liveShareId, !liveSending else { return }
        let n = Date()
        if !force && n.timeIntervalSince(lastLiveSend) < 20 { return }
        let after = r.liveSentT ?? -1
        let fresh = r.points.filter { $0.t > after }.suffix(500)
        liveSending = true
        lastLiveSend = n
        defer { liveSending = false }
        do {
            try await API.shared.post("/api/live/\(id)/points", RunLivePointsPayload(
                points: fresh.map { [$0.lat, $0.lon, $0.t] }, distanceKm: (r.distanceKm * 100).rounded() / 100,
                elapsedSeconds: Int(r.elapsed(at: n).rounded())))
            if let last = fresh.last, var cur = rec, cur.liveShareId == id {
                cur.liveSentT = last.t
                rec = cur
            }
            liveError = nil
        } catch let e as APIError where e.code == "live_ended" || e.status == 404 {
            // Expired or ended elsewhere: stop sending.
            if var cur = rec { cur.liveShareId = nil; cur.livePath = nil; rec = cur }
            liveURL = nil
        } catch {
            liveError = error.localizedDescription
        }
    }

    // MARK: location

    fileprivate func updateAuthorization() {
        switch manager.authorizationStatus {
        case .denied, .restricted: gps = .denied
        default: if gps == .denied { gps = .acquiring }
        }
    }

    fileprivate func locationFailed(_ error: Error) {
        if let e = error as? CLError, e.code == .denied { gps = .denied } else if gps != .denied { gps = .weak }
    }

    fileprivate func handle(_ locations: [CLLocation]) {
        for loc in locations {
            let acc = loc.horizontalAccuracy
            guard acc >= 0 else { continue }
            accuracy = acc
            gps = acc <= maxAccuracy ? .good : .weak
            guard var r = rec, r.status == .running else { continue }
            let stamp = loc.timestamp
            let events = addSample(&r, loc, at: stamp)
            let stepEvents = Self.advance(&r, steps, stamp)
            rec = r
            handle(events + stepEvents)
        }
        persist(force: false)
    }

    private func addSample(_ r: inout RunRecording, _ loc: CLLocation, at stamp: Date) -> [RunRecEvent] {
        guard loc.horizontalAccuracy <= maxAccuracy else { return [] }
        let t = r.elapsed(at: stamp)
        let ele: Double? = loc.verticalAccuracy > 0 ? loc.altitude : nil
        let point = RunTrackPoint(lat: (loc.coordinate.latitude * 1e6).rounded() / 1e6,
                                  lon: (loc.coordinate.longitude * 1e6).rounded() / 1e6,
                                  t: t.rounded(), ele: ele.map { ($0 * 10).rounded() / 10 })
        guard let last = r.points.last, !r.breakNext else {
            r.points.append(point)
            r.breakNext = false
            if let ele { r.lastEle = ele }
            return []
        }
        let meters = RunTrack.haversineM(last.lat, last.lon, point.lat, point.lon)
        let dt = max(t - last.t, 0.5)
        if meters < minMove || meters / dt > maxSpeed { return [] }

        // Speed (rides): the GPS chip's own speed is smoother than point-to-point.
        let kmh = loc.speed >= 0 ? loc.speed * 3.6 : meters / dt * 3.6
        r.currentSpeedKmh = kmh
        r.maxSpeedKmh = max(r.maxSpeedKmh, kmh)

        // Elevation gain with 2 m hysteresis so GPS noise doesn't add up.
        if let e = ele {
            if let le = r.lastEle {
                if e - le > 2 { r.elevationGainM += e - le; r.lastEle = e } else if le - e > 2 { r.lastEle = e }
            } else {
                r.lastEle = e
            }
        }

        let prevKm = r.distanceKm
        let distanceKm = prevKm + meters / 1000
        var events: [RunRecEvent] = []
        if kind == .run {
            // Split boundaries may fall between samples: interpolate the crossing time.
            while distanceKm - r.splitStartKm >= splitKm {
                let boundary = r.splitStartKm + splitKm
                let fraction = (boundary - prevKm) / max(distanceKm - prevKm, 1e-9)
                let crossT = last.t + (t - last.t) * min(max(fraction, 0), 1)
                let duration = max(1, (crossT - r.splitStartT).rounded())
                r.splits.append(RunRecSplit(distanceKm: (splitKm * 1000).rounded() / 1000, durationSeconds: duration,
                                            elevationGainM: ((r.elevationGainM - r.splitStartGain) * 10).rounded() / 10))
                events.append(.split(index: r.splits.count, seconds: duration))
                r.splitStartKm = boundary
                r.splitStartT = crossT
                r.splitStartGain = r.elevationGainM
            }
        }
        r.distanceKm = distanceKm
        r.points.append(point)
        return events
    }

    // MARK: guided steps

    static func stepState(_ r: RunRecording, _ steps: [RunStep], _ now: Date) -> RunStepState {
        guard r.stepIndex < steps.count else {
            return RunStepState(index: r.stepIndex, step: nil, progress: 1, remaining: 0, byDistance: false, done: !steps.isEmpty)
        }
        let step = steps[r.stepIndex]
        let byDistance = (step.distanceKm ?? 0) > 0
        let target = byDistance ? (step.distanceKm ?? 0) : (step.durationSeconds ?? 0)
        let value = byDistance ? r.distanceKm - r.stepStartKm : r.elapsed(at: now) - r.stepStartT
        return RunStepState(index: r.stepIndex, step: step, progress: target > 0 ? min(value / target, 1) : 1,
                            remaining: max(target - value, 0), byDistance: byDistance, done: false)
    }

    /// Moves to the next step once the current one's distance or time is covered.
    private static func advance(_ r: inout RunRecording, _ steps: [RunStep], _ now: Date) -> [RunRecEvent] {
        var events: [RunRecEvent] = []
        while r.stepIndex < steps.count && stepState(r, steps, now).remaining <= 0 {
            let step = steps[r.stepIndex]
            let byDistance = (step.distanceKm ?? 0) > 0
            // Carry the overshoot of a distance step into the next so totals stay honest.
            let t = byDistance ? r.elapsed(at: now) : r.stepStartT + (step.durationSeconds ?? 0)
            let km = byDistance ? r.stepStartKm + (step.distanceKm ?? 0) : r.distanceKm
            r.laps = (r.laps ?? []) + [RunLapPayload(step: r.stepIndex, seconds: max(Int((t - r.stepStartT).rounded()), 1),
                                                     distanceKm: (max(km - r.stepStartKm, 0) * 1000).rounded() / 1000)]
            r.stepIndex += 1
            r.stepStartKm = km
            r.stepStartT = t
            events.append(r.stepIndex < steps.count ? .step(index: r.stepIndex) : .workoutDone)
        }
        return events
    }

    private func handle(_ events: [RunRecEvent]) {
        for e in events {
            switch e {
            case .split(let index, let seconds):
                let unit = RunFmt.imperial ? "miles" : "kilometres"
                speak("\(index) \(index == 1 ? String(unit.dropLast()) : unit). Pace \(spokenDuration(seconds)).")
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case .step(let index):
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                if index < steps.count { speak(spokenStep(steps[index])) }
            case .workoutDone:
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                speak("Workout complete. Great job.")
            }
        }
    }

    private func tick() {
        let n = Date()
        now = n
        guard var r = rec, r.status == .running else { return }
        let events = Self.advance(&r, steps, n)
        if !events.isEmpty { rec = r; handle(events) }
        halfwayCue()
        paceCoaching(n)
        if r.liveShareId != nil { Task { await sendLivePoints(force: false) } }
        persist(force: false)
    }

    /// "Halfway" once per step, for steps long enough to need it (3+ minutes or 800 m+).
    private func halfwayCue() {
        guard let state = stepState(), let s = state.step, state.progress >= 0.5, halfwayCued != state.index else { return }
        let long = (s.durationSeconds ?? 0) >= 180 || (s.distanceKm ?? 0) >= 0.8
        halfwayCued = state.index
        guard long else { return }
        let left = state.byDistance
            ? (state.remaining < 1 && !RunFmt.imperial ? "\(Int((state.remaining * 1000).rounded())) metres" : "\(RunFmt.dist(state.remaining, 1)) \(RunFmt.imperial ? "miles" : "kilometres")")
            : spokenDuration(state.remaining)
        speak("Halfway. \(left) to go.")
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    /// "Too fast" / "too slow" only after the pace has stayed outside the target range for 20 s, at most every 45 s,
    /// and only once the runner has settled into a paced step.
    private func paceCoaching(_ n: Date) {
        guard kind == .run, let r = rec, let state = stepState(), let s = state.step, let pace = currentPace,
              let fast = s.paceFast, let slow = s.paceSlow, s.kind != "stride", s.kind != "hill" else {
            outOfRangeSince = nil
            return
        }
        let band: RunPaceBand = pace > slow + 10 ? .slow : pace < fast - 8 ? .fast : .onTarget
        if band == .onTarget || band != outOfRangeBand {
            outOfRangeBand = band == .onTarget ? nil : band
            outOfRangeSince = band == .onTarget ? nil : n
            return
        }
        let inStep = r.elapsed(at: n) - r.stepStartT
        guard inStep >= 30, let since = outOfRangeSince, n.timeIntervalSince(since) >= 20, n.timeIntervalSince(lastPaceCue) >= 45 else { return }
        lastPaceCue = n
        outOfRangeSince = n
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        speak(band == .slow ? "Too slow. Pick it up a little. Target \(RunFmt.pace(fast)) to \(RunFmt.pace(slow))."
                            : "Too fast. Ease off a little. Target \(RunFmt.pace(fast)) to \(RunFmt.pace(slow)).")
    }

    // MARK: voice

    func speak(_ text: String) {
        guard voice else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier.hasPrefix("he") ? "he-IL" : "en-US")
        speech.speak(u)
    }

    func spokenDuration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        let m = s / 60
        var parts: [String] = []
        if m > 0 { parts.append("\(m) minutes") }
        if s % 60 > 0 || m == 0 { parts.append("\(s % 60) seconds") }
        return parts.joined(separator: " ")
    }

    func spokenStep(_ step: RunStep) -> String {
        var parts = ["\(RunWorkout.title(step))."]
        if let d = step.distanceKm, d > 0 {
            let text = d < 1 && !RunFmt.imperial ? "\(Int((d * 1000).rounded())) metres" : "\(RunFmt.dist(d, 1)) \(RunFmt.imperial ? "miles" : "kilometres")"
            parts.append("For \(text).")
        } else if let s = step.durationSeconds, s > 0 {
            parts.append("For \(spokenDuration(s)).")
        }
        if let f = step.paceFast, let sl = step.paceSlow, f > 0, sl > 0, step.kind != "stride" {
            parts.append("Target pace \(RunFmt.pace(f)) to \(RunFmt.pace(sl)).")
        }
        return parts.joined(separator: " ")
    }

    // MARK: plumbing

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopWatching() {
        if watching { manager.stopUpdatingLocation() }
        watching = false
        timer?.invalidate()
        timer = nil
    }

    private func beginBackground() {
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        if background == nil { background = CLBackgroundActivitySession() }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func endBackground() {
        background?.invalidate()
        background = nil
        manager.allowsBackgroundLocationUpdates = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func persist(force: Bool) {
        guard var r = rec else { return }
        let n = Date()
        if !force && n.timeIntervalSince(lastSave) < 5 { return }
        lastSave = n
        r.savedAt = n
        let url = Self.fileURL(kind)
        if let data = try? JSONEncoder().encode(r) { try? data.write(to: url, options: .atomic) }
    }

    private static func fileURL(_ kind: RunRecKind) -> URL {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("forma-recording-\(kind.rawValue).json")
    }

    private static func load(_ kind: RunRecKind) -> RunRecording? {
        guard let data = try? Data(contentsOf: fileURL(kind)) else { return nil }
        return try? JSONDecoder().decode(RunRecording.self, from: data)
    }

    private static func remove(_ kind: RunRecKind) {
        try? FileManager.default.removeItem(at: fileURL(kind))
    }
}

/// CoreLocation and speech delegates live on a plain NSObject; callbacks arrive on the main run loop because the
/// manager is created on the main thread.
private final class RunLocationHelper: NSObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate {
    weak var owner: RunRecorder?

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { owner?.handle(locations) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { owner?.locationFailed(error) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { owner?.updateAuthorization() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if !synthesizer.isSpeaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
