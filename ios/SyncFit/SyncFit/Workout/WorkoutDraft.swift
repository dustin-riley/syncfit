// ios/SyncFit/SyncFit/Workout/WorkoutDraft.swift
//
// The live-session model for the Live Workout feature. This is the
// consumer-owned counterpart to the design system's recipes — the DS
// owns DRStepper/DRSheet/DRButton; this owns the data + persistence.
//
// Three layers:
//   1. WorkoutDraft        — an ObservableObject the live UI binds to
//   2. WorkoutDraftStore   — disk persistence (mirrors PlanCache)
//   3. WorkoutLog          — the Codable shape submitted to the server
//
// STARTER FILE — drop into the SyncFit target. Behaviour matches the
// reference prototype (Live Workout.html). Wiring points are marked
// `// TODO(consumer)`.

import Foundation
import Combine

// MARK: - Live draft (mutable, observable)

final class WorkoutDraft: ObservableObject, Identifiable {
    let id: UUID
    let startedAt: Date
    /// nil = empty / off-plan session; otherwise the plan day it came from.
    let planDayOfWeek: Int?

    @Published var title: String
    @Published var modality: String          // "strength" / "endurance" / "" for empty
    @Published var exercises: [DraftExercise]

    init(id: UUID = UUID(),
         startedAt: Date = Date(),
         planDayOfWeek: Int?,
         title: String,
         modality: String,
         exercises: [DraftExercise]) {
        self.id = id
        self.startedAt = startedAt
        self.planDayOfWeek = planDayOfWeek
        self.title = title
        self.modality = modality
        self.exercises = exercises
    }

    // MARK: derived

    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    var completedSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.done).count } }
    /// Finish is enabled once at least one set is ticked.
    var canFinish: Bool { completedSets > 0 }

    // MARK: mutation (the live UI calls these)

    func addSet(to exerciseID: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        // Clone the last set's prescription, mark it not-done.
        let last = exercises[i].sets.last
        exercises[i].sets.append(
            DraftSet(weight: last?.weight ?? 45, reps: last?.reps ?? 8, done: false)
        )
    }

    func removeLastSet(from exerciseID: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        if exercises[i].sets.count > 1 { exercises[i].sets.removeLast() }
    }

    func removeExercise(_ exerciseID: UUID) {
        exercises.removeAll { $0.id == exerciseID }
    }

    func addExercise(name: String, category: String?) {
        exercises.append(
            DraftExercise(name: name, category: category, target: nil,
                          sets: [DraftSet(weight: 45, reps: 8, done: false)])
        )
    }

    /// Swap keeps the existing sets but re-points name/category and clears target.
    func swapExercise(_ exerciseID: UUID, toName name: String, category: String?) {
        guard let i = exercises.firstIndex(where: { $0.id == exerciseID }) else { return }
        exercises[i].name = name
        exercises[i].category = category
        exercises[i].target = nil
        for j in exercises[i].sets.indices { exercises[i].sets[j].done = false }
    }

    // MARK: factories

    /// Pre-fill from today's plan (the recommended start path).
    static func fromPlan(_ day: PlanDay) -> WorkoutDraft {
        WorkoutDraft(
            planDayOfWeek: day.dayOfWeek,
            title: day.title.isEmpty ? "Workout" : day.title,
            modality: day.modality,
            exercises: day.exercises.map { ex in
                DraftExercise(
                    name: ex.name,
                    category: nil,                     // muscle-group attribution: not yet
                    target: .init(sets: ex.targetSets, reps: ex.targetReps, weight: ex.targetWeight),
                    sets: (0..<max(1, ex.targetSets)).map { _ in
                        DraftSet(weight: ex.targetWeight, reps: ex.targetReps, done: false)
                    }
                )
            }
        )
    }

    /// Empty session — user adds lifts manually.
    static func empty() -> WorkoutDraft {
        WorkoutDraft(planDayOfWeek: nil, title: "Quick workout", modality: "", exercises: [])
    }

    // MARK: submit projection

    /// Project the draft into the wire shape. Only completed sets ship.
    func toLog(submittedAt: Date = Date()) -> WorkoutLog {
        WorkoutLog(
            planDayOfWeek: planDayOfWeek,
            title: title,
            startedAt: startedAt,
            submittedAt: submittedAt,
            exercises: exercises.compactMap { ex in
                let done = ex.sets.filter(\.done)
                guard !done.isEmpty else { return nil }
                return LoggedExercise(
                    name: ex.name,
                    category: ex.category,
                    sets: done.map { LoggedSet(weight: $0.weight, reps: $0.reps) }
                )
            }
        )
    }
}

// MARK: - Draft sub-models

struct DraftExercise: Identifiable, Equatable {
    let id: UUID
    var name: String
    var category: String?          // --cat-* key; nil until attribution ships
    var target: Target?            // nil = off-plan / freestyle
    var sets: [DraftSet]

    init(id: UUID = UUID(), name: String, category: String?, target: Target?, sets: [DraftSet]) {
        self.id = id; self.name = name; self.category = category
        self.target = target; self.sets = sets
    }

    struct Target: Equatable { let sets: Int; let reps: Int; let weight: Double }
}

struct DraftSet: Identifiable, Equatable {
    let id: UUID
    var weight: Double             // 0 == bodyweight
    var reps: Int
    var done: Bool

    init(id: UUID = UUID(), weight: Double, reps: Int, done: Bool) {
        self.id = id; self.weight = weight; self.reps = reps; self.done = done
    }
}

// MARK: - Persistence (mirrors PlanCache)

/// Survives backgrounding and cold start; cleared on submit OR discard.
/// Nothing syncs from here — submission is explicit (see APIClient.submitLog).
struct WorkoutDraftStore {
    private let store: UserDefaultsStore
    private let key = "workout.draft.json"

    init(store: UserDefaultsStore = UserDefaults.standard) { self.store = store }

    func load() -> WorkoutDraft? {
        guard let data = store.data(forKey: key) else { return nil }
        do {
            let dto = try JSONDecoder().decode(DraftDTO.self, from: data)
            return dto.toDraft()
        } catch {
            clear(); return nil
        }
    }

    func save(_ draft: WorkoutDraft) {
        do {
            let data = try JSONEncoder().encode(DraftDTO(draft))
            store.set(data, forKey: key)
        } catch { /* Codable shapes shouldn't fail to encode; no-op. */ }
    }

    func clear() { store.removeObject(forKey: key) }
}

/// A flat Codable DTO so the ObservableObject itself stays free of Codable
/// conformance (and its @Published wrappers). Same split PlanCache uses.
private struct DraftDTO: Codable {
    let id: UUID
    let startedAt: Date
    let planDayOfWeek: Int?
    let title: String
    let modality: String
    let exercises: [ExDTO]

    struct ExDTO: Codable {
        let id: UUID; let name: String; let category: String?
        let targetSets: Int?; let targetReps: Int?; let targetWeight: Double?
        let sets: [SetDTO]
    }
    struct SetDTO: Codable { let id: UUID; let weight: Double; let reps: Int; let done: Bool }

    init(_ d: WorkoutDraft) {
        id = d.id; startedAt = d.startedAt; planDayOfWeek = d.planDayOfWeek
        title = d.title; modality = d.modality
        exercises = d.exercises.map { ex in
            ExDTO(id: ex.id, name: ex.name, category: ex.category,
                  targetSets: ex.target?.sets, targetReps: ex.target?.reps,
                  targetWeight: ex.target?.weight,
                  sets: ex.sets.map { SetDTO(id: $0.id, weight: $0.weight, reps: $0.reps, done: $0.done) })
        }
    }

    func toDraft() -> WorkoutDraft {
        WorkoutDraft(
            id: id, startedAt: startedAt, planDayOfWeek: planDayOfWeek,
            title: title, modality: modality,
            exercises: exercises.map { ex in
                let target: DraftExercise.Target? = {
                    guard let s = ex.targetSets, let r = ex.targetReps, let w = ex.targetWeight
                    else { return nil }
                    return .init(sets: s, reps: r, weight: w)
                }()
                return DraftExercise(
                    id: ex.id, name: ex.name, category: ex.category, target: target,
                    sets: ex.sets.map { DraftSet(id: $0.id, weight: $0.weight, reps: $0.reps, done: $0.done) }
                )
            }
        )
    }
}

// MARK: - Wire shape (submit)

struct WorkoutLog: Codable, Equatable, Sendable {
    let planDayOfWeek: Int?
    let title: String
    let startedAt: Date
    let submittedAt: Date
    let exercises: [LoggedExercise]
}

struct LoggedExercise: Codable, Equatable, Sendable {
    let name: String
    let category: String?
    let sets: [LoggedSet]
}

struct LoggedSet: Codable, Equatable, Sendable {
    let weight: Double             // 0 == bodyweight
    let reps: Int
}

/// Server's authoritative PR verdict, returned in the 201. The client's gold
/// highlight is optimistic and reconciles against this.
struct WorkoutLogResponse: Codable, Equatable, Sendable {
    let id: String
    let prs: [PRResult]

    struct PRResult: Codable, Equatable, Sendable {
        let exerciseName: String
        let weight: Double
        let reps: Int
        let deltaLb: Double
    }
}
