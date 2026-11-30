import Foundation

/// Demo data for the today screens (UI tests / screenshots run with -demo). "METHOD /api/path-prefix" → JSON.
/// Dates are relative to the day the demo runs, so "today", "this week" and the 14-day steps list always have data.
/// Only Today/Body/Notifications endpoints are defined here (other areas own theirs).
extension DemoFixtures {
    static let today: [String: String] = {
        func day(_ offset: Int) -> String {
            let d = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
            return DateOnly.string(d)
        }
        func iso(hoursAgo: Double) -> String {
            let f = ISO8601DateFormatter()
            return f.string(from: Date().addingTimeInterval(-hoursAgo * 3600))
        }

        // Week strip: Monday-first week containing today.
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: Date()) - 1   // 0 = Sunday
        let back = (weekday - 1 + 7) % 7
        let week = (0..<7).map { i -> String in
            let offset = i - back
            let past = offset < 0
            let strength = past && i % 2 == 0
            let run = past && i % 3 == 1
            let plannedRun = !past && i == 5
            return #"{"date":"\#(day(offset))","strength":\#(strength),"run":\#(run),"plannedRun":\#(plannedRun),"hoops":\#(past && i == 3),"ride":false}"#
        }.joined(separator: ",")

        let dashboard = #"""
        {"today":{"hasActiveWorkout":false,"activeWorkoutId":null,"plannedRun":null},
         "nutrition":{"calories":1420,"targetCalories":2500,"proteinG":96,"targetProteinG":160,"carbsG":150,"targetCarbsG":280,"fatG":45,"targetFatG":80,
                      "caloriesMin":2300,"caloriesMax":2700,"proteinMinG":140,"proteinMaxG":180,"showCalories":true},
         "weightTrend":null,
         "runningWeek":{"distanceKm":14.2,"plannedKm":25,"runs":2},
         "strengthWeek":{"workouts":2,"sets":38,"volumeKg":9200},
         "week":[\#(week)],
         "upcoming":[],"recentPrs":[],
         "trainingWeek":{"workoutsThisWeek":3,"weeklyGoal":4,"weekStreak":6},
         "water":{"todayMl":1250,"targetMl":3000},
         "ridingWeek":{"distanceKm":0,"rides":0}}
        """#

        // Weekly check-ins for the last 8 weeks (one week skipped on purpose: gaps stay gaps).
        var measurements: [String] = []
        for w in 0..<8 where w != 3 {
            let d = day(-7 * w - 1)
            let kg = 82.4 + Double(w) * 0.35
            let waist = 86.0 + Double(w) * 0.3
            let kgS = String(format: "%.1f", kg)
            let waistS = String(format: "%.1f", waist)
            let notes = w == 0 ? "\"via Jarvis\"" : "null"
            measurements.append(#"{"id":"m-w\#(w)","measuredOn":"\#(d)","type":"Weight","value":\#(kgS),"notes":\#(notes)}"#)
            measurements.append(#"{"id":"m-wa\#(w)","measuredOn":"\#(d)","type":"Waist","value":\#(waistS),"notes":null}"#)
            if w % 4 == 0 { measurements.append(#"{"id":"m-c\#(w)","measuredOn":"\#(d)","type":"Chest","value":102.5,"notes":null}"#) }
        }

        var trend: [String] = []
        var window: [Double] = []
        for i in stride(from: 84, through: 0, by: -3) {
            let v = 82.0 + Double(i) * 0.04 + (i % 2 == 0 ? 0.3 : -0.2)
            window.append(v)
            if window.count > 7 { window.removeFirst() }
            let avg = window.reduce(0, +) / Double(window.count)
            let vS = String(format: "%.1f", v)
            let avgS = String(format: "%.2f", avg)
            trend.append(#"{"date":"\#(day(-i))","value":\#(vS),"rollingAverage":\#(avgS)}"#)
        }

        var steps: [String] = []
        for i in 0..<14 where i != 4 && i != 9 {
            let n = [8432, 11250, 6120, 9876, 0, 12400, 7300, 10120, 5600, 0, 9100, 13050, 8800, 7700][i]
            steps.append(#"{"date":"\#(day(-i))","steps":\#(n),"source":"Manual","updatedAt":"\#(iso(hoursAgo: Double(i * 24) + 1))"}"#)
        }

        let notifications = #"""
        [{"id":"n1","type":"PersonalRecord","title":"New record: Bench press","body":"92.5 kg × 5. Your best set yet.","link":"/train","createdAt":"\#(iso(hoursAgo: 1))","isRead":false},
         {"id":"n2","type":"FriendRequest","title":"Dana wants to be friends","body":"Accept to share workouts and challenges.","link":"/friends","createdAt":"\#(iso(hoursAgo: 3))","isRead":false},
         {"id":"n3","type":"CoachAdjustment","title":"Your run plan changed","body":"Thursday's tempo is now an easy 6 km after a hard week.","link":"/run","createdAt":"\#(iso(hoursAgo: 30))","isRead":true},
         {"id":"n4","type":"ChallengeFinished","title":"November steps challenge finished","body":"You came 2nd of 5. Nice.","link":null,"createdAt":"\#(iso(hoursAgo: 80))","isRead":true}]
        """#

        let photos = #"""
        [{"id":"p1","takenOn":"\#(day(-2))","pose":"Front","notes":null,"sizeBytes":412000},
         {"id":"p2","takenOn":"\#(day(-2))","pose":"Side","notes":null,"sizeBytes":398000},
         {"id":"p3","takenOn":"\#(day(-30))","pose":"Front","notes":null,"sizeBytes":405000},
         {"id":"p4","takenOn":"\#(day(-62))","pose":"Front","notes":null,"sizeBytes":420000}]
        """#

        return [
            "GET /api/dashboard": dashboard,
            "GET /api/notifications/unread-count": #"{"count":2}"#,
            "GET /api/notifications/": notifications,
            "GET /api/body/measurements": "[" + measurements.joined(separator: ",") + "]",
            "GET /api/body/trends": "[" + trend.joined(separator: ",") + "]",
            "GET /api/body/steps": #"{"goal":10000,"isDefaultGoal":true,"days":["# + steps.joined(separator: ",") + "]}",
            "GET /api/body/photos": photos,
        ]
    }()
}
