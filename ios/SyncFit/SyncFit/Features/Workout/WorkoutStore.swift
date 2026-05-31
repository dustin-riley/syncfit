import Foundation
import Combine
import Observation

/// Owns the live-workout draft lifecycle: create (from plan / empty), debounced
/// autosave, discard, submit, and the exercise-name picker source. `WorkoutDraft`
/// stays an `ObservableObject`, so its autosave rides Combine's `objectWillChange`.
@MainActor
@Observable
final class WorkoutStore {
    /// Result of `submitWorkout()`. `.unauthorized` is distinct from `.failed` so the
    /// UI can tell the user their device was unpaired (re-pair, then resume).
    enum SubmitOutcome {
        case success(WorkoutSummary)
        case unauthorized
        case failed
    }

    private(set) var activeDraft: WorkoutDraft?

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let draftStore: WorkoutDraftStore
    @ObservationIgnored private let planProvider: () -> PlanWeek?
    @ObservationIgnored private let tokenProvider: () -> String?
    @ObservationIgnored private var draftSaveCancellable: AnyCancellable?

    init(backend: Backend,
         draftStore: WorkoutDraftStore = WorkoutDraftStore(),
         planProvider: @escaping () -> PlanWeek?,
         tokenProvider: @escaping () -> String?) {
        self.backend = backend
        self.draftStore = draftStore
        self.planProvider = planProvider
        self.tokenProvider = tokenProvider
        if let restored = draftStore.load() {
            activeDraft = restored
            observeDraft(restored)
        }
    }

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

    func submitWorkout() async -> SubmitOutcome {
        guard let draft = activeDraft, tokenProvider() != nil else { return .failed }
        do {
            let resp = try await backend.submitLog(draft.toLog())
            let summary = WorkoutSummary(draft: draft, response: resp)
            draftSaveCancellable = nil
            draftStore.clear()
            activeDraft = nil
            return .success(summary)
        } catch APIClientError.unauthorized {
            // Token clearing is centralized in AuthedAPI.onUnauthorized — this path
            // only redirects to pairing when WorkoutStore is wired with AuthedAPI as
            // its Backend (the composition root). The draft is kept so the user can
            // resume + resubmit after re-pairing.
            return .unauthorized
        } catch {
            return .failed // draft kept; caller surfaces the error
        }
    }

    /// Picker source: the user's logged-exercise names, with an offline fallback to
    /// current plan + draft names. Free-text add covers the rest.
    func loadExerciseNames() async -> [String] {
        var fallback = Set<String>()
        if let d = activeDraft { d.exercises.forEach { fallback.insert($0.name) } }
        if let w = planProvider() { w.days.forEach { $0.exercises.forEach { fallback.insert($0.name) } } }
        let fallbackList = fallback.sorted()
        guard tokenProvider() != nil else { return fallbackList }
        do {
            let names = try await backend.listExercises()
            return names.isEmpty ? fallbackList : names
        } catch {
            return fallbackList
        }
    }

    private func observeDraft(_ draft: WorkoutDraft) {
        // Debounced autosave: mutations hit @Published state instantly; disk writes
        // coalesce ~0.5s behind. Forced saves on minimize/background cover the trailing edge.
        draftSaveCancellable = draft.objectWillChange
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self, weak draft] in
                guard let self, let draft else { return }
                self.draftStore.save(draft)
            }
    }
}
