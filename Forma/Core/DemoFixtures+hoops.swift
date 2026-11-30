import Foundation

/// Demo data for the hoops screens (UI tests / screenshots run with -demo). "METHOD /api/path-prefix" → JSON.
/// Longest prefix wins, so "/api/hoops/drills/" (history) and "/api/hoops/sessions/" (one session) sit next to the lists.
extension DemoFixtures {
    static let hoops: [String: String] = [
        "GET /api/hoops/overview": hoopsOverview,
        "GET /api/hoops/templates": hoopsTemplates,
        "GET /api/hoops/drills": hoopsDrills,
        "GET /api/hoops/drills/": hoopsDrillHistory,
        "GET /api/hoops/sessions": hoopsSessions,
        "GET /api/hoops/sessions/": hoopsSession,
        "GET /api/hoops/shooting/stats": hoopsStats,
        "GET /api/hoops/assessments": hoopsAssessments,
        "GET /api/hoops/metrics": hoopsMetrics,
        "GET /api/hoops/measurements": hoopsMeasurements,
        "GET /api/hoops/athletic/summary": hoopsAthleticSummary,
        "GET /api/hoops/goals": "[\(hoopsGoal)]",
        "GET /api/hoops/notes": hoopsNotes,
        "GET /api/hoops/profile": hoopsProfile,
        "GET /api/hoops/slots": "{}",
        "GET /api/training/calendar": hoopsCalendar,
    ]

    private static let hoopsGoal = #"""
    {"id":"9a000000-0000-0000-0000-000000000001","title":"Free throws 80%","type":"ShootingPercentage","category":"FreeThrow","zone":null,"metricId":null,"target":80,"windowDays":30,"minAttempts":50,"dueOn":"2027-02-01","achievedAt":null,"progress":{"current":74,"target":80,"sampleAttempts":120,"achieved":false,"enoughData":true}}
    """#

    private static let hoopsCalendarItems = #"""
    [
     {"date":"2026-11-30","source":"schedule","scheduleId":"5c000000-0000-0000-0000-000000000001","scheduleName":"Hoops + gym","entryId":"5e000000-0000-0000-0000-000000000001","templateId":null,"sessionId":null,"name":"Shooting fundamentals · Level 2","type":"Basketball","week":null,"weekLabel":null,"deload":false,"isOptional":false,"isRest":false,"position":0,"workoutId":null,"completed":false,"hoopsTemplateId":"11111111-1111-1111-1111-111111111111","hoopsKind":"Shooting","plannedMinutes":45,"state":"planned","plannedFor":"2026-11-30","movedFrom":null,"movedTo":null,"hoopsSessionId":null,"minutes":45,"minutesEstimated":false,"manuallyCompleted":false,"flexible":false,"placed":false},
     {"date":"2026-12-01","source":"schedule","scheduleId":"5c000000-0000-0000-0000-000000000001","scheduleName":"Hoops + gym","entryId":"5e000000-0000-0000-0000-000000000002","templateId":"7a000000-0000-0000-0000-000000000001","sessionId":null,"name":"Lower A","type":"Strength","isOptional":false,"isRest":false,"position":0,"workoutId":null,"completed":false,"hoopsTemplateId":null,"hoopsKind":null,"plannedMinutes":60,"state":"planned","plannedFor":"2026-12-01","minutes":60,"flexible":false,"placed":false},
     {"date":"2026-12-02","source":"schedule","scheduleId":"5c000000-0000-0000-0000-000000000001","scheduleName":"Hoops + gym","entryId":"5e000000-0000-0000-0000-000000000003","templateId":null,"sessionId":null,"name":"Team practice","type":"Basketball","isOptional":false,"isRest":false,"position":0,"workoutId":null,"completed":false,"hoopsTemplateId":null,"hoopsKind":"TeamPractice","plannedMinutes":120,"state":"planned","plannedFor":"2026-12-02","minutes":120,"flexible":false,"placed":false},
     {"date":"2026-11-29","source":"schedule","scheduleId":"5c000000-0000-0000-0000-000000000001","scheduleName":"Hoops + gym","entryId":"5e000000-0000-0000-0000-000000000004","templateId":null,"sessionId":null,"name":"Ball handling series","type":"Basketball","isOptional":false,"isRest":false,"position":0,"workoutId":null,"completed":true,"hoopsTemplateId":"22222222-2222-2222-2222-222222222222","hoopsKind":"Skills","plannedMinutes":40,"state":"done","plannedFor":"2026-11-29","hoopsSessionId":"3d000000-0000-0000-0000-000000000002","minutes":38,"flexible":false,"placed":false}
    ]
    """#

    private static let hoopsCalendar = hoopsCalendarItems

    private static let hoopsSummaries = #"""
    [
     {"id":"3d000000-0000-0000-0000-000000000001","localDate":"2026-11-28","kind":"Shooting","title":"Shooting fundamentals · Level 2","status":"Completed","isAssessment":false,"makes":71,"attempts":110,"actualMinutes":48,"rpe":6,"completedAt":"2026-11-28T18:40:00Z","context":"Fresh","fatigue":2,"legFatigue":2,"templateId":"11111111-1111-1111-1111-111111111111","source":null},
     {"id":"3d000000-0000-0000-0000-000000000002","localDate":"2026-11-29","kind":"Skills","title":"Ball handling series","status":"Completed","isAssessment":false,"makes":0,"attempts":0,"actualMinutes":38,"rpe":5,"completedAt":"2026-11-29T17:10:00Z","context":null,"fatigue":null,"legFatigue":null,"templateId":"22222222-2222-2222-2222-222222222222","source":null},
     {"id":"3d000000-0000-0000-0000-000000000003","localDate":"2026-11-25","kind":"TeamPractice","title":"Team practice","status":"Completed","isAssessment":false,"makes":0,"attempts":0,"actualMinutes":120,"rpe":7,"completedAt":"2026-11-25T21:00:00Z"},
     {"id":"3d000000-0000-0000-0000-000000000004","localDate":"2026-11-12","kind":"Assessment","title":"100-shot baseline","status":"Completed","isAssessment":true,"makes":58,"attempts":100,"actualMinutes":35,"rpe":5,"completedAt":"2026-11-12T18:00:00Z"}
    ]
    """#

    private static let hoopsSessions = hoopsSummaries

    private static let hoopsOverview = #"""
    {"hasPlan":true,"hasProfile":true,"legacyPlan":false,"weekStart":"2026-11-29",
     "today":[{"date":"2026-11-30","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000001","name":"Shooting fundamentals · Level 2","type":"Basketball","isOptional":false,"isRest":false,"position":0,"hoopsTemplateId":"11111111-1111-1111-1111-111111111111","hoopsKind":"Shooting","plannedMinutes":45,"state":"planned","plannedFor":"2026-11-30","minutes":45,"flexible":false,"placed":false}],
     "next":{"date":"2026-12-02","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000003","name":"Team practice","type":"Basketball","hoopsKind":"TeamPractice","state":"planned","plannedFor":"2026-12-02","minutes":120},
     "week":[{"date":"2026-11-29","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000004","name":"Ball handling series","type":"Basketball","hoopsKind":"Skills","state":"done","plannedFor":"2026-11-29","hoopsSessionId":"3d000000-0000-0000-0000-000000000002","minutes":38},
             {"date":"2026-11-30","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000001","name":"Shooting fundamentals · Level 2","type":"Basketball","hoopsTemplateId":"11111111-1111-1111-1111-111111111111","hoopsKind":"Shooting","state":"planned","plannedFor":"2026-11-30","minutes":45},
             {"date":"2026-12-01","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000002","name":"Lower A","type":"Strength","state":"planned","plannedFor":"2026-12-01","minutes":60},
             {"date":"2026-12-02","source":"schedule","entryId":"5e000000-0000-0000-0000-000000000003","name":"Team practice","type":"Basketball","hoopsKind":"TeamPractice","state":"planned","plannedFor":"2026-12-02","minutes":120}],
     "weekPlanned":4,"weekDone":1,"competitive":null,
     "shooting30":[{"key":"Close","makes":88,"attempts":120},{"key":"Mid","makes":64,"attempts":140},{"key":"Three","makes":41,"attempts":118},{"key":"FreeThrow","makes":89,"attempts":120}],
     "makes30":282,"attempts30":498,
     "consistency":[{"weekStart":"2026-11-08","planned":5,"done":4},{"weekStart":"2026-11-15","planned":5,"done":5},{"weekStart":"2026-11-22","planned":5,"done":3},{"weekStart":"2026-11-29","planned":1,"done":1}],
     "active":null,
     "recent":[{"id":"3d000000-0000-0000-0000-000000000001","localDate":"2026-11-28","kind":"Shooting","title":"Shooting fundamentals · Level 2","status":"Completed","isAssessment":false,"makes":71,"attempts":110,"actualMinutes":48,"rpe":6},
               {"id":"3d000000-0000-0000-0000-000000000003","localDate":"2026-11-25","kind":"TeamPractice","title":"Team practice","status":"Completed","isAssessment":false,"makes":0,"attempts":0,"actualMinutes":120,"rpe":7}],
     "insights":[{"kind":"observation","code":"zone_improving","values":{"zone":"RightElbow","from":"41","to":"52","after":"80","before":"60"}},
                 {"kind":"suggestion","code":"practice_zones","values":{"zones":"LeftCorner3,RightCorner3"}}],
     "goals":[{"id":"9a000000-0000-0000-0000-000000000001","title":"Free throws 80%","type":"ShootingPercentage","category":"FreeThrow","zone":null,"metricId":null,"target":80,"windowDays":30,"minAttempts":50,"dueOn":"2027-02-01","achievedAt":null,"progress":{"current":74,"target":80,"sampleAttempts":120,"achieved":false,"enoughData":true}}]}
    """#

    private static let hoopsTemplates = #"""
    [
     {"id":"11111111-1111-1111-1111-111111111111","name":"Shooting fundamentals · 2 Mid-range","kind":"Shooting","description":"Catch-and-shoot from the elbows and the top, then free throws.","plannedMinutes":45,"isAssessment":false,"level":2,"isCustom":false,"category":"Shooting","intensity":"Moderate","intent":"Shooting","equipment":["Ball"],"notes":null,"isFavorite":true,"lastDoneOn":"2026-11-28","timesDone":6,"key":"fund-2","context":null,
      "items":[
       {"id":"a1000000-0000-0000-0000-000000000001","drillId":"d1000000-0000-0000-0000-000000000001","drillName":"Form shooting","measure":"Shots","category":"Form","zone":"Rim","setZones":[],"sets":2,"target":10,"seconds":null,"restSeconds":30,"notes":null,"instructions":"One hand, close to the rim.","cues":"Elbow under the ball","makesTarget":8,"section":"Warm-up","slotKey":"b1000000-0000-0000-0000-000000000001"},
       {"id":"a1000000-0000-0000-0000-000000000002","drillId":"d1000000-0000-0000-0000-000000000002","drillName":"Mid-range catch and shoot","measure":"Shots","category":"CatchAndShoot","zone":"TopKey","setZones":["RightElbow","TopKey","LeftElbow"],"sets":3,"target":10,"seconds":null,"restSeconds":60,"notes":null,"instructions":null,"cues":null,"makesTarget":6,"section":"Main","slotKey":"b1000000-0000-0000-0000-000000000002"},
       {"id":"a1000000-0000-0000-0000-000000000003","drillId":"d1000000-0000-0000-0000-000000000003","drillName":"Free throws","measure":"Shots","category":"FreeThrow","zone":"FreeThrow","setZones":[],"sets":2,"target":10,"seconds":null,"restSeconds":45,"notes":"Same routine every shot.","instructions":null,"cues":null,"makesTarget":8,"section":"Main","slotKey":"b1000000-0000-0000-0000-000000000003"}
      ]},
     {"id":"22222222-2222-2222-2222-222222222222","name":"Ball handling series","kind":"Skills","description":null,"plannedMinutes":40,"isAssessment":false,"level":null,"isCustom":true,"category":"BallHandling","intensity":"Light","intent":"Skill","equipment":["Ball","Cones"],"notes":null,"isFavorite":false,"lastDoneOn":"2026-11-29","timesDone":3,
      "items":[
       {"id":"a2000000-0000-0000-0000-000000000001","drillId":"d1000000-0000-0000-0000-000000000004","drillName":"Two-ball dribbling","measure":"Time","category":null,"zone":null,"setZones":[],"sets":3,"target":1,"seconds":45,"restSeconds":30,"notes":null,"instructions":null,"cues":null,"makesTarget":null},
       {"id":"a2000000-0000-0000-0000-000000000002","drillId":"d1000000-0000-0000-0000-000000000005","drillName":"Cone crossovers","measure":"Reps","category":null,"zone":null,"setZones":[],"sets":3,"target":10,"seconds":null,"restSeconds":45,"notes":null,"instructions":null,"cues":null,"makesTarget":null,"side":"Alternate"}
      ]},
     {"id":"33333333-3333-3333-3333-333333333333","name":"100-shot baseline","kind":"Assessment","description":"The same 100 shots from the same spots.","plannedMinutes":35,"isAssessment":true,"level":null,"isCustom":false,"category":"Shooting","items":[
       {"id":"a3000000-0000-0000-0000-000000000001","drillId":"d1000000-0000-0000-0000-000000000003","drillName":"Free throws","measure":"Shots","category":"FreeThrow","zone":"FreeThrow","setZones":[],"sets":2,"target":10,"makesTarget":null}
      ]}
    ]
    """#

    private static let hoopsDrills = #"""
    [
     {"id":"d1000000-0000-0000-0000-000000000001","name":"Form shooting","kind":"Shooting","measure":"Shots","category":"Form","zone":"Rim","description":"Close-range one-hand shots.","instructions":"Start a step from the rim.","cues":"Elbow under the ball","progression":"Step back when 8/10 holds.","defaultSets":2,"defaultTarget":10,"defaultSeconds":null,"defaultRestSeconds":30,"isCustom":false},
     {"id":"d1000000-0000-0000-0000-000000000002","name":"Mid-range catch and shoot","kind":"Shooting","measure":"Shots","category":"CatchAndShoot","zone":"TopKey","description":null,"instructions":null,"cues":null,"progression":null,"defaultSets":3,"defaultTarget":10,"defaultSeconds":null,"defaultRestSeconds":60,"isCustom":false},
     {"id":"d1000000-0000-0000-0000-000000000003","name":"Free throws","kind":"Shooting","measure":"Shots","category":"FreeThrow","zone":"FreeThrow","description":null,"instructions":null,"cues":null,"progression":null,"defaultSets":2,"defaultTarget":10,"defaultSeconds":null,"defaultRestSeconds":45,"isCustom":false},
     {"id":"d1000000-0000-0000-0000-000000000004","name":"Two-ball dribbling","kind":"Skill","measure":"Time","category":null,"zone":null,"description":null,"instructions":null,"cues":null,"progression":null,"defaultSets":3,"defaultTarget":1,"defaultSeconds":45,"defaultRestSeconds":30,"isCustom":false},
     {"id":"d1000000-0000-0000-0000-000000000005","name":"Cone crossovers","kind":"Skill","measure":"Reps","category":null,"zone":null,"description":null,"instructions":null,"cues":null,"progression":null,"defaultSets":3,"defaultTarget":10,"defaultSeconds":null,"defaultRestSeconds":45,"isCustom":true},
     {"id":"d1000000-0000-0000-0000-000000000006","name":"Lateral bounds","kind":"Athletic","measure":"Reps","category":null,"zone":null,"description":null,"instructions":null,"cues":null,"progression":null,"defaultSets":3,"defaultTarget":6,"defaultSeconds":null,"defaultRestSeconds":90,"isCustom":false}
    ]
    """#

    private static let hoopsDrillHistory = #"""
    {"drillId":"d1000000-0000-0000-0000-000000000003","name":"Free throws","measure":"Shots","sessions":9,"makes":142,"attempts":180,"sets":18,"left":null,"right":null,
     "best":{"sessionId":"3d000000-0000-0000-0000-000000000001","date":"2026-11-28","title":"Shooting fundamentals · Level 2","context":"Fresh","makes":17,"attempts":20,"sets":2,"extraSets":0,"plannedSets":2,"skipped":false,"notes":null,"left":null,"right":null},
     "minAttempts":20,
     "recent":[{"sessionId":"3d000000-0000-0000-0000-000000000001","date":"2026-11-28","title":"Shooting fundamentals · Level 2","context":"Fresh","makes":17,"attempts":20,"sets":2,"extraSets":0,"plannedSets":2,"skipped":false,"notes":"Good rhythm.","left":null,"right":null}]}
    """#

    private static let hoopsSession = #"""
    {"id":"3d000000-0000-0000-0000-000000000001","planSlotId":null,"plannedFor":null,"localDate":"2026-11-28","kind":"Shooting","title":"Shooting fundamentals · Level 2","templateId":"11111111-1111-1111-1111-111111111111","isAssessment":false,"status":"Completed","startedAt":"2026-11-28T17:52:00+00:00","completedAt":"2026-11-28T18:40:00+00:00","pausedAt":null,"pausedSeconds":0,"plannedMinutes":45,"actualMinutes":48,"rpe":6,"fatigue":2,"attended":null,"focus":null,"notes":"Elbows felt good.","coachFeedback":null,"avgHeartRate":null,"maxHeartRate":null,"clientUpdatedAt":1764355200000,"scheduleEntryId":null,"gameFormat":null,"legFatigue":2,"context":"Fresh","contextNote":null,"intent":"Shooting","readiness":null,
     "items":[
      {"id":"c1000000-0000-0000-0000-000000000001","drillId":"d1000000-0000-0000-0000-000000000002","position":0,"name":"Mid-range catch and shoot","measure":"Shots","category":"CatchAndShoot","zone":"TopKey","setZones":["RightElbow","TopKey","LeftElbow"],"plannedSets":3,"target":10,"seconds":null,"restSeconds":60,"instructions":null,"cues":null,"notes":null,"completedSets":0,"done":false,"clientUpdatedAt":1764355200000,"makesTarget":6,"extraSets":0,"skipped":false},
      {"id":"c1000000-0000-0000-0000-000000000002","drillId":"d1000000-0000-0000-0000-000000000003","position":1,"name":"Free throws","measure":"Shots","category":"FreeThrow","zone":"FreeThrow","setZones":[],"plannedSets":2,"target":10,"seconds":null,"restSeconds":45,"instructions":null,"cues":null,"notes":null,"completedSets":0,"done":false,"clientUpdatedAt":1764355200000,"makesTarget":8,"extraSets":0,"skipped":false}
     ],
     "sets":[
      {"id":"e1000000-0000-0000-0000-000000000001","itemId":"c1000000-0000-0000-0000-000000000001","setNumber":1,"zone":"RightElbow","category":"CatchAndShoot","attempts":10,"makes":6,"recordedAt":"2026-11-28T18:00:00+00:00","clientUpdatedAt":1764355200000,"isExtra":false,"missShort":2,"missLong":1},
      {"id":"e1000000-0000-0000-0000-000000000002","itemId":"c1000000-0000-0000-0000-000000000001","setNumber":2,"zone":"TopKey","category":"CatchAndShoot","attempts":10,"makes":7,"recordedAt":"2026-11-28T18:06:00+00:00","clientUpdatedAt":1764355200000,"isExtra":false},
      {"id":"e1000000-0000-0000-0000-000000000003","itemId":"c1000000-0000-0000-0000-000000000001","setNumber":3,"zone":"LeftElbow","category":"CatchAndShoot","attempts":10,"makes":5,"recordedAt":"2026-11-28T18:12:00+00:00","clientUpdatedAt":1764355200000,"isExtra":false},
      {"id":"e1000000-0000-0000-0000-000000000004","itemId":"c1000000-0000-0000-0000-000000000002","setNumber":1,"zone":"FreeThrow","category":"FreeThrow","attempts":10,"makes":9,"recordedAt":"2026-11-28T18:30:00+00:00","clientUpdatedAt":1764355200000,"isExtra":false},
      {"id":"e1000000-0000-0000-0000-000000000005","itemId":"c1000000-0000-0000-0000-000000000002","setNumber":2,"zone":"FreeThrow","category":"FreeThrow","attempts":10,"makes":8,"recordedAt":"2026-11-28T18:36:00+00:00","clientUpdatedAt":1764355200000,"isExtra":false}
     ]}
    """#

    private static let hoopsStats = #"""
    {"makes":282,"attempts":498,"sessions":9,
     "byZone":[{"key":"Rim","makes":52,"attempts":64},{"key":"Paint","makes":36,"attempts":56},{"key":"FreeThrow","makes":89,"attempts":120},{"key":"RightElbow","makes":26,"attempts":50},{"key":"LeftElbow","makes":19,"attempts":45},{"key":"TopKey","makes":19,"attempts":45},{"key":"Top3","makes":17,"attempts":48},{"key":"RightWing3","makes":14,"attempts":40},{"key":"LeftCorner3","makes":5,"attempts":15},{"key":"RightCorner3","makes":5,"attempts":15}],
     "byDistance":[{"key":"Close","makes":88,"attempts":120},{"key":"Mid","makes":64,"attempts":140},{"key":"Three","makes":41,"attempts":118},{"key":"FreeThrow","makes":89,"attempts":120}],
     "byCategory":[{"key":"FreeThrow","makes":89,"attempts":120},{"key":"CatchAndShoot","makes":64,"attempts":140},{"key":"ThreePoint","makes":41,"attempts":118},{"key":"Form","makes":88,"attempts":120}],
     "byDrill":[{"key":"d1000000-0000-0000-0000-000000000003","name":"Free throws","category":"FreeThrow","makes":89,"attempts":120,"sessions":6},{"key":"d1000000-0000-0000-0000-000000000002","name":"Mid-range catch and shoot","category":"CatchAndShoot","makes":64,"attempts":140,"sessions":5}],
     "weekly":[{"weekStart":"2026-11-01","makes":51,"attempts":95,"sessions":2},{"weekStart":"2026-11-08","makes":70,"attempts":120,"sessions":2},{"weekStart":"2026-11-15","makes":88,"attempts":150,"sessions":3},{"weekStart":"2026-11-22","makes":73,"attempts":133,"sessions":2}],
     "weeklyByCategory":[{"weekStart":"2026-11-01","category":"FreeThrow","makes":20,"attempts":30},{"weekStart":"2026-11-08","category":"FreeThrow","makes":22,"attempts":30},{"weekStart":"2026-11-15","category":"FreeThrow","makes":24,"attempts":30},{"weekStart":"2026-11-22","category":"FreeThrow","makes":23,"attempts":30}],
     "recentSessions":[{"sessionId":"3d000000-0000-0000-0000-000000000001","date":"2026-11-28","title":"Shooting fundamentals · Level 2","makes":71,"attempts":110,"context":"Fresh"},{"sessionId":"3d000000-0000-0000-0000-000000000004","date":"2026-11-12","title":"100-shot baseline","makes":58,"attempts":100,"context":null}],
     "best":[{"category":"FreeThrow","sessionId":"3d000000-0000-0000-0000-000000000001","date":"2026-11-28","makes":17,"attempts":20}],
     "byContext":[{"key":"fresh","makes":200,"attempts":340},{"key":"tired","makes":82,"attempts":158}],
     "bySide":[]}
    """#

    private static let hoopsAssessments = #"""
    [
     {"sessionId":"3d000000-0000-0000-0000-000000000004","date":"2026-11-12","title":"100-shot baseline","makes":58,"attempts":100,"byCategory":[{"key":"FreeThrow","makes":16,"attempts":20},{"key":"Close","makes":15,"attempts":20},{"key":"MidRange","makes":15,"attempts":30},{"key":"ThreePoint","makes":12,"attempts":30}]},
     {"sessionId":"3d000000-0000-0000-0000-000000000005","date":"2026-10-20","title":"100-shot baseline","makes":51,"attempts":100,"byCategory":[{"key":"FreeThrow","makes":15,"attempts":20},{"key":"Close","makes":14,"attempts":20},{"key":"MidRange","makes":12,"attempts":30},{"key":"ThreePoint","makes":10,"attempts":30}]}
    ]
    """#

    private static let hoopsMetrics = #"""
    [
     {"id":"f1000000-0000-0000-0000-000000000001","name":"Vertical jump","unit":"cm","category":"Jump","lowerIsBetter":false,"decimals":0,"protocol":"Standing reach, best of three.","isCustom":false,"latest":61,"latestOn":"2026-11-20","best":63,"count":4},
     {"id":"f1000000-0000-0000-0000-000000000002","name":"Lane agility","unit":"s","category":"Agility","lowerIsBetter":true,"decimals":2,"protocol":null,"isCustom":false,"latest":null,"latestOn":null,"best":null,"count":0}
    ]
    """#

    private static let hoopsMeasurements = #"""
    [{"id":"f2000000-0000-0000-0000-000000000001","metricId":"f1000000-0000-0000-0000-000000000001","value":58,"measuredOn":"2026-09-10","notes":null},
     {"id":"f2000000-0000-0000-0000-000000000002","metricId":"f1000000-0000-0000-0000-000000000001","value":60,"measuredOn":"2026-10-12","notes":null},
     {"id":"f2000000-0000-0000-0000-000000000003","metricId":"f1000000-0000-0000-0000-000000000001","value":61,"measuredOn":"2026-11-20","notes":null}]
    """#

    private static let hoopsAthleticSummary = #"""
    {"weeks":[{"weekStart":"2026-10-11","sessions":1,"sets":12,"extraSets":0,"averageRpe":7,"minutes":30},{"weekStart":"2026-10-25","sessions":2,"sets":20,"extraSets":2,"averageRpe":7.5,"minutes":55},{"weekStart":"2026-11-15","sessions":1,"sets":14,"extraSets":0,"averageRpe":6,"minutes":32}],"sessions":4,"averageRpe":7}
    """#

    private static let hoopsNotes = #"""
    [{"id":"aa000000-0000-0000-0000-000000000001","date":"2026-11-25","title":"Closeouts on the weak side","body":"Late on two closeouts in the second scrimmage. Stay lower, short steps.","kind":"Weakness","side":"Defense","tags":["closeouts","help defense"],"videoUrl":"https://example.com/clip","goalId":null,"sessionId":null,"updatedAt":"2026-11-25T22:00:00Z"}]
    """#

    private static let hoopsProfile = #"""
    {"position":"Guard","dominantHand":"right","mainGoal":"Become a reliable open shooter.","notes":null,"ratings":[{"skill":"shooting","level":3},{"skill":"ballHandling","level":4}],"heightCm":184,"weightKg":79.5,"exists":true}
    """#
}
