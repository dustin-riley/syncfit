// ios/SyncFit/SyncFit/AppSession.swift
import Foundation
import SwiftUI
import Combine

// Owns the user-visible state for the app: HealthKit auth status,
// device token presence, last-synced timestamp, and the weekly plan.
// Wires the views to the underlying clients.
@MainActor
final class AppSession: ObservableObject {
    @Published private(set) var healthAuthorized: Bool = false
    @Published private(set) var deviceToken: String?
    @Published private(set) var lastSyncedAt: Date?

    @Published private(set) var planWeek: PlanWeek?
    @Published private(set) var planFetchedAt: Date?
    @Published private(set) var planFetchStatus: PlanFetchStatus = .idle
    @Published private(set) var activeDraft: WorkoutDraft?

    enum PlanFetchStatus: Equatable {
        case idle
        case loading
        case ok
        case stale(reason: String)
        case failed(reason: String)
    }

    /// Result of `submitWorkout()`. `.unauthorized` is distinct from `.failed`
    /// so the UI can tell the user their device was unpaired (re-pair, then
    /// resume) rather than blaming the network.
    enum SubmitOutcome {
        case success(WorkoutSummary)
        case unauthorized
        case failed
    }

    private let keychain = KeychainStore()
    private let planCache: PlanCache
    private let draftStore: WorkoutDraftStore
    private var draftSaveCancellable: AnyCancellable?
    private let health: HealthKitReading
    private let pairing: PairingClient
    private let appTz: TimeZone

    init(
        health: HealthKitReading = HKHealthKitClient(),
        pairing: PairingClient = PairingClient(baseURL: Config.apiBaseURL),
        planCache: PlanCache = PlanCache(),
        draftStore: WorkoutDraftStore = WorkoutDraftStore(),
        appTz: TimeZone = Config.appTimeZone
    ) {
        self.health = health
        self.pairing = pairing
        self.planCache = planCache
        self.draftStore = draftStore
        self.appTz = appTz
        self.deviceToken = keychain.load()
        self.lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
        // Synchronous cache load so the first paint of HomeView shows the
        // last-known plan with no flash.
        if let cached = planCache.load() {
            self.planWeek = cached.week
            self.planFetchedAt = cached.fetchedAt
        }
        if let restored = draftStore.load() {
            self.activeDraft = restored
            observeDraft(restored)
        }
    }

    func requestHealthAuthorization() async throws {
        healthAuthorized = try await health.requestAuthorization()
    }

    func pair(code: String, deviceName: String) async throws {
        let token = try await pairing.pair(code: code, deviceName: deviceName)
        try keychain.save(token: token)
        deviceToken = token
    }

    func unpair() {
        keychain.clear()
        deviceToken = nil
        planCache.clear()
        planWeek = nil
        planFetchedAt = nil
        planFetchStatus = .idle
    }

    func syncNow() async throws {
        guard let token = deviceToken else { return }
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        let coord = SyncCoordinator(health: health, api: api, appTz: appTz)
        do {
            try await coord.run()
            lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
        } catch APIClientError.unauthorized {
            keychain.clear()
            deviceToken = nil
            throw APIClientError.unauthorized
        }
    }

    // Fetches the latest plan. Non-throwing — all errors are folded into
    // planFetchStatus. The exception: 401 also clears deviceToken so
    // RootView bounces back to PairingView (matches syncNow behavior).
    func fetchPlan() async {
        guard let token = deviceToken else { return }
        planFetchStatus = .loading
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        do {
            let week = try await api.getPlanWeek()
            let at = Date()
            planWeek = week
            planFetchedAt = at
            planFetchStatus = .ok
            planCache.save(week, fetchedAt: at)
        } catch APIClientError.unauthorized {
            keychain.clear()
            planCache.clear()
            planWeek = nil
            planFetchedAt = nil
            planFetchStatus = .idle
            deviceToken = nil
        } catch {
            let reason = Self.reasonString(from: error)
            if planWeek != nil {
                planFetchStatus = .stale(reason: reason)
            } else {
                planFetchStatus = .failed(reason: reason)
            }
        }
    }

    private static func reasonString(from error: Error) -> String {
        switch error {
        case APIClientError.transport(let m): return "no connection (\(m))"
        case APIClientError.decoding(let m):  return "couldn't read response (\(m))"
        case APIClientError.server(let code): return "server \(code)"
        case APIClientError.badRequest:        return "bad request"
        default: return String(describing: error)
        }
    }

    // MARK: - Live workout

    func startFromPlan(_ day: PlanDay) {
        let draft = WorkoutDraft.fromPlan(day)
        activeDraft = draft
        draftStore.save(draft)
        observeDraft(draft)
    }

    func startEmpty() {
        let draft = WorkoutDraft.empty()
        activeDraft = draft
        draftStore.save(draft)
        observeDraft(draft)
    }

    /// Force a save (called on minimize and on scenePhase → .background).
    func saveDraftNow() {
        if let d = activeDraft { draftStore.save(d) }
    }

    func discardDraft() {
        draftSaveCancellable = nil
        draftStore.clear()
        activeDraft = nil
    }

    /// Submit the live draft. On success clears the draft and returns the
    /// summary (built from the draft + the server's authoritative PRs). On
    /// failure KEEPS the draft so the user can retry, and reports why:
    /// `.unauthorized` means the device token was revoked — clearing it sends
    /// the user back to pairing (RootView gates on `deviceToken == nil`), and
    /// the kept draft becomes submittable again once they re-pair.
    func submitWorkout() async -> SubmitOutcome {
        guard let draft = activeDraft, let token = deviceToken else {
            return .failed
        }
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        do {
            let resp = try await api.submitLog(draft.toLog())
            let summary = WorkoutSummary(draft: draft, response: resp)
            draftSaveCancellable = nil
            draftStore.clear()
            activeDraft = nil
            return .success(summary)
        } catch APIClientError.unauthorized {
            keychain.clear()
            deviceToken = nil
            return .unauthorized // draft kept; user re-pairs then resumes
        } catch {
            return .failed // draft kept; caller surfaces the error
        }
    }

    /// Picker source: the user's logged-exercise names, with an offline
    /// fallback to current plan + draft names. Free-text add covers the rest.
    func loadExerciseNames() async -> [String] {
        var fallback = Set<String>()
        if let d = activeDraft { d.exercises.forEach { fallback.insert($0.name) } }
        if let w = planWeek { w.days.forEach { $0.exercises.forEach { fallback.insert($0.name) } } }
        let fallbackList = fallback.sorted()
        guard let token = deviceToken else { return fallbackList }
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        do {
            let names = try await api.listExercises()
            return names.isEmpty ? fallbackList : names
        } catch {
            return fallbackList
        }
    }

    private func observeDraft(_ draft: WorkoutDraft) {
        // Debounced autosave: set toggles / stepper holds mutate @Published
        // state instantly; disk writes are coalesced ~0.5s behind so they
        // never block the interaction. Forced saves on minimize/background
        // (saveDraftNow) cover the trailing edge.
        draftSaveCancellable = draft.objectWillChange
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self, weak draft] in
                guard let self, let draft else { return }
                self.draftStore.save(draft)
            }
    }
}
