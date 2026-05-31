import XCTest
@testable import SyncFit

final class WorkoutDraftTests: XCTestCase {

    private func planDay() -> PlanDay {
        PlanDay(dayOfWeek: 3, title: "Heavy lifts", notes: "", modality: "strength",
            exercises: [
                PlanExercise(id: "1", name: "Back squat", targetSets: 3, targetReps: 5, targetWeight: 250),
            ])
    }

    func testFromPlanSeedsOneSetPerTargetSet() {
        let d = WorkoutDraft.fromPlan(planDay())
        XCTAssertEqual(d.title, "Heavy lifts")
        XCTAssertEqual(d.exercises.count, 1)
        XCTAssertEqual(d.exercises[0].sets.count, 3)
        XCTAssertEqual(d.exercises[0].sets.allSatisfy { $0.weight == 250 && $0.reps == 5 }, true)
        XCTAssertEqual(d.totalSets, 3)
        XCTAssertEqual(d.completedSets, 0)
        XCTAssertFalse(d.canFinish)
    }

    func testAddSetClonesLastSetValuesNotDone() {
        let d = WorkoutDraft.fromPlan(planDay())
        let exID = d.exercises[0].id
        d.exercises[0].sets[2].weight = 255
        d.addSet(to: exID)
        XCTAssertEqual(d.exercises[0].sets.count, 4)
        XCTAssertEqual(d.exercises[0].sets.last?.weight, 255)
        XCTAssertEqual(d.exercises[0].sets.last?.done, false)
    }

    func testRemoveLastSetFloorsAtOne() {
        let d = WorkoutDraft.fromPlan(planDay())
        let exID = d.exercises[0].id
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        XCTAssertEqual(d.exercises[0].sets.count, 1)
    }

    func testCompletedCountAndCanFinish() {
        let d = WorkoutDraft.fromPlan(planDay())
        d.exercises[0].sets[0].done = true
        XCTAssertEqual(d.completedSets, 1)
        XCTAssertTrue(d.canFinish)
    }

    func testToLogShipsOnlyCompletedSetsAndDropsEmptyLifts() {
        let d = WorkoutDraft.fromPlan(planDay())
        d.addExercise(name: "Bench", category: nil) // no sets completed
        d.exercises[0].sets[0].done = true
        d.exercises[0].sets[1].done = true
        let log = d.toLog()
        XCTAssertEqual(log.exercises.count, 1)               // empty Bench dropped
        XCTAssertEqual(log.exercises[0].name, "Back squat")
        XCTAssertEqual(log.exercises[0].sets.count, 2)       // only the two done sets
        XCTAssertEqual(log.planDayOfWeek, 3)
    }

    func testEmptyFactoryHasNoExercises() {
        let d = WorkoutDraft.empty()
        XCTAssertTrue(d.exercises.isEmpty)
        XCTAssertNil(d.planDayOfWeek)
    }
}
