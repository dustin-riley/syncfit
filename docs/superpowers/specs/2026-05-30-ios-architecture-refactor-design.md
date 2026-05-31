# iOS architecture refactor — design

**Date:** 2026-05-30
**Status:** Approved (brainstorming complete; ready for implementation plan)
**Scope:** `ios/SyncFit/` only. No backend, web, or wire-format changes.

## Problem

The iOS companion works and ships on TestFlight, but its structure has drifted:

1. **Mixed taxonomy.** Folders mix *layer*-based grouping (`Components/`, `Models/`,
   `Net/`, `Views/`) with *feature*-based grouping (`Health/`, `Plan/`, `Workout/`,
   `Coordinator/`). `Views/` is half-flat (`HomeView`, `RootView`, `PairingView`,
   `PermissionView` loose at the top) and half-nested (`Views/Home/`, `Views/Workout/`).
   There is no single organizing principle, so the tree is hard to navigate.
2. **`Models/` is a misleading label.** It holds `PlanWeek`, `PairResponse`,
   `HealthMetricUpload`, but other model types live beside their features
   (`WorkoutLog`/`LoggedExercise` inside `Workout/WorkoutDraft.swift`, `HealthSample`
   in `Health/`, `ResolvedDay`/`ResolvedWeek` in `Plan/PlanResolver.swift`,
   `WorkoutSummary` inside its view). The folder catches a few types, not all.
3. **The vendored design system isn't fenced off.** `Components/DR*.swift` + `Tokens.swift`
   are the iOS port of the Dustin Riley design system. On web these are quarantined at
   `src/styles/design/`; on iOS they sit loose among app code, and `Tokens.swift` is at
   the target root rather than with the components that consume it. The DR* file headers
   even reference a stale `../tokens/Tokens.swift` path that doesn't exist in this layout.
4. **`AppSession` is a god object (214 lines).** It is the app's single `ObservableObject`
   and owns health-auth, the device token, pairing, plan fetch + cache, the live-workout
   draft lifecycle, exercise loading, and sync. It hand-builds
   `APIClient(baseURL: Config.apiBaseURL, token: token)` inline in four separate methods,
   each re-implementing 401 handling.

The long *view* files (`LiveWorkoutView` 411, `WorkoutSummaryView` 274) are **not** the
problem: they are dense because the UI is dense, and they are already decomposed into
focused private subviews (`ExerciseBlock`, `SetRow`, `Burst`, `FlowChips`). They are left
as-is by this refactor.

## Goals

- A single, consistent, growth-ready folder taxonomy.
- The vendored design system fenced behind a clear boundary, mirroring the web
  `src/styles/design/` separation.
- `AppSession` broken into focused, individually testable feature stores.
- A shared authenticated-API layer that removes the four duplicated `APIClient`
  constructions and centralizes 401 handling.
- Modern SwiftUI state idiom for app state (`@Observable` + environment injection),
  matching the iOS 17 deployment target.

## Non-goals

- No behavior change. The TestFlight build behaves identically.
- No change to wire formats, `APIClient` HTTP behavior, or persistence keys.
- No change to DR* component *internals* (only relocation + fixing stale path comments).
- No rewrite of the long view files.
- No Swift Package extraction (overkill for a single app/target).

## Decisions (from brainstorming)

- **Appetite:** full architecture pass, growth-ready.
- **Structure:** feature-first (Approach A below).
- **Design system:** fenced into its own folder and allowed light tidying (it is the
  author's own design system); not extracted to SPM.
- **State pattern:** `@Observable` feature stores injected via the environment.

## Target structure (Approach A — feature-first)

```
SyncFit/
  App/            SyncFitApp, RootView, Config
  DesignSystem/   Tokens + DR* (the vendored boundary)
  Core/           Net (APIClient + AuthedAPI), Keychain, Persistence (UserDefaultsStore)
  Features/
    Pairing/      PairingView, PairingClient, PairResponse
    Home/         HomeView, WeekStrip, PlanDetailCard, ResumeBar
    Plan/         PlanWeek, PlanResolver, PlanCache, PlanStore
    Workout/      WorkoutDraft, LiveWorkoutView, WorkoutSummaryView, ExercisePicker, WorkoutStore
    HealthSync/   PermissionView, HealthKitClient/Reading, MetricPicker, SyncCoordinator, HealthMetricUpload, SessionStore
```

Each feature folder co-locates its views, its store, and its feature-local models.
`Core/` is shared infrastructure every feature draws on. `DesignSystem/` is the
quarantined design system. Folder names `Core`/`Features` are conventional; cosmetic
and may be renamed (`Shared`/top-level features) without affecting the design.

`SessionStore` owns the device token *and* the HealthKit auth state and lives in
`HealthSync/`. `PermissionView` (the HealthKit authorization gate) lives there too,
beside the store it reads. `PairingView` and its `PairingClient` stay in `Pairing/`.
`SessionStore` is genuinely cross-cutting — `RootView` and both gate screens consume it —
which is why it is injected app-wide via the environment rather than scoped to one feature.

The current `Coordinator/` and `Models/` folders disappear: `SyncCoordinator` moves to
`HealthSync/`, and each model moves beside the feature that owns it.

## Store decomposition

`AppSession`'s six concerns split into three `@Observable` stores:

| Store | State | Methods | Location |
|---|---|---|---|
| **SessionStore** | `deviceToken`, `healthAuthorized`, `lastSyncedAt` | `pair`, `unpair`, `requestHealthAuthorization`, `syncNow`, `clearToken` | `Features/HealthSync/` |
| **PlanStore** | `planWeek`, `planFetchedAt`, `planFetchStatus` | `fetchPlan`, `clearForSignOut` (+ `PlanCache`) | `Features/Plan/` |
| **WorkoutStore** | `activeDraft` | `startFromPlan`, `startEmpty`, `submit`, `discard`, `saveDraftNow`, `loadExerciseNames` | `Features/Workout/` |

`SessionStore` is the device token's single owner — the only type that mints or clears it.

### Shared auth layer

A `Backend` protocol in `Core/Net/` declares the three request/response endpoints the
feature stores call (`getPlanWeek`, `submitLog`, `listExercises`); `APIClient` already
implements all three, so it conforms with an empty `extension APIClient: Backend {}`.
`AuthedAPI` is the production conformer that wraps `APIClient`, removing the duplicated
inline client constructions in `fetchPlan` / `submitWorkout` / `loadExerciseNames`:

```swift
final class AuthedAPI {
    init(baseURL: URL,
         tokenProvider: @escaping () -> String?,   // reads SessionStore.deviceToken
         onUnauthorized: @escaping () -> Void)      // app-level token-expiry handler
    // typed endpoints: getPlanWeek(), submitLog(_:), listExercises(), uploadHealth(_:)
    // builds the client, injects the token, routes any 401 to onUnauthorized
}
```

Each store receives `Backend` by injection and calls `backend.getPlanWeek()` directly — no
token plumbing, no per-call client construction. `WorkoutStore.loadExerciseNames` needs
the current plan as an offline fallback, so it also takes a small
`planProvider: () -> PlanWeek?` closure rather than a hard dependency on `PlanStore`. Each
store also takes a `tokenProvider: () -> String?` closure (reading `SessionStore.deviceToken`)
to preserve the existing "skip the call when there is no token" guards.

`SessionStore.syncNow` is the one path that keeps building an `APIClient` inline: it feeds
`SyncCoordinator`, whose contract is concrete, and sourcing it from the token owner here
avoids a composition-root retain cycle (`AuthedAPI` already depends on `SessionStore`).
`SyncCoordinator` and its tests are left untouched.

### 401 handling

`AuthedAPI.onUnauthorized` is a single closure wired by `SyncFitApp` (the composition
root): `{ session.clearToken() }`. The token's owner is the only thing that must react to
a 401 — clearing it flips `RootView` to `PairingView`. `AuthedAPI` fires `onUnauthorized`
**and** rethrows `APIClientError.unauthorized`, so each store still distinguishes the case
locally: `PlanStore.fetchPlan` clears its own plan state, and `WorkoutStore.submitWorkout`
keeps the draft and returns `.unauthorized`. No store reaches into another. (This is
simpler than a cross-store fan-out and preserves net behavior; the only benign change is
that a 401 during `loadExerciseNames` now also clears the token, consistent with every
other endpoint, instead of being silently swallowed.)

### `WorkoutDraft` stays on `ObservableObject` (deliberate)

`WorkoutDraft`'s debounced autosave rides `draft.objectWillChange.debounce(…)`, and
`@Observable` has no `objectWillChange`. The draft is a feature-local *mutable document*,
not app state, so it stays an `ObservableObject`: this preserves the clean Combine autosave
and the view's `$draft.exercises` bindings. Only the three app-state stores become
`@Observable`. Mixing the two paradigms this way is intentional, not a half-migration.
Because the draft keeps its `ObservableObject` conformance, `LiveWorkoutView` keeps
`@ObservedObject var draft` unchanged (`@Bindable` is for `@Observable` types only). The
draft's view bindings are untouched by this refactor.

## Data flow & injection

`SyncFitApp` becomes the composition root: it builds `AuthedAPI` and the three stores,
wires the `onTokenExpired` closure, and injects the stores with `.environment(...)`. Views
read them with `@Environment(SessionStore.self)` (the `@Observable` equivalent of today's
`@EnvironmentObject`). `RootView` keeps its routing job: `PermissionView` when
`!healthAuthorized`, `PairingView` when `deviceToken == nil`, else `HomeView`.

View-side property-wrapper migration is mechanical:
- `@EnvironmentObject var session: AppSession` → `@Environment(SessionStore.self) private var session` (and the corresponding `PlanStore`/`WorkoutStore`)
- `@StateObject private var session = AppSession()` in `SyncFitApp` → `@State` store instances built in `init()`, injected with `.environment(...)`
- `LiveWorkoutView`'s `@ObservedObject var draft` is **unchanged** (the draft stays an `ObservableObject`)

## Error handling

Semantics unchanged. `PlanFetchStatus` and the `reasonString(from:)` helper move with
`PlanStore`. `APIClientError` stays in `Core/Net`. The only structural change is that
401 → token-clear is the single `onTokenExpired` chokepoint instead of being
re-implemented per method.

## Testing

- **The reorg is import-safe.** SyncFit is a single Swift module; tests do
  `@testable import SyncFit` and reference types by name, so moving files between folders
  touches no `import`. The existing 13 test files keep passing untouched.
- **Net-new coverage.** `SessionStore` / `PlanStore` / `WorkoutStore` become small and
  injectable (`AuthedAPI` + caches are constructor parameters), making them unit-testable
  in a way the monolithic `AppSession` never was. The implementation plan adds focused
  tests for each.

## Build mechanics

`project.yml` uses `- path: SyncFit` with `createIntermediateGroups: true`, so new
subfolders require only `xcodegen generate` — **no `project.yml` edits**. The verification
gate stays `xcodegen generate` → `xcodebuild test`, run at each step via the
`ios-build-checker` subagent (keeps multi-thousand-line build output out of the session).

## Explicitly unchanged

- Wire formats and `APIClient` HTTP behavior.
- DR* component internals (only relocation + fixing the stale `../tokens/Tokens.swift`
  comment references).
- Persistence keys: `lastSyncedAt`, `workout.draft.json`, and the `PlanCache` key.
- The long view files (`LiveWorkoutView`, `WorkoutSummaryView`) and their private subviews.

## Migration sequencing (high level)

Detailed steps belong in the implementation plan, but the order is incremental and stays
green at every step:

1. Folder reorg (move files into the new taxonomy; `xcodegen generate`; tests green).
2. Introduce `AuthedAPI` in `Core/Net`; route the existing `AppSession` methods through it.
3. Split `AppSession` into `SessionStore` / `PlanStore` / `WorkoutStore` (still
   `ObservableObject`); wire `onTokenExpired`; update views to the three environment objects.
4. Migrate the three stores to `@Observable` + `.environment(...)`; swap view property
   wrappers; `WorkoutDraft` stays `ObservableObject` (view uses `@Bindable`).
5. Add unit tests for the three new stores.

Each step ends with `xcodegen generate` + `xcodebuild test` passing.
