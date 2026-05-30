import XCTest
@testable import SyncFit

final class WorkoutDraftStoreTests: XCTestCase {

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

    private func sampleDraft() -> WorkoutDraft {
        let d = WorkoutDraft.empty()
        d.title = "Quick workout"
        d.addExercise(name: "Back squat", category: nil)
        d.exercises[0].sets[0].weight = 250
        d.exercises[0].sets[0].reps = 5
        d.exercises[0].sets[0].done = true
        return d
    }

    func testSaveLoadRoundTrip() {
        let store = InMemoryStore()
        let s = WorkoutDraftStore(store: store)
        let d = sampleDraft()
        s.save(d)
        let loaded = s.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.title, "Quick workout")
        XCTAssertEqual(loaded?.exercises.count, 1)
        XCTAssertEqual(loaded?.exercises[0].name, "Back squat")
        XCTAssertEqual(loaded?.exercises[0].sets[0].weight, 250)
        XCTAssertEqual(loaded?.exercises[0].sets[0].done, true)
        XCTAssertEqual(loaded?.completedSets, 1)
    }

    func testLoadReturnsNilWhenEmpty() {
        XCTAssertNil(WorkoutDraftStore(store: InMemoryStore()).load())
    }

    func testLoadClearsOnCorruptData() {
        let store = InMemoryStore()
        store.dataMap["workout.draft.json"] = Data("not json".utf8)
        let s = WorkoutDraftStore(store: store)
        XCTAssertNil(s.load())
        XCTAssertNil(store.dataMap["workout.draft.json"])
    }

    func testClearRemovesDraft() {
        let store = InMemoryStore()
        let s = WorkoutDraftStore(store: store)
        s.save(sampleDraft())
        s.clear()
        XCTAssertNil(store.dataMap["workout.draft.json"])
    }
}
