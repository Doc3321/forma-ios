import Foundation

/// Demo data for the top-level coach (chat, settings, builder) for UI tests / screenshots run with -demo.
/// "METHOD /api/path-prefix" → body. The chat send route answers with a canned SSE stream (the demo URL protocol
/// returns it in one go; the client's SSE parser handles it the same way). No AI is ever called.
extension DemoFixtures {
    static let coach: [String: String] = CoachDemo.routes()
}

private enum CoachDemo {
    static func day(_ offset: Int) -> String { DateOnly.string(Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()) }

    static let doc = #"""
    {"id":null,"name":"Guard skills · 45 min","sport":"basketball","tags":["skill"],"estMinutes":45,"rpeTarget":7,"visibility":"private",
     "blocks":[{"kind":"warmup","steps":[{"ref":"drill:dynamic-warmup-court","name":"Dynamic warm-up","dose":{"time_s":480}}]},
               {"kind":"main","repeat":3,"restBetween_s":90,"steps":[
                 {"ref":"drill:two-ball-dribbling","name":"Two-ball dribbling","dose":{"time_s":60},"target":{"rpe":6}},
                 {"ref":"drill:five-spot-cs-three","name":"5-spot 3s","dose":{"shots":25},"target":{"makes":15}}]},
               {"kind":"cooldown","steps":[{"ref":"exercise:Calf Stretch","name":"Calf stretch","dose":{"time_s":120}}]}]}
    """#

    static func proposal() -> String {
        #"""
        {"id":"p-demo","kind":"move","reason":"game","source":"chat","sessionId":null,"coachSessionId":"cs1","sessionTitle":"Intervals 6×800",
         "sessionType":"run","sessionDate":"\#(day(1))","toDate":"\#(day(3))","factor":null,"evidence":"Thursday has a game at 20:00; intervals the day before would be too much.",
         "readiness":72,"state":"Pending","createdAt":"\#(day(0))T08:00:00Z","decidedAt":null,"undoUntil":null,
         "before":{"date":"\#(day(1))","sport":"run","title":"Intervals 6×800","minutes":55,"km":9,"hard":true,"intent":"speed","status":"Planned"},
         "after":{"date":"\#(day(3))","sport":"run","title":"Intervals 6×800","minutes":55,"km":9,"hard":true,"intent":"speed","status":"Planned"},
         "checks":[{"ruleId":"HARD_BEFORE_GAME","ok":true,"severity":"block","message":"No hard session the day before a game"},
                   {"ruleId":"HARD_AFTER_GAME","ok":false,"severity":"warn","message":"Hard session the day after a game"}],
         "blocked":false}
        """#
    }

    static func messages() -> String {
        let metric = #"{"type":"card.metric","metric":"hrv","label":"HRV","unit":"ms","value":58,"delta":-6,"baseline":64,"low":56,"high":72,"series":["#
            + (0..<14).map { #"{"date":"\#(day(-13 + $0))","value":\#(60 + ($0 % 5) - 2)}"# }.joined(separator: ",") + #"],"missing":null}"#
        return #"""
        [{"id":"m1","role":"user","state":"complete","createdAt":"\#(day(0))T08:00:00Z","blocks":[{"type":"text","text":"I have a game Thursday at 20:00"}],"quickReplies":[]},
         {"id":"m2","role":"assistant","state":"complete","createdAt":"\#(day(0))T08:00:05Z","costUsd":0.01,
          "blocks":[{"type":"text","text":"Got it. **Intervals tomorrow** would land the day before the game, so I'd move them to Saturday."},
                    {"type":"card.proposal","proposal":\#(proposal())},
                    \#(metric),
                    {"type":"card.workout","workout":\#(doc),"estimate":{"minutes":45,"load":290,"impact":"medium","contacts":0},"issues":[],"customWorkoutId":null},
                    {"type":"chip.memory","memory":{"id":"mem1","key":"team_game","label":"Team game","value":"Thu 20:00","evidence":"chat","source":"chat","confidence":0.9}}],
          "quickReplies":["Approve","Make it shorter"]}]
        """#
    }

    static let schema = #"""
    {"groups":[
     {"id":"goals","title":"Goals and sports","titleHe":"מטרות וענפים","settings":[
       {"key":"primary_goal","label":"Main goal","labelHe":"מטרה עיקרית","type":"enum","onboarding":true,"default":"basketball_performance",
        "options":[{"value":"basketball_performance","label":"Basketball performance","labelHe":"ביצועים בכדורסל"},{"value":"race","label":"A race","labelHe":"מרוץ"},{"value":"general_fitness","label":"General fitness","labelHe":"כושר כללי"}]},
       {"key":"sport_mix","label":"Sports mix","labelHe":"תמהיל ענפים","type":"sportMix","onboarding":true,
        "default":{"basketball":{"sessions":3,"priority":1},"strength":{"sessions":2,"priority":2},"run":{"sessions":2,"priority":2},"ride":{"sessions":0,"priority":3},"mobility":{"sessions":2,"priority":3}}},
       {"key":"team_games","label":"Team games","labelHe":"משחקי קבוצה","type":"teamGames","onboarding":false,"default":[]}]},
     {"id":"availability","title":"Availability","titleHe":"זמינות","settings":[
       {"key":"available_days","label":"Training days","labelHe":"ימי אימון","type":"availability","onboarding":true,
        "default":{"mon":{"available":true,"earliest":"07:00","latest":"21:00","maxMinutes":60},"tue":{"available":true,"earliest":"07:00","latest":"21:00","maxMinutes":60}}},
       {"key":"long_session_day","label":"Long session day","labelHe":"יום אימון ארוך","type":"weekday","onboarding":false,"default":"sat"}]},
     {"id":"intensity","title":"Intensity","titleHe":"עצימות","settings":[
       {"key":"experience","label":"Experience","labelHe":"ניסיון","type":"enum","onboarding":true,"default":{"basketball":"advanced","run":"intermediate","strength":"intermediate","ride":"beginner"},
        "options":[{"value":"beginner","label":"Beginner"},{"value":"intermediate","label":"Intermediate"},{"value":"advanced","label":"Advanced"}]},
       {"key":"intensity_preference","label":"How hard","labelHe":"כמה קשה","type":"enum","onboarding":true,"default":"standard",
        "options":[{"value":"conservative","label":"Conservative"},{"value":"standard","label":"Standard"},{"value":"aggressive","label":"Aggressive"}]},
       {"key":"max_hard_days","label":"Max hard days a week","type":"int","min":1,"max":4,"onboarding":false,"default":2}]},
     {"id":"personality","title":"Coach personality","titleHe":"אופי המאמן","settings":[
       {"key":"coach_tone","label":"Tone","labelHe":"טון","type":"enum","onboarding":true,"default":"direct",
        "options":[{"value":"supportive","label":"Supportive"},{"value":"direct","label":"Direct"},{"value":"data_nerd","label":"Data nerd"}]},
       {"key":"coach_name","label":"Coach name","type":"text","onboarding":false,"default":"Coach"}]},
     {"id":"units","title":"Units","titleHe":"יחידות","settings":[
       {"key":"units","label":"Units","labelHe":"יחידות","type":"enum","onboarding":true,"default":"metric","options":[{"value":"metric","label":"Metric"},{"value":"imperial","label":"Imperial"}]}]},
     {"id":"watch","title":"Watch","titleHe":"שעון","settings":[
       {"key":"watch","label":"Watch","labelHe":"שעון","type":"enum","onboarding":true,"default":"garmin","options":[{"value":"garmin","label":"Garmin"},{"value":"apple","label":"Apple Watch"},{"value":"none","label":"None"}]}]},
     {"id":"notifications","title":"Notifications","titleHe":"התראות","settings":[
       {"key":"post_session_prompt","label":"Ask how it felt after a session","type":"bool","onboarding":false,"default":true}]},
     {"id":"privacy","title":"Data and privacy","titleHe":"פרטיות","settings":[
       {"key":"ai_enabled","label":"AI coach","type":"bool","onboarding":false,"default":true}]}]}
    """#

    static func sse() -> String {
        let frames: [(String, String)] = [
            ("message_start", #"{"id":"m-demo-a","userMessageId":"m-demo-u"}"#),
            ("status", #"{"label":"Checking your load…","tool":"get_load"}"#),
            ("text_delta", #"{"text":"Readiness is **good** today. "}"#),
            ("text_delta", #"{"text":"Keep the planned session."}"#),
            ("block", #"{"type":"card.readiness","score":74,"band":"good","drivers":[{"code":"hrv","text":"HRV in your normal range"},{"code":"sleep","text":"7h 40m of sleep"}]}"#),
            ("quick_replies", #"{"items":["Why?","Make it harder"]}"#),
            ("message_end", #"{"id":"m-demo-a","state":"complete","usage":{"inputTokens":0,"outputTokens":0},"costUsd":0}"#),
        ]
        return frames.enumerated().map { i, f in "id: m-demo-a:\(i)\nevent: \(f.0)\ndata: \(f.1)\n\n" }.joined()
    }

    static func routes() -> [String: String] {
        [
            "GET /api/coach/chat/status": #"{"enabled":true,"reason":"ok","message":null,"spendMonthUsd":3.12,"softCapUsd":25,"hardCapUsd":40,"budget":"normal","models":{"chat":"demo","planner":"demo","summary":"demo"}}"#,
            "GET /api/coach/chat/key": #"{"source":"settings","last4":"x9Qa"}"#,
            "PUT /api/coach/chat/key": #"{"source":"settings","last4":"x9Qa"}"#,
            "DELETE /api/coach/chat/key": #"{"source":"none","last4":null}"#,
            "GET /api/coach/chat/threads": #"{"threads":[{"id":"t1","title":"Game week","createdAt":"\#(day(0))T08:00:00Z","updatedAt":"\#(day(0))T08:00:05Z","lastMessagePreview":"I'd move intervals to Saturday."}]}"#,
            "POST /api/coach/chat/threads": #"{"id":"t2","title":"New conversation","createdAt":"\#(day(0))T09:00:00Z","updatedAt":"\#(day(0))T09:00:00Z","lastMessagePreview":null}"#,
            "GET /api/coach/chat/": #"{"thread":{"id":"t1","title":"Game week"},"messages":\#(messages())}"#,
            "POST /api/coach/chat/": sse(),
            "POST /api/coach/me/proposals/": proposal().replacingOccurrences(of: #""state":"Pending""#, with: #""state":"Accepted""#),
            "GET /api/coach/settings/schema": schema,
            "GET /api/coach/me/settings": #"{"values":{"primary_goal":"basketball_performance"},"onboarded":true,"onboardedAt":"\#(day(-10))T08:00:00Z"}"#,
            "PUT /api/coach/me/settings": #"{"values":{"primary_goal":"basketball_performance"},"onboarded":true,"onboardedAt":"\#(day(-10))T08:00:00Z"}"#,
            "GET /api/coach/me/memory": #"{"memories":[{"id":"mem1","key":"team_game","label":"Team game","value":"Thu 20:00","evidence":"You said so on Monday","source":"chat","confidence":0.9},{"id":"mem2","key":"morning_sessions","label":"Prefers mornings","value":true,"source":"inferred","confidence":0.7}]}"#,
            "GET /api/coach/me/usage": #"{"month":"\#(String(day(0).prefix(7)))","spendUsd":3.12,"softCapUsd":25,"hardCapUsd":40,"byModel":[{"model":"chat","calls":41,"costUsd":2.4},{"model":"summary","calls":30,"costUsd":0.72}],"days":[{"date":"\#(day(-2))","costUsd":0.8},{"date":"\#(day(-1))","costUsd":1.1},{"date":"\#(day(0))","costUsd":1.22}]}"#,
            "PUT /api/coach/me/rpe": #"{"ok":true,"load":420}"#,
            "GET /api/coach/me/onboarding/state": #"{"progress":null,"onboarded":true,"today":"\#(day(0))","found":{"garminConnected":true,"wellnessDays":89,"activities90":15,"vo2max":{"value":51,"date":"\#(day(-3))","sport":"running"},"restingHr":52,"maxHr":191,"maxHrSource":"garmin","hrvNights":61,"hrvAvg7":58,"sleepAvgHours":7.1,"weeklyRunKm":14.2,"runsPerWeek":1.6,"longestRun30Km":10.4,"sportCounts":{"run":7,"basketball":5},"basketballSlots":[{"weekday":"tue","time":"20:00","minutes":90,"count":4}],"recentRuns":[{"date":"\#(day(-2))","km":8.1,"minutes":44,"paceSecPerKm":326,"title":"Easy run"},{"date":"\#(day(-6))","km":5,"minutes":24,"paceSecPerKm":288,"title":"Parkrun"}],"vdot":{"value":46.2,"source":"best_run","distanceKm":5,"seconds":1440,"date":"\#(day(-6))"},"missing":[]}}"#,
            "PUT /api/coach/me/onboarding/progress": #"{"progress":{"step":"goals","answers":{},"updatedAt":"\#(day(0))T09:00:00Z"}}"#,
            "POST /api/coach/me/onboarding/preview": #"{"week":{"start":"\#(day(1))","days":[{"date":"\#(day(1))","sessions":[{"id":"p1","source":"coach","date":"\#(day(1))","startTime":"18:00","sport":"strength","intent":"strength","title":"Strength A · full body","minutes":50,"km":null,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(2))","sessions":[{"id":"p2","source":"game","date":"\#(day(2))","startTime":"20:00","sport":"basketball","intent":"game","title":"Team game","minutes":90,"km":null,"hard":true,"locked":true,"status":"Planned"}]},{"date":"\#(day(3))","sessions":[{"id":"p3","source":"coach","date":"\#(day(3))","startTime":"18:00","sport":"ride","intent":"recovery","title":"Recovery spin 30' Z1","minutes":30,"km":null,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(4))","sessions":[]},{"date":"\#(day(5))","sessions":[{"id":"p4","source":"coach","date":"\#(day(5))","startTime":"18:00","sport":"run","intent":"endurance","title":"Easy run 35' Z2","minutes":35,"km":6,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(6))","sessions":[{"id":"p5","source":"coach","date":"\#(day(6))","startTime":"09:00","sport":"run","intent":"endurance","title":"Long run 10.5 km Z2","minutes":70,"km":10.5,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(7))","sessions":[]}],"dropped":[],"checks":[],"hardDays":1,"totalMinutes":275},"phases":[{"key":"in_season","weeks":3,"from":"\#(day(1))"},{"key":"deload","weeks":1,"from":"\#(day(22))"},{"key":"in_season","weeks":3,"from":"\#(day(29))"},{"key":"deload","weeks":1,"from":"\#(day(50))"}],"goal":{"kind":"basketball_performance","distanceKm":null,"date":null,"targetSeconds":null,"predictedSeconds":null,"weeks":null},"paces":{"vdot":46.2,"source":"best_run","recovery":[362,390],"easy":[326,362],"marathon":[276,286],"threshold":[262,270],"interval":[240,246],"repetition":[224,230]},"hrZones":{"maxHeartRate":191,"restingHeartRate":52,"source":"garmin","method":"reserve","zones":[{"zone":1,"minBpm":122,"maxBpm":134},{"zone":2,"minBpm":135,"maxBpm":148},{"zone":3,"minBpm":149,"maxBpm":161},{"zone":4,"minBpm":162,"maxBpm":175},{"zone":5,"minBpm":176,"maxBpm":191}]},"weeklyLoad":{"planned":1980,"recent":1850,"rampPct":7},"startingVolume":{"runKm":16.5,"recentRunKm":14.2,"minutes":275,"sessions":4},"why":[{"code":"game_lock","params":{"days":["tue"]}},{"code":"recovery_after_game","params":{}},{"code":"long_day","params":{"day":"sat","km":10.5}},{"code":"paces_from","params":{"source":"best_run","vdot":46.2}}]}"#,
            "POST /api/coach/me/onboarding": #"{"values":{"primary_goal":"basketball_performance"},"onboarded":true,"onboardedAt":"\#(day(0))T09:00:00Z","plan":{"proposal":null,"planError":null}}"#,
            "PUT /api/coach/me/checkins/": #"{"checkin":{},"gates":[{"ruleId":"PAIN_GATE","ok":true,"severity":"info","message":"No pain gates today"}]}"#,
            "GET /api/coach/library": #"{"items":[{"key":"five-spot-cs-three","ref":"drill:five-spot-cs-three","name":"5-spot catch-and-shoot 3s","kind":"drill","category":"shooting","measure":"shots","defaultDose":{"shots":25},"impact":"low","rpe":5,"level":2,"equipment":["ball","hoop"],"space":"half_court","cue":"Feet set before the catch"},{"key":"two-ball-dribbling","ref":"drill:two-ball-dribbling","name":"Two-ball dribbling","kind":"drill","category":"ball_handling","measure":"time","defaultDose":{"time_s":60},"impact":"low","rpe":6,"level":1,"equipment":["two_balls"],"space":"any","cue":"Eyes up"}]}"#,
            "POST /api/workouts/custom/validate": #"{"valid":true,"doc":\#(doc),"estimate":{"minutes":45,"load":290,"impact":"medium","contacts":0},"issues":[]}"#,
            "POST /api/workouts/custom/scale": #"{"doc":\#(doc),"estimate":{"minutes":30,"load":200,"impact":"medium","contacts":0},"issues":[]}"#,
            "GET /api/workouts/custom/templates": #"{"templates":[{"key":"guard-skills","name":"Guard skills","sport":"basketball","minutes":45,"doc":\#(doc)}]}"#,
            "GET /api/workouts/custom/w1": #"{"id":"w1","name":"Guard skills · 45 min","sport":"basketball","doc":\#(doc),"estimate":{"minutes":45},"visibility":"private","shareUrl":null,"version":1}"#,
            "GET /api/workouts/custom": #"{"workouts":[{"id":"w1","name":"Guard skills · 45 min","sport":"basketball","estMinutes":45,"visibility":"private","updatedAt":"\#(day(-1))T18:00:00Z","version":1}]}"#,
            "POST /api/workouts/custom/w2/compile": #"{"routines":[{"target":"hoops","id":"h1","name":"Guard skills"}],"scheduled":true}"#,
            "POST /api/workouts/custom": #"{"id":"w2","name":"Guard skills · 45 min","sport":"basketball","doc":\#(doc),"estimate":{"minutes":45},"visibility":"private","shareUrl":null,"version":1}"#,
        ]
    }
}
