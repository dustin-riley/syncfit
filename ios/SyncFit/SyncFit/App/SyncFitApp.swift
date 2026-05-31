import SwiftUI

@main
struct SyncFitApp: App {
    @State private var session: SessionStore
    @State private var plan: PlanStore
    @State private var workout: WorkoutStore

    init() {
        let session = SessionStore()
        let backend = AuthedAPI(
            baseURL: Config.apiBaseURL,
            tokenProvider: { [weak session] in session?.deviceToken },
            onUnauthorized: { [weak session] in session?.clearToken() }
        )
        let plan = PlanStore(
            backend: backend,
            tokenProvider: { [weak session] in session?.deviceToken }
        )
        let workout = WorkoutStore(
            backend: backend,
            planProvider: { [weak plan] in plan?.planWeek },
            tokenProvider: { [weak session] in session?.deviceToken }
        )
        _session = State(initialValue: session)
        _plan = State(initialValue: plan)
        _workout = State(initialValue: workout)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(plan)
                .environment(workout)
                .task {
                    // Refresh HealthKit authorization on every scene launch.
                    // requestAuthorization is idempotent — Apple shows the system
                    // prompt only the first time; later calls just update the flag.
                    try? await session.requestHealthAuthorization()
                }
        }
    }
}
