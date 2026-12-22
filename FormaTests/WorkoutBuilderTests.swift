import XCTest
@testable import Forma

/// Building a routine and changing a live workout: search, order, undo, replace and starting numbers.
@MainActor
final class WorkoutBuilderTests: XCTestCase {
    private func exercise(_ id: String, _ name: String, aliases: [String] = [], tracking: String = "WeightReps") -> TrainExercise {
        TrainExercise(id: id, name: name, muscleGroup: "Chest", equipment: "Barbell", isUnilateral: false, notes: nil, isCustom: false,
                      tracking: tracking, category: "Strength", aliases: aliases)
    }

    private func set(_ id: String, _ n: Int, kg: Double = 0, reps: Int = 0, done: Bool = false, type: String = "Working") -> TrainWorkoutSet {
        TrainWorkoutSet(id: id, setNumber: n, type: type, reps: reps, weightKg: kg, rpe: nil, rir: nil, isCompleted: done, completedAt: nil, durationSeconds: nil)
    }

    private func entry(_ id: String, _ exerciseId: String, position: Int, sets: [TrainWorkoutSet], targetKg: Double? = nil) -> TrainWorkoutExercise {
        TrainWorkoutExercise(id: id, exerciseId: exerciseId, exerciseName: exerciseId, muscleGroup: "Chest", equipment: "Barbell", position: position,
                             supersetGroup: nil, restSeconds: 120, notes: "Seat 4", sets: sets, tracking: "WeightReps", targetRepsMin: 5, targetRepsMax: 8,
                             targetWeightKg: targetKg, targetDurationSeconds: nil, slotKey: "slot-\(id)")
    }

    private var workoutId = ""
    private var session: TrainActiveSession!

    override func setUp() async throws {
        workoutId = clientId()
        session = TrainActiveSession()
        session.adopt(TrainWorkout(id: workoutId, templateId: nil, name: "Push", startedAt: TrainDates.iso(Date()), completedAt: nil, notes: nil, exercises: [
            entry("a", "bench", position: 0, sets: [set("a1", 1, kg: 100, reps: 5, done: true), set("a2", 2), set("a3", 3)], targetKg: 100),
            entry("b", "row", position: 1, sets: [set("b1", 1)]),
            entry("c", "curl", position: 2, sets: [set("c1", 1)]),
        ], readiness: nil))
    }

    override func tearDown() async throws {
        TrainOutbox.shared.purge(workoutId: workoutId)
        Toaster.shared.performUndo()
        TrainOutbox.shared.purge(workoutId: workoutId)
        // Nothing of the test workout stays on the simulator: the UI tests run after this one.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        for file in ["forma-train-active.json", "forma-train-outbox.json"] {
            if let url = support?.appendingPathComponent(file) { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// The order the server ends up with, from the requests waiting to be sent.
    private func sentPositions() -> [String: Int] {
        var out: [String: Int] = ["a": 0, "b": 1, "c": 2]
        for r in TrainOutbox.shared.items where r.workoutId == workoutId && r.path.contains("/exercises") {
            let json = (r.body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            if r.method == "DELETE", let id = r.path.split(separator: "/").last { out[String(id)] = nil }
            if r.method == "PUT", let id = r.path.split(separator: "/").last { out[String(id)] = json["position"] as? Int }
            if r.method == "POST", let id = json["id"] as? String { out[id] = json["position"] as? Int }
        }
        return out
    }

    private func order() -> [String] { session.workout?.exercises.map(\.id) ?? [] }

    // MARK: Search

    func testSearchFindsHebrewNamesAndAnyWordOrder() {
        let list = [exercise("1", "Barbell Bench Press", aliases: ["לחיצת חזה"]), exercise("2", "Dumbbell Bench Press", aliases: ["לחיצת חזה עם משקולות"]),
                    exercise("3", "Pull-Up", aliases: ["מתח", "צ׳ין אפ"]), exercise("4", "Hack Squat"), exercise("5", "Barbell Back Squat", aliases: ["Squat"])]
        func names(_ q: String) -> [String] { TrainExerciseSearch.search(list, q).map(\.name) }
        XCTAssertEqual(names("לחיצת חזה"), ["Barbell Bench Press", "Dumbbell Bench Press"])
        XCTAssertEqual(names("press dumbbell"), ["Dumbbell Bench Press"])
        XCTAssertEqual(names("pull up"), ["Pull-Up"])
        XCTAssertEqual(names("צ'ין"), ["Pull-Up"])
        XCTAssertEqual(names("squat").first, "Barbell Back Squat")
        XCTAssertEqual(names("  ").count, list.count)
        XCTAssertTrue(names("זזז").isEmpty)
    }

    // MARK: Live workout

    func testOrderStaysTheSameOnTheServerAfterRemovingAndMoving() {
        session.removeExercise(entryId: "a")
        session.moveExercise(entryId: "b", by: 1)
        XCTAssertEqual(order(), ["c", "b"])
        XCTAssertEqual(sentPositions(), ["c": 0, "b": 1])
    }

    func testUndoPutsARemovedExerciseBackWithItsSetsAndTargets() throws {
        session.removeExercise(entryId: "a")
        XCTAssertNotNil(Toaster.shared.undo)
        Toaster.shared.performUndo()
        XCTAssertEqual(order(), ["a", "b", "c"])
        XCTAssertEqual(session.workout?.exercises.first?.sets.first?.isCompleted, true)
        XCTAssertEqual(sentPositions(), ["a": 0, "b": 1, "c": 2])
        let post = try XCTUnwrap(TrainOutbox.shared.items.last { $0.workoutId == workoutId && $0.method == "POST" }?.body)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: post) as? [String: Any])
        XCTAssertEqual(body["slotKey"] as? String, "slot-a")
        XCTAssertEqual(body["targetWeightKg"] as? Double, 100)
        XCTAssertEqual(body["notes"] as? String, "Seat 4")
    }

    func testReplacingDropsTheOldWeightAndUndoBringsItBack() {
        session.replaceExercise(entryId: "a", with: exercise("raise", "Lateral Raise"))
        let replaced = session.entry("a")
        XCTAssertEqual(replaced?.exerciseName, "Lateral Raise")
        XCTAssertNil(replaced?.targetWeightKg)
        XCTAssertEqual(replaced?.doneCount, 0)
        // Nothing left that ticking an empty set could log from the old exercise.
        XCTAssertEqual(replaced?.sets.map(\.weightKg), [0, 0, 0])
        if let replaced { XCTAssertTrue(session.previousSets(for: replaced).isEmpty) }
        Toaster.shared.performUndo()
        XCTAssertEqual(session.entry("a")?.exerciseId, "bench")
        XCTAssertEqual(session.entry("a")?.sets.first?.weightKg, 100)
    }

    func testUndoPutsADeletedSetBackInItsPlace() {
        session.removeSet(entryId: "a", setId: "a1")
        XCTAssertEqual(session.entry("a")?.sets.map(\.id), ["a2", "a3"])
        Toaster.shared.performUndo()
        XCTAssertEqual(session.entry("a")?.sets.map(\.id), ["a1", "a2", "a3"])
        XCTAssertEqual(session.entry("a")?.sets.map(\.setNumber), [1, 2, 3])
    }

    // MARK: Routine editor

    func testAnAddedExerciseStartsFromTheLastWorkout() {
        let item = TrainEditorItem(exercise("bench", "Bench")).applying(lastSession: [
            set("w", 1, kg: 40, reps: 10, done: true, type: "Warmup"), set("1", 2, kg: 80, reps: 8, done: true), set("2", 3, kg: 82.5, reps: 6, done: true)])
        XCTAssertEqual([item.targetSets, item.targetRepsMin, item.targetRepsMax], [2, 6, 8])
        XCTAssertEqual(item.targetWeightKg, 82.5)
    }

    func testReplacingARoutineExerciseKeepsItsPlaceButNotItsWeight() {
        var item = TrainEditorItem(exercise("bench", "Bench"))
        item.targetSets = 5
        item.restSeconds = 180
        item.targetWeightKg = 100
        item.slotKey = "slot"
        let next = item.replaced(with: exercise("raise", "Lateral Raise"))
        XCTAssertEqual(next.id, item.id)
        XCTAssertEqual([next.targetSets, next.restSeconds], [5, 180])
        XCTAssertNil(next.targetWeightKg)
        XCTAssertNil(next.slotKey)
    }

    func testDecimalWeightsParseWithACommaOrAPoint() {
        XCTAssertEqual(TrainFormat.parse("62,5"), 62.5)
        XCTAssertEqual(TrainFormat.parse("62."), 62)
        XCTAssertEqual(TrainNumberField.raw(62.5), "62.5")
    }
}
