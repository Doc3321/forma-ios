import Foundation

/// Demo data for the train screens (UI tests / screenshots run with -demo). "METHOD /api/path-prefix" → JSON.
/// Built relative to today so the week plan, calendar and charts always have something to show.
extension DemoFixtures {
    static let train: [String: String] = TrainDemo.routes()
}

private enum TrainDemo {
    static func day(_ offset: Int) -> String { TrainDates.addDays(DateOnly.today, offset) }
    static func at(_ offset: Int, hour: Int) -> String { "\(day(offset))T\(String(format: "%02d", hour)):00:00Z" }

    static func exercise(_ id: String, _ name: String, _ muscle: String, _ equipment: String, tracking: String = "WeightReps") -> String {
        #"{"id":"\#(id)","name":"\#(name)","muscleGroup":"\#(muscle)","equipment":"\#(equipment)","isUnilateral":false,"notes":null,"isCustom":false,"tracking":"\#(tracking)","category":"Strength"}"#
    }

    static let exercises = [
        exercise("e-bench", "Bench Press", "Chest", "Barbell"),
        exercise("e-squat", "Back Squat", "Quads", "Barbell"),
        exercise("e-row", "Barbell Row", "Back", "Barbell"),
        exercise("e-ohp", "Overhead Press", "Shoulders", "Barbell"),
        exercise("e-rdl", "Romanian Deadlift", "Hamstrings", "Barbell"),
        exercise("e-pullup", "Pull-up", "Back", "Bodyweight", tracking: "Bodyweight"),
        exercise("e-curl", "Dumbbell Curl", "Biceps", "Dumbbell"),
        exercise("e-plank", "Plank", "Core", "Bodyweight", tracking: "Duration"),
    ]

    static func templateExercise(_ id: String, _ exerciseId: String, _ name: String, _ muscle: String, position: Int, sets: Int,
                                 repsMin: Int, repsMax: Int, warmups: Int = 0, superset: String? = nil, tracking: String = "WeightReps",
                                 duration: Int? = nil) -> String {
        let group = superset.map { "\"\($0)\"" } ?? "null"
        let dur = duration.map { String($0) } ?? "null"
        return #"{"id":"\#(id)","exerciseId":"\#(exerciseId)","exerciseName":"\#(name)","muscleGroup":"\#(muscle)","position":\#(position),"supersetGroup":\#(group),"targetSets":\#(sets),"targetRepsMin":\#(repsMin),"targetRepsMax":\#(repsMax),"targetRpe":null,"restSeconds":120,"warmupSets":\#(warmups),"notes":null,"tracking":"\#(tracking)","category":"Strength","targetRir":null,"targetWeightKg":null,"tempo":null,"targetDurationSeconds":\#(dur),"details":null,"slotKey":"slot-\#(id)"}"#
    }

    static func template(_ id: String, _ name: String, folder: String?, sortOrder: Int, updated: String,
                         favorite: Bool = false, timesDone: Int = 0, exercises: [String]) -> String {
        let f = folder.map { "\"\($0)\"" } ?? "null"
        let list = exercises.joined(separator: ",")
        return #"{"id":"\#(id)","name":"\#(name)","notes":null,"folder":\#(f),"sortOrder":\#(sortOrder),"updatedAt":"\#(updated)","exercises":[\#(list)],"circuits":[],"type":"Strength","steps":[],"details":null,"runType":null,"isFavorite":\#(favorite),"timesDone":\#(timesDone),"lastDoneOn":null}"#
    }

    static let upperA = template("t-upper-a", "Upper A", folder: "Upper / Lower", sortOrder: 0, updated: at(-3, hour: 9), favorite: true, timesDone: 7, exercises: [
        templateExercise("te1", "e-bench", "Bench Press", "Chest", position: 0, sets: 3, repsMin: 6, repsMax: 8, warmups: 2),
        templateExercise("te2", "e-row", "Barbell Row", "Back", position: 1, sets: 3, repsMin: 8, repsMax: 10),
        templateExercise("te3", "e-ohp", "Overhead Press", "Shoulders", position: 2, sets: 3, repsMin: 8, repsMax: 10, superset: "A"),
        templateExercise("te4", "e-pullup", "Pull-up", "Back", position: 3, sets: 3, repsMin: 6, repsMax: 10, superset: "A", tracking: "Bodyweight"),
    ])

    static let lowerA = template("t-lower-a", "Lower A", folder: "Upper / Lower", sortOrder: 1, updated: at(-5, hour: 9), exercises: [
        templateExercise("te5", "e-squat", "Back Squat", "Quads", position: 0, sets: 4, repsMin: 5, repsMax: 6, warmups: 3),
        templateExercise("te6", "e-rdl", "Romanian Deadlift", "Hamstrings", position: 1, sets: 3, repsMin: 8, repsMax: 10),
        templateExercise("te7", "e-plank", "Plank", "Core", position: 2, sets: 3, repsMin: 1, repsMax: 1, tracking: "Duration", duration: 45),
    ])

    static let arms = template("t-arms", "Quick arms", folder: nil, sortOrder: 2, updated: at(-9, hour: 9), exercises: [
        templateExercise("te8", "e-curl", "Dumbbell Curl", "Biceps", position: 0, sets: 3, repsMin: 10, repsMax: 12),
    ])

    static func set(_ id: String, _ n: Int, _ type: String, reps: Int, kg: Double, done: Bool = true, duration: Int? = nil) -> String {
        let dur = duration.map { String($0) } ?? "null"
        return #"{"id":"\#(id)","setNumber":\#(n),"type":"\#(type)","reps":\#(reps),"weightKg":\#(kg),"rpe":null,"rir":null,"isCompleted":\#(done),"completedAt":\#(done ? "\"\(at(-2, hour: 18))\"" : "null"),"durationSeconds":\#(dur)}"#
    }

    static let workout = #"{"id":"w1","templateId":"t-upper-a","name":"Upper A","startedAt":"\#(at(-2, hour: 17))","completedAt":"\#(at(-2, hour: 18))","notes":"Bench felt fast today.","readiness":null,"exercises":[{"id":"we1","exerciseId":"e-bench","exerciseName":"Bench Press","muscleGroup":"Chest","equipment":"Barbell","position":0,"supersetGroup":null,"restSeconds":150,"notes":null,"tracking":"WeightReps","targetRepsMin":6,"targetRepsMax":8,"targetWeightKg":null,"targetDurationSeconds":null,"slotKey":"slot-te1","sets":[\#([set("s1", 1, "Warmup", reps: 10, kg: 40), set("s2", 2, "Working", reps: 8, kg: 80), set("s3", 3, "Working", reps: 7, kg: 80), set("s4", 4, "Working", reps: 6, kg: 80)].joined(separator: ","))]},{"id":"we2","exerciseId":"e-row","exerciseName":"Barbell Row","muscleGroup":"Back","equipment":"Barbell","position":1,"supersetGroup":null,"restSeconds":120,"notes":null,"tracking":"WeightReps","targetRepsMin":8,"targetRepsMax":10,"targetWeightKg":null,"targetDurationSeconds":null,"slotKey":"slot-te2","sets":[\#([set("s5", 1, "Working", reps: 10, kg: 70), set("s6", 2, "Working", reps: 9, kg: 70), set("s7", 3, "Working", reps: 8, kg: 70)].joined(separator: ","))]}]}"#

    static let recap = #"{"workoutId":"w1","name":"Upper A","startedAt":"\#(at(-2, hour: 17))","completedAt":"\#(at(-2, hour: 18))","durationSeconds":3480,"totalVolumeKg":3540,"completedSets":7,"totalReps":48,"prs":[{"exerciseId":"e-bench","exerciseName":"Bench Press","kind":"OneRepMaxEstimate","value":99.3,"previousValue":96.0}],"exercises":[{"exerciseId":"e-bench","exerciseName":"Bench Press","muscleGroup":"Chest","tracking":"WeightReps","completedSets":3,"volumeKg":1680,"bestSet":\#(set("s2", 2, "Working", reps: 8, kg: 80)),"est1Rm":99.3},{"exerciseId":"e-row","exerciseName":"Barbell Row","muscleGroup":"Back","tracking":"WeightReps","completedSets":3,"volumeKg":1890,"bestSet":null,"est1Rm":91.0}]}"#

    static let comparison = #"{"previousWorkoutId":"w0","previousDate":"\#(at(-9, hour: 17))","name":"Upper A","durationSeconds":3480,"previousDurationSeconds":3720,"volume":3540,"previousVolume":3320,"sets":7,"previousSets":7,"exercises":[{"entryId":"we1","exerciseId":"e-bench","name":"Bench Press","tracking":"WeightReps","change":"heavier","now":{"weightKg":80,"reps":8,"durationSeconds":null,"est1Rm":99.3,"date":"\#(at(-2, hour: 17))","workoutName":"Upper A"},"before":{"weightKg":77.5,"reps":8,"durationSeconds":null,"est1Rm":96.0,"date":"\#(at(-9, hour: 17))","workoutName":"Upper A"},"repsDelta":0,"weightDeltaKg":2.5,"durationDelta":0,"volumeNow":1680,"volumeBefore":1600,"slotRecord":true,"allTimeRecord":true},{"entryId":"we2","exerciseId":"e-row","name":"Barbell Row","tracking":"WeightReps","change":"more_reps","now":{"weightKg":70,"reps":10,"durationSeconds":null,"est1Rm":91.0,"date":"\#(at(-2, hour: 17))","workoutName":"Upper A"},"before":{"weightKg":70,"reps":9,"durationSeconds":null,"est1Rm":89.0,"date":"\#(at(-9, hour: 17))","workoutName":"Upper A"},"repsDelta":1,"weightDeltaKg":0,"durationDelta":0,"volumeNow":1890,"volumeBefore":1820,"slotRecord":false,"allTimeRecord":false}]}"#

    /// The workout a demo "Start" opens.
    static let started = #"{"id":"w-demo","templateId":"t-upper-a","name":"Upper A","startedAt":"\#(TrainDates.iso(Date().addingTimeInterval(-600)))","completedAt":null,"notes":null,"readiness":null,"exercises":[{"id":"ae1","exerciseId":"e-bench","exerciseName":"Bench Press","muscleGroup":"Chest","equipment":"Barbell","position":0,"supersetGroup":null,"restSeconds":150,"notes":"Feet planted, slight arch.","tracking":"WeightReps","targetRepsMin":6,"targetRepsMax":8,"targetWeightKg":null,"targetDurationSeconds":null,"slotKey":"slot-te1","sets":[\#([set("as1", 1, "Warmup", reps: 10, kg: 40), set("as2", 2, "Working", reps: 8, kg: 82.5), set("as3", 3, "Working", reps: 0, kg: 0, done: false), set("as4", 4, "Working", reps: 0, kg: 0, done: false)].joined(separator: ","))]},{"id":"ae2","exerciseId":"e-row","exerciseName":"Barbell Row","muscleGroup":"Back","equipment":"Barbell","position":1,"supersetGroup":null,"restSeconds":120,"notes":null,"tracking":"WeightReps","targetRepsMin":8,"targetRepsMax":10,"targetWeightKg":null,"targetDurationSeconds":null,"slotKey":"slot-te2","sets":[\#([set("as5", 1, "Working", reps: 0, kg: 0, done: false), set("as6", 2, "Working", reps: 0, kg: 0, done: false), set("as7", 3, "Working", reps: 0, kg: 0, done: false)].joined(separator: ","))]}]}"#

    static var overview: String {
        let weeks = (0..<12).map { TrainDates.addDays(TrainDates.weekStart(DateOnly.today), -7 * (11 - $0)) }
        let counts = [2, 3, 3, 2, 4, 3, 3, 4, 2, 3, 4, 2]
        let perWeek = zip(weeks, counts).map { #"{"weekStart":"\#($0)","workouts":\#($1)}"# }.joined(separator: ",")
        let days = [-2, -4, -6, -9, -11, -13, -16, -18, -20, -23, -25, -30, -32, -37, -39, -44, -46, -51, -53, -58]
            .map { "\"\(day($0))\"" }.joined(separator: ",")
        return #"{"trainingDays":[\#(days)],"workoutsPerWeek":[\#(perWeek)],"currentWeekStreak":7,"longestWeekStreak":11,"totalWorkouts":86,"totalVolumeKg":412000,"workoutsThisWeek":2,"setsThisWeek":31,"volumeThisWeekKg":9850}"#
    }

    static var weeklyVolume: String {
        let weeks = (0..<12).map { TrainDates.addDays(TrainDates.weekStart(DateOnly.today), -7 * (11 - $0)) }
        return "[" + weeks.enumerated().map { i, w in
            let v = 7000 + i * 350
            return #"{"weekStart":"\#(w)","totalVolumeKg":\#(v),"sets":\#(28 + i % 4),"byMuscleGroup":{"Chest":\#(v / 4),"Back":\#(v / 4),"Quads":\#(v / 4)},"setsByMuscleGroup":{"Chest":9,"Back":10,"Quads":8,"Hamstrings":5,"Shoulders":6,"Biceps":4,"Core":3}}"#
        }.joined(separator: ",") + "]"
    }

    static func muscles(_ name: String, _ type: String) -> String {
        if type == "Basketball" || type == "Running" { return #"["legs","cardio"]"# }
        if name.hasPrefix("Upper") { return #"["push","pull"]"# }
        if name.hasPrefix("Lower") { return #"["legs","core"]"# }
        if name.hasPrefix("Core") { return #"["core"]"# }
        return "[]"
    }

    static func item(_ offset: Int, name: String, type: String, entry: String, template: String?, position: Int = 0,
                     isRest: Bool = false, workoutId: String? = nil, hoopsKind: String? = nil, minutes: Int? = nil,
                     state forced: String? = nil, missReason: String? = nil, movedFrom: String? = nil) -> String {
        let date = day(offset)
        let state: String = forced ?? (isRest ? "rest" : (workoutId != nil ? "done" : (offset < 0 ? "missed" : "planned")))
        func q(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "null" }
        let mins = minutes.map { String($0) } ?? "null"
        let counts = !isRest && !["moved", "rest", "unscheduled", "replaced"].contains(state)
        return #"{"date":"\#(date)","source":"schedule","scheduleId":"s1","scheduleName":"Upper / Lower + court","entryId":"\#(entry)","templateId":\#(q(template)),"sessionId":null,"name":"\#(name)","type":"\#(type)","week":null,"weekLabel":null,"deload":false,"isOptional":false,"isRest":\#(isRest),"position":\#(position),"workoutId":\#(q(workoutId)),"completed":\#(workoutId != nil),"hoopsTemplateId":null,"hoopsKind":\#(q(hoopsKind)),"plannedMinutes":\#(mins),"state":"\#(state)","plannedFor":"\#(movedFrom ?? date)","movedFrom":\#(q(movedFrom)),"movedTo":null,"hoopsSessionId":null,"minutes":\#(mins),"minutesEstimated":false,"manuallyCompleted":false,"flexible":false,"placed":false,"format":null,"variant":null,"customFormat":null,"goal":null,"notes":null,"replacesEntryId":null,"replacedBy":null,"lowerBody":\#(type == "Strength" && name.hasPrefix("Lower")),"conflicts":null,"counts":\#(counts),"muscleGroups":\#(isRest ? "null" : muscles(name, type)),"missReason":\#(q(missReason))}"#
    }

    static var calendar: String {
        let start = TrainDates.weekStart(DateOnly.today)
        let todayOffset = (0..<7).first { TrainDates.addDays(start, $0) == DateOnly.today } ?? 0
        func off(_ weekday: Int) -> Int { weekday - 1 - todayOffset }   // weekday 1 = Monday … 7 = Sunday (weeks start Monday)
        return "[" + [
            item(off(1), name: "Upper A", type: "Strength", entry: "en1", template: "t-upper-a", workoutId: off(1) < 0 ? "w1" : nil, minutes: 60),
            item(off(2), name: "Team practice", type: "Basketball", entry: "en2", template: nil, hoopsKind: "TeamPractice", minutes: 120),
            item(off(2), name: "Tempo run", type: "Running", entry: "en7", template: nil, position: 1, minutes: 40,
                 state: "skipped", missReason: "Sick"),
            item(off(3), name: "Lower A", type: "Strength", entry: "en3", template: "t-lower-a", minutes: 55),
            item(off(4), name: "Core finisher", type: "Strength", entry: "en6", template: nil, minutes: 20,
                 state: off(4) < 0 ? "missed" : "planned", movedFrom: day(off(3))),
            item(off(5), name: "Upper A", type: "Strength", entry: "en4", template: "t-upper-a", minutes: 60),
            item(off(6), name: "Rest day", type: "Rest", entry: "en5", template: nil, isRest: true),
        ].joined(separator: ",") + "]"
    }

    static let schedule = #"{"id":"s1","name":"Upper / Lower + court","description":"Three gym days around team practice.","timeZone":"UTC","startDate":"\#(day(-21))","weeks":null,"endDate":null,"isActive":true,"weekNotes":[],"entries":[{"id":"en1","templateId":"t-upper-a","templateName":"Upper A","templateType":"Strength","weekday":"Monday","weeks":null,"position":0,"isOptional":false,"isRest":false,"label":null,"hoopsTemplateId":null,"hoopsKind":null,"plannedMinutes":60,"isFlexible":false,"slotKey":null,"preferredWeekday":null},{"id":"en2","templateId":null,"templateName":"Team practice","templateType":"Basketball","weekday":"Tuesday","weeks":null,"position":0,"isOptional":false,"isRest":false,"label":"Team practice","hoopsTemplateId":null,"hoopsKind":"TeamPractice","plannedMinutes":120,"isFlexible":false,"slotKey":null,"preferredWeekday":null},{"id":"en3","templateId":"t-lower-a","templateName":"Lower A","templateType":"Strength","weekday":"Wednesday","weeks":null,"position":0,"isOptional":false,"isRest":false,"label":null,"hoopsTemplateId":null,"hoopsKind":null,"plannedMinutes":55,"isFlexible":false,"slotKey":null,"preferredWeekday":null},{"id":"en4","templateId":"t-upper-a","templateName":"Upper A","templateType":"Strength","weekday":"Friday","weeks":null,"position":0,"isOptional":false,"isRest":false,"label":null,"hoopsTemplateId":null,"hoopsKind":null,"plannedMinutes":60,"isFlexible":false,"slotKey":null,"preferredWeekday":null},{"id":"en5","templateId":null,"templateName":null,"templateType":null,"weekday":"Saturday","weeks":null,"position":0,"isOptional":false,"isRest":true,"label":"Rest day","hoopsTemplateId":null,"hoopsKind":null,"plannedMinutes":null,"isFlexible":false,"slotKey":null,"preferredWeekday":null}]}"#

    static let programs = #"[{"id":"p1","slug":"starter-strength","name":"Starter Strength","description":"Three full-body days a week.","routines":[{"id":"pr1","name":"Day A","exercises":[{"exerciseId":"e-squat","exerciseName":"Back Squat","muscleGroup":"Quads","warmupSets":2,"targetSets":3,"targetRepsMin":5,"targetRepsMax":5,"restSeconds":180,"notes":null},{"exerciseId":"e-bench","exerciseName":"Bench Press","muscleGroup":"Chest","warmupSets":1,"targetSets":3,"targetRepsMin":5,"targetRepsMax":5,"restSeconds":180,"notes":null}]},{"id":"pr2","name":"Day B","exercises":[{"exerciseId":"e-rdl","exerciseName":"Romanian Deadlift","muscleGroup":"Hamstrings","warmupSets":1,"targetSets":3,"targetRepsMin":8,"targetRepsMax":10,"restSeconds":150,"notes":"Hinge, soft knees."},{"exerciseId":"e-ohp","exerciseName":"Overhead Press","muscleGroup":"Shoulders","warmupSets":1,"targetSets":3,"targetRepsMin":5,"targetRepsMax":8,"restSeconds":150,"notes":null}]}]}]"#

    static let prs = #"[{"exerciseId":"e-bench","exerciseName":"Bench Press","kind":"OneRepMaxEstimate","value":99.3,"achievedAt":"\#(at(-2, hour: 18))"},{"exerciseId":"e-bench","exerciseName":"Bench Press","kind":"MaxWeight","value":85,"achievedAt":"\#(at(-16, hour: 18))"},{"exerciseId":"e-squat","exerciseName":"Back Squat","kind":"OneRepMaxEstimate","value":131.5,"achievedAt":"\#(at(-4, hour: 18))"},{"exerciseId":"e-plank","exerciseName":"Plank","kind":"MaxDuration","value":95,"achievedAt":"\#(at(-11, hour: 18))"},{"exerciseId":"e-pullup","exerciseName":"Pull-up","kind":"MaxReps","value":12,"achievedAt":"\#(at(-6, hour: 18))"}]"#

    static var progress: String {
        "[" + (0..<10).map { i in
            let kg = 72.5 + Double(i) * 1.25
            return #"{"date":"\#(day(-7 * (9 - i) - 2))","est1Rm":\#(kg * 1.25),"topWeightKg":\#(kg),"volumeKg":\#(Int(kg * 22)),"maxReps":8,"maxDurationSeconds":0}"#
        }.joined(separator: ",") + "]"
    }

    static let history = #"[{"workoutId":"w1","date":"\#(at(-2, hour: 17))","sets":[\#([set("s2", 1, "Working", reps: 8, kg: 80), set("s3", 2, "Working", reps: 7, kg: 80), set("s4", 3, "Working", reps: 6, kg: 80)].joined(separator: ","))],"topWeightKg":80,"est1Rm":99.3,"volumeKg":1680,"workoutName":"Upper A"}]"#

    static let summaries = #"[{"id":"w1","name":"Upper A","startedAt":"\#(at(-2, hour: 17))","completedAt":"\#(at(-2, hour: 18))","exerciseCount":4,"completedSets":13,"totalVolumeKg":5240,"exerciseNames":["Bench Press","Barbell Row","Overhead Press","Pull-up"]},{"id":"w2","name":"Lower A","startedAt":"\#(at(-4, hour: 17))","completedAt":"\#(at(-4, hour: 18))","exerciseCount":3,"completedSets":10,"totalVolumeKg":6120,"exerciseNames":["Back Squat","Romanian Deadlift","Plank"]},{"id":"w3","name":"Upper A","startedAt":"\#(at(-9, hour: 17))","completedAt":"\#(at(-9, hour: 18))","exerciseCount":4,"completedSets":13,"totalVolumeKg":4980,"exerciseNames":["Bench Press","Barbell Row","Overhead Press","Pull-up"]}]"#

    static let dashboard = #"{"today":{"hasActiveWorkout":false,"activeWorkoutId":null,"plannedRun":null},"nutrition":{"calories":1650,"targetCalories":2500,"proteinG":120,"targetProteinG":170,"carbsG":180,"targetCarbsG":280,"fatG":55,"targetFatG":80},"weightTrend":null,"runningWeek":{"distanceKm":14.2,"plannedKm":20,"runs":2},"strengthWeek":{"workouts":2,"sets":31,"volumeKg":9850},"week":[{"date":"\#(day(-1))","strength":true,"run":false,"plannedRun":false,"hoops":true,"ride":false}],"upcoming":[],"recentPrs":[],"trainingWeek":{"workoutsThisWeek":2,"weeklyGoal":4,"weekStreak":7},"water":{"todayMl":1250,"targetMl":3000},"ridingWeek":{"distanceKm":32.5,"rides":1}}"#

    static let importResult = #"{"saved":false,"name":"Upper / Lower","workouts":[{"index":0,"name":"Upper A","type":"Strength","target":"routine","templateId":null,"hoopsTemplateId":null,"reused":false,"nameTaken":false,"scheduled":true}],"scheduleId":null,"alreadyScheduled":false,"startDate":"\#(DateOnly.today)","weeks":null,"unresolved":[],"newExercises":[],"warnings":[],"conflicts":[],"unresolvedDrills":[],"newDrills":[]}"#

    // MARK: Rescheduling (GET /api/training/reschedule, POST /api/training/missed and /reschedule/apply)

    static func psession(_ entry: String, _ offset: Int, _ title: String, kind: String = "gym", minutes: Int, muscles: String,
                         state: String = "planned", missed: Bool = false, moved: Bool = false) -> String {
        #"{"sessionId":"\#(entry):\#(day(offset))","entryId":"\#(entry)","plannedFor":"\#(day(offset))","title":"\#(title)","kind":"\#(kind)","minutes":\#(minutes),"muscleGroups":\#(muscles),"optional":false,"state":"\#(state)","missed":\#(missed),"moved":\#(moved)}"#
    }

    static func pday(_ offset: Int, rest: Bool = false, _ sessions: [String]) -> String {
        #"{"date":"\#(day(offset))","restDay":\#(rest),"sessions":[\#(sessions.joined(separator: ","))]}"#
    }

    /// Yesterday's Lower A and core finisher were missed; Lower A goes to tomorrow, the finisher merges into the
    /// day after, and the tempo run can't fit without stacking legs on consecutive days.
    static var proposal: String {
        let upperDone = psession("en1", -2, "Upper A", minutes: 60, muscles: #"["push","pull"]"#, state: "done")
        let tempo = psession("en7", -2, "Tempo run", kind: "run", minutes: 40, muscles: #"["legs","cardio"]"#, state: "missed", missed: true)
        let lower = psession("en3", -1, "Lower A", minutes: 55, muscles: #"["legs","core"]"#, state: "missed", missed: true)
        let core = psession("en6", -1, "Core finisher", minutes: 20, muscles: #"["core"]"#, state: "missed", missed: true)
        let upperB = psession("en8", 0, "Upper B", minutes: 60, muscles: #"["push","pull"]"#)
        let upperA = psession("en4", 2, "Upper A", minutes: 60, muscles: #"["push","pull"]"#)
        let lowerMoved = psession("en3", -1, "Lower A", minutes: 55, muscles: #"["legs","core"]"#, missed: true, moved: true)
        let coreMoved = psession("en6", -1, "Core finisher", minutes: 20, muscles: #"["core"]"#, missed: true, moved: true)
        let before = [pday(-2, [upperDone, tempo]), pday(-1, [core, lower]), pday(0, [upperB]), pday(1, []), pday(2, [upperA]), pday(3, rest: true, [])]
        let after = [pday(-2, [upperDone, tempo]), pday(-1, []), pday(0, [upperB]), pday(1, [lowerMoved]), pday(2, [upperA, coreMoved]), pday(3, rest: true, [])]
        let moves = #"[{"sessionId":"en3:\#(day(-1))","entryId":"en3","plannedFor":"\#(day(-1))","from":"\#(day(-1))","to":"\#(day(1))","merged":false},{"sessionId":"en6:\#(day(-1))","entryId":"en6","plannedFor":"\#(day(-1))","from":"\#(day(-1))","to":"\#(day(2))","merged":true}]"#
        let drops = #"[{"sessionId":"en7:\#(day(-2))","entryId":"en7","plannedFor":"\#(day(-2))","reason":"muscle_overlap"}]"#
        return #"{"today":"\#(day(0))","from":"\#(day(0))","to":"\#(day(3))","before":[\#(before.joined(separator: ","))],"after":[\#(after.joined(separator: ","))],"moves":\#(moves),"drops":\#(drops),"goal":{"target":5,"plannedAfter":5,"doneSoFar":1},"warnings":["sessions_dropped"]}"#
    }

    /// After applying: nothing left to move.
    static var settled: String {
        let days = (0...3).map { pday($0, rest: $0 == 3, []) }.joined(separator: ",")
        return #"{"applied":2,"proposal":{"today":"\#(day(0))","from":"\#(day(0))","to":"\#(day(3))","before":[\#(days)],"after":[\#(days)],"moves":[],"drops":[],"goal":{"target":5,"plannedAfter":5,"doneSoFar":1},"warnings":["nothing_missed"]}}"#
    }

    static func routes() -> [String: String] {
        var detail: [String: String] = [:]
        for json in exercises {
            if let start = json.range(of: "\"id\":\""), let end = json[start.upperBound...].firstIndex(of: "\"") {
                detail["GET /api/exercises/\(json[start.upperBound..<end])"] = json
            }
        }
        return detail.merging(base()) { _, b in b }
    }

    static func base() -> [String: String] {
        [
            "GET /api/workouts/w-demo": started,
            "GET /api/workouts/w-demo/summary": recap,
            "GET /api/dashboard": dashboard,
            "GET /api/workouts/active": "null",
            "GET /api/workouts/": summaries,
            "GET /api/workouts/w1": workout,
            "GET /api/workouts/w1/summary": recap,
            "GET /api/workouts/w1/comparison": comparison,
            "GET /api/workouts/w-demo/context": "[]",
            "POST /api/workouts/": started,
            "GET /api/templates/": "[\(upperA),\(lowerA),\(arms)]",
            "GET /api/templates/t-upper-a": upperA,
            "GET /api/templates/t-lower-a": lowerA,
            "GET /api/programs/": programs,
            "POST /api/programs/": #"{"count":2,"folder":"Starter Strength"}"#,
            "GET /api/prs/": prs,
            "GET /api/strength/analytics/overview": overview,
            "GET /api/strength/analytics/weekly-volume": weeklyVolume,
            "GET /api/users/me/training-preferences": #"{"progressionIncrementKg":2.5,"progressionSuggestions":true,"askReadiness":false}"#,
            // The list is asked for with a query; the path then arrives without its last slash.
            "GET /api/exercises": "[\(exercises.joined(separator: ","))]",
            "GET /api/exercises/": "[\(exercises.joined(separator: ","))]",
            "GET /api/exercises/recent": "[\(exercises.prefix(4).joined(separator: ","))]",
            "GET /api/exercises/previous": "{}",
            "GET /api/exercises/e-bench": exercises[0],
            "GET /api/exercises/e-bench/history": history,
            "GET /api/exercises/e-bench/progress": progress,
            "GET /api/exercises/e-bench/rep-records": #"[{"reps":1,"weightKg":92.5,"achievedAt":"\#(at(-30, hour: 18))"},{"reps":5,"weightKg":85,"achievedAt":"\#(at(-16, hour: 18))"},{"reps":8,"weightKg":80,"achievedAt":"\#(at(-2, hour: 18))"}]"#,
            "GET /api/exercises/e-bench/recommendation": #"{"available":true,"recommendation":{"suggestedWeightKg":82.5,"suggestedReps":6,"rationale":"All sets reached 8 reps.","action":"increase_weight"}}"#,
            "POST /api/exercises/": exercise("e-new", "Cable Fly", "Chest", "Cable"),
            "GET /api/training/calendar": calendar,
            "GET /api/training/schedules": "[\(schedule)]",
            "GET /api/training/schedules/s1": schedule,
            "PUT /api/training/schedules/": schedule,
            "POST /api/training/schedules": schedule,
            "POST /api/training/import": importResult,
            "GET /api/training/reschedule": proposal,
            "POST /api/training/missed": proposal,
            "POST /api/training/reschedule/apply": settled,
            "POST /api/training/reschedule/dismiss": "{}",        ]
    }
}
