import Foundation

/// Production `Backend`. Builds an `APIClient` per call from the current device
/// token, and centralizes 401 handling: any `.unauthorized` fires `onUnauthorized`
/// (the app wires this to `SessionStore.clearToken`) and is then rethrown so each
/// caller can still react locally. A missing token is treated as a 401.
final class AuthedAPI: Backend {
    private let baseURL: URL
    private let tokenProvider: () -> String?
    private let onUnauthorized: () -> Void
    private let session: URLSession

    init(baseURL: URL,
         tokenProvider: @escaping () -> String?,
         onUnauthorized: @escaping () -> Void,
         session: URLSession = .shared) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.onUnauthorized = onUnauthorized
        self.session = session
    }

    private func route<T>(_ op: (APIClient) async throws -> T) async throws -> T {
        guard let token = tokenProvider() else {
            onUnauthorized()
            throw APIClientError.unauthorized
        }
        let client = APIClient(baseURL: baseURL, token: token, session: session)
        do {
            return try await op(client)
        } catch APIClientError.unauthorized {
            onUnauthorized()
            throw APIClientError.unauthorized
        }
    }

    func getPlanWeek() async throws -> PlanWeek {
        try await route { try await $0.getPlanWeek() }
    }
    func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse {
        try await route { try await $0.submitLog(log) }
    }
    func listExercises() async throws -> [String] {
        try await route { try await $0.listExercises() }
    }
}
