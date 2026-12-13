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
       {"key":"team_games","label":"Regular weekly games (optional)","labelHe":"משחקים שבועיים קבועים (לא חובה)","type":"teamGames","onboarding":false,"default":[]},
       {"key":"run_goal_mode","label":"Running goal","labelHe":"מטרת ריצה","type":"enum","onboarding":false,"default":"auto",
        "options":[{"value":"auto","label":"Automatic","labelHe":"אוטומטי"},{"value":"complete","label":"Finish the distance","labelHe":"לסיים את המרחק"},{"value":"pace","label":"A faster time","labelHe":"זמן מהיר יותר"}]},
       {"key":"run_targets","label":"Extra running targets","labelHe":"יעדי ריצה נוספים","type":"runTargets","onboarding":false,"default":[]},
       {"key":"run_workouts","label":"Preferred workouts","labelHe":"אימונים מועדפים","type":"multi","onboarding":false,"default":[],
        "options":[{"value":"norwegian_4x4","label":"Norwegian 4x4","labelHe":"נורווגי 4x4"},{"value":"threshold","label":"Threshold intervals","labelHe":"אינטרוולים בסף"},{"value":"tempo","label":"Tempo run","labelHe":"ריצת טמפו"},{"value":"vo2_intervals","label":"VO2max intervals","labelHe":"אינטרוולים VO2max"},{"value":"hills","label":"Hills","labelHe":"עליות"}]},
       {"key":"strength_split","label":"Strength split","labelHe":"חלוקת אימוני כוח","type":"strengthSplit","onboarding":false,"default":{"split":"auto","upper":2,"lower":2},
        "options":[{"value":"auto","label":"Automatic","labelHe":"אוטומטי"},{"value":"upper_lower","label":"Upper / lower","labelHe":"עליון-תחתון"},{"value":"full_body","label":"Full body","labelHe":"כל הגוף"},{"value":"ppl","label":"Push / pull / legs","labelHe":"דחיפה-משיכה-רגליים"}]}]},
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

    static let strengthTemplates = #"""
    {"templates":[
      {"id":"tpl-upper-a","name":"Upper A · push","region":"upper","minutes":50,"exercises":[
        {"name":"Bench Press","sets":3,"repsMin":6,"repsMax":8,"last":{"date":"\#(day(-4))","weightKg":80,"reps":8},"e1rm":101.3,"nextWeightKg":82.5,"nextReps":6,"suggestion":"Last 80 kg × 8 → try 82.5 kg × 6"},
        {"name":"Overhead Press","sets":3,"repsMin":8,"repsMax":10,"last":{"date":"\#(day(-4))","weightKg":45,"reps":9},"e1rm":58.5,"nextWeightKg":45,"nextReps":10,"suggestion":"Last 45 kg × 9 → try 45 kg × 10"},
        {"name":"Cable Fly","sets":3,"repsMin":12,"repsMax":15,"last":null,"e1rm":null,"nextWeightKg":null,"nextReps":null,"suggestion":null}]},
      {"id":"tpl-upper-b","name":"Upper B · pull","region":"upper","minutes":55,"exercises":[
        {"name":"Pull-up","sets":4,"repsMin":6,"repsMax":10,"last":null,"e1rm":null,"nextWeightKg":null,"nextReps":null,"suggestion":null},
        {"name":"Barbell Row","sets":3,"repsMin":8,"repsMax":10,"last":{"date":"\#(day(-2))","weightKg":70,"reps":10},"e1rm":93.3,"nextWeightKg":72.5,"nextReps":8,"suggestion":"Last 70 kg × 10 → try 72.5 kg × 8"}]}],
     "upper":["tpl-upper-a","tpl-upper-b"]}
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
            "POST /api/coach/me/onboarding/preview": #"{"week":{"start":"\#(day(1))","days":[{"date":"\#(day(1))","sessions":[{"id":"p1","source":"coach","date":"\#(day(1))","startTime":"18:00","sport":"strength","intent":"strength","title":"Your Upper A · push","minutes":50,"km":null,"hard":false,"locked":false,"status":"Planned","templateId":"tpl-upper-a","region":"upper","focus":null,"workout":null}]},{"date":"\#(day(2))","sessions":[{"id":"p2","source":"game","date":"\#(day(2))","startTime":"20:00","sport":"basketball","intent":"game","title":"Team game","minutes":90,"km":null,"hard":true,"locked":true,"status":"Planned"}]},{"date":"\#(day(3))","sessions":[{"id":"p3","source":"coach","date":"\#(day(3))","startTime":"18:00","sport":"ride","intent":"recovery","title":"Recovery spin 30' Z1","minutes":30,"km":null,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(4))","sessions":[{"id":"p6","source":"coach","date":"\#(day(4))","startTime":"18:00","sport":"strength","intent":"strength","title":"Legs · power (40 contacts)","minutes":45,"km":null,"hard":true,"locked":false,"status":"Planned","templateId":null,"region":"lower","focus":"Power: contrast pairs (Back Squat → jumps)"}]},{"date":"\#(day(5))","sessions":[{"id":"p4","source":"coach","date":"\#(day(5))","startTime":"18:00","sport":"run","intent":"endurance","title":"Easy run 35' Z2","minutes":35,"km":6,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(6))","sessions":[{"id":"p5","source":"coach","date":"\#(day(6))","startTime":"09:00","sport":"run","intent":"endurance","title":"Long run 10.5 km Z2","minutes":70,"km":10.5,"hard":false,"locked":false,"status":"Planned"}]},{"date":"\#(day(7))","sessions":[]}],"dropped":[],"checks":[],"hardDays":1,"totalMinutes":275},"phases":[{"key":"in_season","weeks":3,"from":"\#(day(1))"},{"key":"deload","weeks":1,"from":"\#(day(22))"},{"key":"in_season","weeks":3,"from":"\#(day(29))"},{"key":"deload","weeks":1,"from":"\#(day(50))"}],"goal":{"kind":"basketball_performance","distanceKm":null,"date":null,"targetSeconds":null,"predictedSeconds":null,"weeks":null},"paces":{"vdot":46.2,"source":"best_run","recovery":[362,390],"easy":[326,362],"marathon":[276,286],"threshold":[262,270],"interval":[240,246],"repetition":[224,230]},"hrZones":{"maxHeartRate":191,"restingHeartRate":52,"source":"garmin","method":"reserve","zones":[{"zone":1,"minBpm":122,"maxBpm":134},{"zone":2,"minBpm":135,"maxBpm":148},{"zone":3,"minBpm":149,"maxBpm":161},{"zone":4,"minBpm":162,"maxBpm":175},{"zone":5,"minBpm":176,"maxBpm":191}]},"weeklyLoad":{"planned":1980,"recent":1850,"rampPct":7},"startingVolume":{"runKm":16.5,"recentRunKm":14.2,"minutes":275,"sessions":4},"why":[{"code":"game_lock","params":{"days":["tue"]}},{"code":"recovery_after_game","params":{}},{"code":"long_day","params":{"day":"sat","km":10.5}},{"code":"paces_from","params":{"source":"best_run","vdot":46.2}},{"code":"pace_focus","params":{"quality":2}},{"code":"quality_types","params":{"types":["norwegian_4x4","threshold"]}},{"code":"phase","params":{"phase":"base","weeksToRace":null}},{"code":"strength_split","params":{"upper":2,"lower":2}},{"code":"lower_on_hard_days","params":{}},{"code":"upper_on_easy_days","params":{}},{"code":"game_dates","params":{"dates":["\#(day(2))"]}},{"code":"targets","params":{"count":1}}],"focus":"pace","targets":[{"kind":"target","distanceKm":5,"date":null,"targetSeconds":1199,"currentSeconds":1440,"currentPace":288,"goalPace":240}],"goalPaces":{"vdot":52.4,"source":"goal","easy":[292,324],"marathon":[248,256],"threshold":[234,242],"interval":[214,220],"repetition":[200,206]}}"#,
            "GET /api/coach/me/games": #"{"games":[{"id":"g-past","date":"\#(day(-5))","time":"20:00","minutes":90,"opponent":"Maccabi","note":null,"status":"played"},{"id":"g1","date":"\#(day(2))","time":"20:00","minutes":90,"opponent":"Hapoel","note":"Away","status":"scheduled"},{"id":"g2","date":"\#(day(9))","time":"20:30","minutes":90,"opponent":null,"note":null,"status":"cancelled"},{"id":"g3","date":"\#(day(16))","time":"20:00","minutes":90,"opponent":"Elitzur","note":null,"status":"scheduled"}],"next":{"id":"g1","date":"\#(day(2))","time":"20:00","minutes":90,"opponent":"Hapoel","note":"Away","status":"scheduled"},"regular":[{"weekday":"tue","time":"20:00","minutes":90}]}"#,
            "POST /api/coach/me/games/bulk": #"{"games":[{"id":"g4","date":"\#(day(23))","time":"20:00","minutes":90,"opponent":null,"note":null,"status":"scheduled"}],"replan":{"weeks":[]}}"#,
            "POST /api/coach/me/games": #"{"game":{"id":"g4","date":"\#(day(23))","time":"20:00","minutes":90,"opponent":null,"note":null,"status":"scheduled"},"replan":{"weeks":[{"weekStart":"\#(day(21))","proposalId":"p-demo","state":"Accepted","error":null}]}}"#,
            "PUT /api/coach/me/games/": #"{"game":{"id":"g1","date":"\#(day(2))","time":"20:00","minutes":90,"opponent":"Hapoel","note":"Away","status":"scheduled"},"replan":{"weeks":[]}}"#,
            "DELETE /api/coach/me/games/": #"{"replan":{"weeks":[]}}"#,
            "POST /api/coach/me/onboarding": #"{"values":{"primary_goal":"basketball_performance"},"onboarded":true,"onboardedAt":"\#(day(0))T09:00:00Z","plan":{"proposal":null,"planError":null}}"#,
            "GET /api/coach/me/strength/templates": strengthTemplates,
            "PUT /api/coach/me/sessions/p1/template": #"{"session":{"id":"p1","source":"coach","date":"\#(day(1))","startTime":"18:00","sport":"strength","intent":"strength","title":"Your Upper B · pull","minutes":55,"km":null,"hard":false,"locked":false,"status":"Planned","templateId":"tpl-upper-b","region":"upper","focus":null,"workout":null}}"#,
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
