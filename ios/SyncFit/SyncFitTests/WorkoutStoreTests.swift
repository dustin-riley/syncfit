import XCTest
@testable import SyncFit

@MainActor
final class WorkoutStoreTests: XCTestCase {

    private final class InMemoryStore: UserDefaultsStore {
        var dataMap: [String: Data] = [:]
        var objMap: [String: Any] = [:]
        func data(forKey key: String) -> Data? { dataMap[key] }
        func object(forKey key: String) -> Any? { objMap[key] ?? dataMap[key] }
        func set(_ value: Any?, forKey key: String) {
            if let d = value as? Data { dataMap[key] = d }
            else if let v = value { objMap[key] = v }
            else { dataMap.removeValue(forKey: key); objMap.removeValue(forKey: key) }
        }
        func removeObject(forKey key: String) {
            dataMap.removeValue(forKey: key); objMap.removeValue(forKey: key)
        }
    }

    private final class FakeBackend: Backend {
        var submitResult: Result<WorkoutLogResponse, Error> = .success(WorkoutLogResponse(id: "x", prs: []))
        var exercises: [String] = []
        var exercisesError: Error?
        func getPlanWeek() async throws -> PlanWeek { PlanWeek(days: []) }
        func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse { try submitResult.get() }
        func listExercises() async throws -> [String] {
            if let e = exercisesError { throw e }
            return exercises
        }
    }

    private func make(backend: FakeBackend = FakeBackend(),
                      token: String? = "tok",
                      plan: PlanWeek? = nil) -> WorkoutStore {
        WorkoutStore(backend: backend,
                     draftStore: WorkoutDraftStore(store: InMemoryStore()),
                     planProvider: { plan },
                     tokenProvider: { token })
    }

    func testStartEmptyCreatesDraft() {
        let store = make()
        XCTAssertNil(store.activeDraft)
        store.startEmpty()
        XCTAssertNotNil(store.activeDraft)
        XCTAssertEqual(store.activeDraft?.exercises.count, 0)
    }

    func testSubmitSuccessClearsDraftAndReturnsSummary() async {
        let backend = FakeBackend()
        backend.submitResult = .success(WorkoutLogResponse(id: "w1", prs: []))
        let store = make(backend: backend)
        store.startEmpty()
        store.activeDraft?.addExercise(name: "Squat", category: nil)
        store.activeDraft?.exercises[0].sets[0].done = true
        let outcome = await store.submitWorkout()
        guard case .success = outcome else { return XCTFail("expected .success, got \(outcome)") }
        XCTAssertNil(store.activeDraft)
    }

    func testSubmitUnauthorizedKeepsDraft() async {
        let backend = FakeBackend()
        backend.submitResult = .failure(APIClientError.unauthorized)
        let store = make(backend: backend)
        store.startEmpty()
        store.activeDraft?.addExercise(name: "Squat", category: nil)
        store.activeDraft?.exercises[0].sets[0].done = true
        let outcome = await store.submitWorkout()
        guard case .unauthorized = outcome else { return XCTFail("expected .unauthorized, got \(outcome)") }
        XCTAssertNotNil(store.activeDraft, "draft kept so the user can re-pair and resubmit")
    }

    func testLoadExerciseNamesReturnsServerNames() async {
        let backend = FakeBackend()
        backend.exercises = ["Deadlift", "Press"]
        let store = make(backend: backend)
        let names = await store.loadExerciseNames()
        XCTAssertEqual(names, ["Deadlift", "Press"])
    }

    func testDiscardClearsDraftAndPersistence() {
        let mem = InMemoryStore()
        let store = WorkoutStore(backend: FakeBackend(),
                                 draftStore: WorkoutDraftStore(store: mem),
                                 planProvider: { nil },
                                 tokenProvider: { "tok" })
        store.startEmpty()
        XCTAssertNotNil(mem.data(forKey: "workout.draft.json"))
        store.discardDraft()
        XCTAssertNil(store.activeDraft)
        XCTAssertNil(mem.data(forKey: "workout.draft.json"))
    }

    func testLoadExerciseNamesFallsBackToPlanOnError() async {
        let backend = FakeBackend()
        backend.exercisesError = APIClientError.transport("offline")
        let plan = PlanWeek(days: [
            PlanDay(dayOfWeek: 1, title: "A", notes: "", modality: "strength",
                    exercises: [PlanExercise(id: "x", name: "Bench",
                                             targetSets: 3, targetReps: 5, targetWeight: 135)])
        ])
        let store = make(backend: backend, plan: plan)
        let names = await store.loadExerciseNames()
        XCTAssertEqual(names, ["Bench"])
    }
}
