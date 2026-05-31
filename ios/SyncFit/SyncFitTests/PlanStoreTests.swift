import XCTest
@testable import SyncFit

@MainActor
final class PlanStoreTests: XCTestCase {

    // In-memory UserDefaultsStore double (kept private per test file).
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

    // Configurable Backend double.
    private final class FakeBackend: Backend {
        var planResult: Result<PlanWeek, Error> = .success(PlanWeek(days: []))
        func getPlanWeek() async throws -> PlanWeek { try planResult.get() }
        func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse {
            WorkoutLogResponse(id: "x", prs: [])
        }
        func listExercises() async throws -> [String] { [] }
    }

    private func sampleWeek() -> PlanWeek {
        PlanWeek(days: [
            PlanDay(dayOfWeek: 1, title: "Heavy", notes: "", modality: "strength",
                    exercises: [PlanExercise(id: "x", name: "Squat",
                                             targetSets: 4, targetReps: 5, targetWeight: 245)])
        ])
    }

    func testFetchPlanSuccessSetsOkAndCaches() async {
        let backend = FakeBackend(); backend.planResult = .success(sampleWeek())
        let cache = PlanCache(store: InMemoryStore())
        let store = PlanStore(backend: backend, cache: cache, tokenProvider: { "tok" })
        await store.fetchPlan()
        XCTAssertEqual(store.planWeek, sampleWeek())
        XCTAssertEqual(store.planFetchStatus, .ok)
        XCTAssertNotNil(cache.load())
        XCTAssertNotNil(store.planFetchedAt)
    }

    func testFetchPlanSkippedWithoutToken() async {
        let store = PlanStore(backend: FakeBackend(),
                              cache: PlanCache(store: InMemoryStore()),
                              tokenProvider: { nil })
        await store.fetchPlan()
        XCTAssertNil(store.planWeek)
        XCTAssertEqual(store.planFetchStatus, .idle)
    }

    func testFetchPlanUnauthorizedClearsState() async {
        let backend = FakeBackend(); backend.planResult = .failure(APIClientError.unauthorized)
        let cache = PlanCache(store: InMemoryStore())
        cache.save(sampleWeek(), fetchedAt: Date())
        let store = PlanStore(backend: backend, cache: cache, tokenProvider: { "tok" })
        XCTAssertNotNil(store.planWeek) // loaded from cache in init
        await store.fetchPlan()
        XCTAssertNil(store.planWeek)
        XCTAssertEqual(store.planFetchStatus, .idle)
        XCTAssertNil(cache.load())
    }

    func testFetchPlanTransportErrorWithCacheGoesStale() async {
        let backend = FakeBackend()
        backend.planResult = .failure(APIClientError.transport("offline"))
        let cache = PlanCache(store: InMemoryStore())
        cache.save(sampleWeek(), fetchedAt: Date())
        let store = PlanStore(backend: backend, cache: cache, tokenProvider: { "tok" })
        await store.fetchPlan()
        XCTAssertEqual(store.planFetchStatus, .stale(reason: "no connection (offline)"))
    }

    func testFetchPlanTransportErrorWithoutCacheGoesFailed() async {
        let backend = FakeBackend()
        backend.planResult = .failure(APIClientError.transport("offline"))
        let store = PlanStore(backend: backend,
                              cache: PlanCache(store: InMemoryStore()),
                              tokenProvider: { "tok" })
        await store.fetchPlan()
        XCTAssertEqual(store.planFetchStatus, .failed(reason: "no connection (offline)"))
    }
}
