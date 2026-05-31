import Foundation

/// The request/response endpoints the feature stores depend on. `APIClient`
/// implements all three already; `AuthedAPI` is the token-managing wrapper.
/// (Health upload stays on the concrete `APIClient` used by `SyncCoordinator`.)
protocol Backend {
    func getPlanWeek() async throws -> PlanWeek
    func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse
    func listExercises() async throws -> [String]
}

extension APIClient: Backend {}
