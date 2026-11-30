import Foundation

/// Demo data for the run and ride screens (UI tests / screenshots run with -demo). "METHOD /api/path-prefix" → JSON.
/// Paths are matched without the query string, longest prefix first.
extension DemoFixtures {
    private static let runDemoZones = #"{"recovery":{"fast":380,"slow":410,"mid":395},"easy":{"fast":330,"slow":370,"mid":350},"marathon":{"fast":290,"slow":300,"mid":295},"threshold":{"fast":268,"slow":278,"mid":273},"interval":{"fast":245,"slow":252,"mid":248},"repetition":{"fast":228,"slow":236,"mid":232}}"#

    private static let runDemo_easySteps = #"[{"kind":"run","zone":"easy","distanceKm":6,"paceFast":330,"paceSlow":370}]"#
    private static let runDemo_tempoSteps = #"[{"kind":"warmup","zone":"easy","durationSeconds":600,"paceFast":330,"paceSlow":370},{"kind":"run","zone":"threshold","durationSeconds":1200,"paceFast":268,"paceSlow":278},{"kind":"cooldown","zone":"easy","durationSeconds":600,"paceFast":330,"paceSlow":370}]"#
    private static let runDemo_intervalSteps = #"[{"kind":"warmup","zone":"easy","durationSeconds":600,"paceFast":330,"paceSlow":370},{"kind":"repeat","repeats":5,"steps":[{"kind":"interval","zone":"interval","distanceKm":0.8,"paceFast":245,"paceSlow":252},{"kind":"recovery","durationSeconds":120}]},{"kind":"cooldown","zone":"easy","durationSeconds":600,"paceFast":330,"paceSlow":370}]"#
    private static let runDemo_longSteps = #"[{"kind":"run","zone":"easy","distanceKm":14,"paceFast":330,"paceSlow":370}]"#

    private static func runDemoSession(_ id: String, week: Int, block: String, date: String, type: String, workout: String, title: String,
                                steps: String, km: Double, seconds: Int, status: String = "Planned", runId: String? = nil) -> String {
        let run = runId.map { "\"\($0)\"" } ?? "null"
        return #"{"id":"\#(id)","weekNumber":\#(week),"block":"\#(block)","date":"\#(date)","type":"\#(type)","workout":"\#(workout)","title":"\#(title)","description":"","steps":\#(steps),"targetDistanceKm":\#(km),"estimatedSeconds":\#(seconds),"status":"\#(status)","completedRunId":\#(run)}"#
    }

    private static var runDemoPlan: String {
        let w1 = [
            runDemoSession("s1", week: 1, block: "Base", date: "2026-11-30", type: "Tempo", workout: "tempo", title: "Tempo run", steps: runDemo_tempoSteps, km: 8, seconds: 2580),
            runDemoSession("s2", week: 1, block: "Base", date: "2026-12-02", type: "Easy", workout: "easy", title: "Easy run", steps: runDemo_easySteps, km: 6, seconds: 2100),
            runDemoSession("s3", week: 1, block: "Base", date: "2026-12-04", type: "Interval", workout: "vo2", title: "Intervals", steps: runDemo_intervalSteps, km: 8.5, seconds: 2760),
            runDemoSession("s4", week: 1, block: "Base", date: "2026-12-06", type: "Long", workout: "long", title: "Long run", steps: runDemo_longSteps, km: 14, seconds: 4900),
        ].joined(separator: ",")
        let w2 = [
            runDemoSession("s5", week: 2, block: "Build", date: "2026-12-08", type: "Easy", workout: "easy", title: "Easy run", steps: runDemo_easySteps, km: 6, seconds: 2100),
            runDemoSession("s6", week: 2, block: "Build", date: "2026-12-10", type: "Threshold", workout: "cruise", title: "Threshold intervals", steps: runDemo_tempoSteps, km: 9, seconds: 2900),
            runDemoSession("s7", week: 2, block: "Build", date: "2026-12-13", type: "Long", workout: "long", title: "Long run", steps: runDemo_longSteps, km: 15, seconds: 5250),
        ].joined(separator: ",")
        return #"{"id":"p1","name":"10K plan","goal":"Race","goalDistance":"TenK","goalDistanceKm":10,"raceDate":"2027-02-07","targetTimeSeconds":2880,"startDate":"2026-11-30","weeksTotal":10,"daysPerWeek":4,"runningDays":["Monday","Wednesday","Friday","Sunday"],"strengthDays":[],"longRunDay":"Sunday","experience":"Intermediate","vdot":44.2,"zones":\#(runDemoZones),"status":"Active","weeks":[{"weekNumber":1,"block":"Base","weekStart":"2026-11-30","plannedKm":36.5,"completedKm":0,"sessions":[\#(w1)]},{"weekNumber":2,"block":"Build","weekStart":"2026-12-07","plannedKm":30,"completedKm":0,"sessions":[\#(w2)]}]}"#
    }

    private static let runDemoTrack = "[[52.3700,4.8900,0,2.0],[52.3712,4.8915,62,2.4],[52.3725,4.8931,124,3.1],[52.3738,4.8950,186,4.0],[52.3746,4.8972,248,5.2],[52.3749,4.8997,310,6.0],[52.3745,4.9022,372,5.1],[52.3735,4.9041,434,4.2],[52.3721,4.9050,496,3.5],[52.3706,4.9046,558,3.0],[52.3693,4.9032,620,2.6],[52.3684,4.9012,682,2.2],[52.3680,4.8988,744,2.0],[52.3684,4.8963,806,2.1],[52.3690,4.8938,868,2.3],[52.3696,4.8917,930,2.1],[52.3700,4.8901,992,2.0]]"

    private static func demoRun(_ id: String, date: String, type: String, km: Double, secs: Int, track: String?, splits: String, hr: Int?, notes: String?) -> String {
        let t = track.map { "\"\($0)\"" } ?? "null"
        let h = hr.map(String.init) ?? "null"
        let n = notes.map { "\"\($0)\"" } ?? "null"
        let source = track == nil ? "Manual" : "Recorded"
        let hasTrack = track == nil ? "false" : "true"
        return #"{"id":"\#(id)","startedAt":"\#(date)","type":"\#(type)","distanceKm":\#(km),"durationSeconds":\#(secs),"pace":"5:20","avgHeartRate":\#(h),"maxHeartRate":null,"cadenceSpm":172,"elevationGainM":18,"perceivedEffort":6,"notes":\#(n),"source":"\#(source)","plannedSessionId":null,"trainingLoad":64,"splits":\#(splits),"hasTrack":\#(hasTrack),"trackJson":\#(t),"planLink":null,"gearId":"g1","heartRate":null,"externalUrl":null}"#
    }

    private static let runDemoSplits = #"[{"index":1,"distanceKm":1,"durationSeconds":322,"avgHeartRate":148,"pace":"5:22","elevationGainM":4},{"index":2,"distanceKm":1,"durationSeconds":316,"avgHeartRate":152,"pace":"5:16","elevationGainM":6},{"index":3,"distanceKm":1,"durationSeconds":309,"avgHeartRate":156,"pace":"5:09","elevationGainM":3},{"index":4,"distanceKm":0.42,"durationSeconds":131,"avgHeartRate":158,"pace":"5:12","elevationGainM":1}]"#

    private static var runDemoRuns: [String] {
        [
            demoRun("r1", date: "2026-11-29T07:12:00Z", type: "Easy", km: 3.42, secs: 1078, track: runDemoTrack, splits: runDemoSplits, hr: 152, notes: "Felt smooth along the canal."),
            demoRun("r2", date: "2026-11-27T18:30:00Z", type: "Interval", km: 8.1, secs: 2690, track: nil, splits: "[]", hr: 161, notes: nil),
            demoRun("r3", date: "2026-11-24T06:45:00Z", type: "Long", km: 14.2, secs: 4890, track: nil, splits: "[]", hr: 145, notes: nil),
        ]
    }

    private static let runDemo_runZonesOfRun = #"{"seconds":[120,420,380,140,18],"untrackedSeconds":0}"#

    static var run: [String: String] {
        let list = "[" + runDemoRuns.joined(separator: ",") + "]"
        let detailSession = runDemoSession("s3", week: 1, block: "Base", date: "2026-12-04", type: "Interval", workout: "vo2", title: "Intervals",
                                           steps: runDemo_intervalSteps, km: 8.5, seconds: 2760)
        var r: [String: String] = [
            "GET /api/coach/plans/active": runDemoPlan,
            "GET /api/coach/sessions/": #"{"planId":"p1","planName":"10K plan","session":\#(detailSession),"zones":\#(runDemoZones),"completedRun":null}"#,
            "POST /api/coach/plans/preview": #"{"plan":\#(runDemoPlan),"fitness":{"vdot":44.2,"source":"race","zones":\#(runDemoZones),"predictions":[{"distance":"5K","distanceKm":5,"seconds":1380},{"distance":"10K","distanceKm":10,"seconds":2862},{"distance":"Half marathon","distanceKm":21.0975,"seconds":6330},{"distance":"Marathon","distanceKm":42.195,"seconds":13190}],"racePace":286}}"#,
            "POST /api/coach/plans/p1/review": #"{"adjusted":false,"factor":1,"code":"on_track","message":"Training is on track.","vdotBefore":44.2,"vdotAfter":44.2}"#,
            "POST /api/coach/sessions/s3/reschedule": #"{"swapped":false}"#,
            "GET /api/runs": list,
            "GET /api/runs/weekly": #"[{"weekStart":"2026-10-12","distanceKm":18.2,"runs":3,"durationSeconds":6100,"trainingLoad":180,"longestKm":9.1},{"weekStart":"2026-10-19","distanceKm":22.5,"runs":4,"durationSeconds":7500,"trainingLoad":220,"longestKm":10.4},{"weekStart":"2026-10-26","distanceKm":20.1,"runs":3,"durationSeconds":6800,"trainingLoad":205,"longestKm":11.0},{"weekStart":"2026-11-02","distanceKm":25.4,"runs":4,"durationSeconds":8400,"trainingLoad":250,"longestKm":12.0},{"weekStart":"2026-11-09","distanceKm":17.0,"runs":3,"durationSeconds":5700,"trainingLoad":160,"longestKm":8.0},{"weekStart":"2026-11-16","distanceKm":27.8,"runs":4,"durationSeconds":9200,"trainingLoad":270,"longestKm":13.0},{"weekStart":"2026-11-23","distanceKm":25.7,"runs":3,"durationSeconds":8658,"trainingLoad":260,"longestKm":14.2},{"weekStart":"2026-11-30","distanceKm":0,"runs":0,"durationSeconds":0,"trainingLoad":0,"longestKm":0}]"#,
            "GET /api/runs/prs": #"[{"label":"1K","distanceKm":1,"seconds":242,"pace":"4:02","achievedAt":"2026-11-27T18:30:00Z","runId":"r2"},{"label":"5K","distanceKm":5,"seconds":1395,"pace":"4:39","achievedAt":"2026-11-16T07:00:00Z","runId":"r2"},{"label":"10K","distanceKm":10,"seconds":2920,"pace":"4:52","achievedAt":"2026-11-02T07:00:00Z","runId":"r3"},{"label":"Longest run","distanceKm":14.2,"seconds":4890,"pace":"5:44","achievedAt":"2026-11-24T06:45:00Z","runId":"r3"}]"#,
            "GET /api/runs/fitness": #"{"vdot":44.2,"source":"runs","zones":\#(runDemoZones),"predictions":[{"distance":"5K","distanceKm":5,"seconds":1380},{"distance":"10K","distanceKm":10,"seconds":2862},{"distance":"Half marathon","distanceKm":21.0975,"seconds":6330},{"distance":"Marathon","distanceKm":42.195,"seconds":13190}],"basedOnRunAt":"2026-11-16T07:00:00Z"}"#,
            "GET /api/runs/hr-zones": #"{"maxHeartRate":188,"restingHeartRate":52,"source":"profile","method":"reserve","zones":[{"zone":1,"minBpm":120,"maxBpm":134},{"zone":2,"minBpm":134,"maxBpm":147},{"zone":3,"minBpm":147,"maxBpm":161},{"zone":4,"minBpm":161,"maxBpm":175},{"zone":5,"minBpm":175,"maxBpm":188}]}"#,
            "GET /api/runs/zones": #"{"zones":{"maxHeartRate":188,"restingHeartRate":52,"source":"profile","method":"reserve","zones":[{"zone":1,"minBpm":120,"maxBpm":134},{"zone":2,"minBpm":134,"maxBpm":147},{"zone":3,"minBpm":147,"maxBpm":161},{"zone":4,"minBpm":161,"maxBpm":175},{"zone":5,"minBpm":175,"maxBpm":188}]},"weeks":[{"weekStart":"2026-11-09","seconds":[900,3600,900,300,0],"untrackedSeconds":0},{"weekStart":"2026-11-16","seconds":[1200,5400,1500,900,200],"untrackedSeconds":0},{"weekStart":"2026-11-23","seconds":[1100,5000,1700,700,158],"untrackedSeconds":0}],"totalSeconds":[3200,14000,4100,1900,358],"easyShare":0.736}"#,
            "GET /api/race-goals": #"[{"id":"rg1","name":"City 10K","distance":"TenK","distanceKm":10,"targetTimeSeconds":2880,"raceDate":"2027-02-07","isAchieved":false,"predictedSeconds":2862}]"#,
            "GET /api/gear": #"[{"id":"g1","name":"Pegasus 41","initialKm":0,"totalKm":412.6,"runs":58,"isRetired":false},{"id":"g2","name":"Vaporfly 3","initialKm":0,"totalKm":688,"runs":31,"isRetired":false}]"#,
            "GET /api/rides": #"[{"id":"d1","startedAt":"2026-11-28T09:00:00Z","distanceKm":42.3,"durationSeconds":5400,"avgSpeedKmh":28.2,"maxSpeedKmh":51.4,"elevationGainM":310,"avgHeartRate":138,"indoor":false,"perceivedEffort":6,"notes":null,"hasTrack":false,"source":null,"externalUrl":null},{"id":"d2","startedAt":"2026-11-25T18:00:00Z","distanceKm":0,"durationSeconds":2700,"avgSpeedKmh":0,"maxSpeedKmh":null,"elevationGainM":null,"avgHeartRate":131,"indoor":true,"perceivedEffort":5,"notes":"Trainer session","hasTrack":false,"source":null,"externalUrl":null}]"#,
            "GET /api/rides/d1": #"{"id":"d1","startedAt":"2026-11-28T09:00:00Z","distanceKm":42.3,"durationSeconds":5400,"avgSpeedKmh":28.2,"maxSpeedKmh":51.4,"elevationGainM":310,"avgHeartRate":138,"indoor":false,"perceivedEffort":6,"notes":null,"hasTrack":true,"trackJson":"\#(runDemoTrack)","source":null,"externalUrl":null}"#,
            "GET /api/rides/weekly": #"[{"weekStart":"2026-10-12","distanceKm":35,"rides":1,"durationSeconds":4500},{"weekStart":"2026-10-19","distanceKm":60.5,"rides":2,"durationSeconds":7900},{"weekStart":"2026-11-02","distanceKm":48,"rides":2,"durationSeconds":6400},{"weekStart":"2026-11-16","distanceKm":72.4,"rides":3,"durationSeconds":9600},{"weekStart":"2026-11-23","distanceKm":42.3,"rides":2,"durationSeconds":8100}]"#,
        ]
        for (i, json) in runDemoRuns.enumerated() {
            let id = "r\(i + 1)"
            r["GET /api/runs/\(id)"] = json
            r["GET /api/runs/\(id)/zones"] = runDemo_runZonesOfRun
        }
        return r
    }
}
