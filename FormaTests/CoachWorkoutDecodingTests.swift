import XCTest
@testable import Forma

/// What the server really sends for a coach workout must open, and its doses must read as what to do.
final class CoachWorkoutDecodingTests: XCTestCase {
    func testEstimateWithNumericImpactDecodes() throws {
        let json = #"{"minutes":31,"load":180.5,"impact":42.5,"contacts":38,"shots":0,"runKm":0}"#
        let e = try JSONDecoder().decode(WorkoutEstimate.self, from: Data(json.utf8))
        XCTAssertEqual(e.impact, 42.5)
        XCTAssertEqual(e.contacts, 38)
    }

    func testSetsOfContactsAreNotSetsOfZeroReps() throws {
        let dose = try JSONDecoder().decode(WorkoutDose.self, from: Data(#"{"sets":2,"contacts":15}"#.utf8))
        XCTAssertEqual(dose.kind, .contacts)
        XCTAssertTrue(dose.label.hasPrefix("2×15"))
        XCTAssertEqual(WorkoutDose(reps: 5, sets: 4).label, "4×5")
        XCTAssertEqual(WorkoutDose(timeS: 30, sets: 2).label, "2×0:30")
    }
}
