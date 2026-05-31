# Live Workout — feature design

**Date:** 2026-05-30
**Status:** approved (design phase)
**Surfaces:** iOS companion (`ios/SyncFit/`) + web API (`src/app/api/`, `src/lib/`)
**Source:** Claude Design handoff bundle `syncfit-design-system` (v0.6 · live workout). Reference prototype `Live Workout.html`; feature spec `specs/Live Workout Spec.html`; staged starters `handoff/live-workout-ios/`.

## Summary

The iOS app reads a plan but can't yet *do* one. This feature lets an athlete run a strength session in real time on the phone: start from today's plan (pre-filled) or empty, add/remove lifts, add/remove sets, dial weight and reps with a hard-edge stepper (numeric-keypad fallback), tick each set off, leave-and-resume, then finish → submit → a celebration summary with server-detected PRs. It also changes the Home screen: a **Start workout** CTA on the plan card and a persistent **resume bar** while a session is live.

The session is a local `WorkoutDraft` persisted to disk (survives backgrounding and cold start); **nothing syncs until Finish & submit**. Submit is one new endpoint, `POST /api/log`, which persists the workout and returns server-authoritative PRs.

## Decisions locked for this build

These were the prototype's open "Tweaks" plus scope calls; resolved with the user on 2026-05-30:

| # | Decision | Choice |
|---|----------|--------|
| Surface | full-screen cover vs large sheet | **Large sheet over Home** (`.sheet` at `.large` ~92% + grabber). Dismiss = minimize (draft kept), never discard. |
| Set entry | stepper / keypad-first | **Stepper + numeric-keypad fallback.** Tapping a stepper value raises the keypad for precise entry. |
| PR celebration | burst / pop / off | **Burst** (default). Palette-block burst from the PR card + pop-in; replays on tap; Reduce-Motion → end state. |
| Picker library | bundled / history / free-text | **User's lift history + free-text add.** No bundled categorized library; flat searchable list. |
| Web persistence | reuse vs new write path | **Reuse `logStrengthWorkout`** (atomic txDb workout+sets, `contentHash` dedup). |
| PR rule | first performance | **First-ever performance counts as a PR** — any non-zero top set is a PR; with no prior best the delta is the full weight. |
| Category | muscle-group attribution | **Deferred.** `category` ships `nil`; picker has no `--cat-*` groups/colors. |

## Non-goals (hooks left in place)

Muscle-group attribution / `--cat-*` colors in the logging path; rest/duration timer; endurance live-logging; a web-side live workout surface; background/observer submit (`HKObserverQuery` / `BGAppRefreshTask`); optimistic client-side PR highlighting (the client has no historical bests — PRs are server-authoritative).

---

## Architecture

### Web

Two new endpoints, each a **thin route → testable handler lib** (mirrors `src/lib/plan-week-handler.ts`: route delegates, handler takes injectable deps, never embeds business logic). Both authenticate with the existing device-token bearer model (`resolveDeviceUser`), same as `/api/health/sync`.

#### `POST /api/log` — submit a finished workout

`src/app/api/log/route.ts` (thin) → `src/lib/workout-log-handler.ts`:

1. `resolveDeviceUser(req)` → `401` if null.
2. Zod-validate the `WorkoutLog` body (shape below). Malformed → `400 { error: "invalid_payload" }`.
3. **PR detection runs before insert.** Load each submitted lift's prior best top-set weight from `workout_set` (one grouped query, `MAX(weight) … WHERE user_id = ? AND exercise_name = ANY(...) GROUP BY exercise_name`), keyed by exercise **name** only (equipment ignored — live-logged sets carry no equipment). Compute PRs with the pure `src/lib/workout-prs.ts`.
4. Persist via the reused `logStrengthWorkout(userId, input)` — see "Reuse of `logStrengthWorkout`" below. `performedAt = startedAt`.
5. Respond:
   - new workout → `201 { id, prs }`
   - duplicate `contentHash` (retry of an already-saved session) → `200 { id, prs: [] }`, where `id` is the existing workout's id (looked up by `(userId, contentHash)`), so a dropped-response retry is idempotent and still resolves an id.

PR detection only reports PRs for a *newly inserted* workout; a dedup hit returns `prs: []`.

**PR rule (pure, `workout-prs.ts`):** input is the submitted lifts' heaviest set `{ exerciseName, topWeight, topReps }` plus a `Map<exerciseName, priorBestWeight>`. A lift PRs iff `topWeight > 0` **and** `topWeight > (priorBest ?? 0)`. `deltaLb = topWeight − (priorBest ?? 0)`. Bodyweight (0) never PRs; a first-ever performance (no prior best) **is** a PR with `deltaLb` equal to the full top-set weight.

#### `GET /api/exercises` — picker source

`src/app/api/exercises/route.ts` (thin) → `src/lib/exercise-list.ts` loader (or inline handler following the same shape). Returns the user's distinct logged exercise names ordered by frequency:

```
{ exercises: [{ name: string }] }   // most-used first
```

`SELECT exercise_name, COUNT(*) c FROM workout_set WHERE user_id = ? GROUP BY exercise_name ORDER BY c DESC`. Empty for new users (free-text entry still covers them).

#### Reuse of `logStrengthWorkout`

`src/lib/manual-log.ts` `logStrengthWorkout` already performs the atomic workout+sets write on `txDb` with `unique(userId, contentHash)` + `onConflictDoNothing` dedup — the exact behaviour required, and the established pattern (see CLAUDE.md's "Two Drizzle clients" note). The `WorkoutLog` maps onto its `ManualStrengthInput`:

- `performedAt = startedAt`; `title = title`.
- `exercises[].sets` flattened to `{ exerciseName, weight, reps }[]` in order, then numbered with the existing `sequenceStrengthSets` (1-based within each exercise).

**Change:** `LogResult` gains an optional `workoutId?: string` (additive; existing `log.ts` action caller unaffected), and `logStrengthWorkout` populates it from the inserted row, or — on dedup — looks up the existing row's id so the handler can return it. `category` is dropped (no column; muscle-group attribution deferred). `planDayOfWeek` is request metadata only (no column) — accepted and ignored at persistence.

### iOS

#### Recipe vendoring (prerequisite)

The starters depend on `DRButton`, `DRStepper`, `DRSheet`, `DRText` — present in the design bundle's `ios/Components/` but **not yet in the repo** (only `Tokens.swift` is vendored). Vendor all four faithfully into `ios/SyncFit/SyncFit/Components/`, consuming the existing `Tokens.swift`. Dedupe the `DRHapticBridge` enum — it is defined in *both* `DRStepper.swift` and the `LiveWorkoutView` starter; keep the single definition in `DRStepper.swift`. Re-run `xcodegen generate` so the new files join the target.

Also vendor **`DRLoader`** (the bar-curl busy indicator) from the *Bar Curl Loader Spec* §06 SwiftUI recipe: a template `Image("loader-bar-curl")` with `.rotationEffect(±26°)` + `.timingCurve(0.4, 0, 0.6, 1, duration: 0.7).repeatForever(autoreverses: true)` (1400ms cycle; stretch to 2800ms — never stop — under `accessibilityReduceMotion`). The artwork is the same `loader-bar-curl.svg` already vendored on web (`public/loader-bar-curl.svg`); add it to the iOS asset catalog (`Assets.xcassets/loader-bar-curl.imageset/`, template rendering). It is the **Finish & submit** busy indicator (below), so it lands with this feature rather than waiting on a later milestone.

#### Model & persistence

Drop in `WorkoutDraft.swift` (staged, complete): `WorkoutDraft : ObservableObject`, `DraftExercise`/`DraftSet`, `WorkoutDraftStore` (UserDefaults-backed, mirrors `PlanCache`), the `WorkoutLog`/`LoggedExercise`/`LoggedSet` wire shapes, and `WorkoutLogResponse`. Lands in `SyncFit/Workout/`.

#### Session wiring (`AppSession`)

- `@Published private(set) var activeDraft: WorkoutDraft?`
- A `WorkoutDraftStore`; restore `activeDraft` from disk in `init` (cold-start resume).
- Methods: `startFromPlan(_ day: PlanDay)`, `startEmpty()`, `resume()` (no-op marker; presentation is view state), `minimize()` (force-save), `discard()` (clear store + draft), `submit() async` (call `APIClient.submitLog`, on success clear store/draft and surface `WorkoutLogResponse`, on failure keep draft + throw).
- **Autosave (snappiness):** a throttled Combine sink on `activeDraft.objectWillChange` (~0.5 s debounce) writes to the store off the interaction path, plus a forced save on `minimize()` and on `scenePhase → .background`. Set toggles and stepper edits are pure local `@Published` mutations — instant; disk I/O never blocks hold-to-repeat stepping.

#### Live workout UI (large-sheet surface)

Presented from `HomeView` as `.sheet(isPresented:)` bound to a `showWorkout` flag, at the `.large` DRDetent (~92%) with a grabber. Sheet dismissal (swipe-down or header chevron) sets `showWorkout = false` but leaves `activeDraft` intact → resume bar appears. Discard is explicit only.

Components (in `SyncFit/Views/Workout/`):

- **`LiveWorkoutView`** — adapted from the staged cover scaffold to the sheet: header (title + modality·today, minimize chevron, ••• → discard confirm), progress meter, scrollable `ExerciseBlock`s, dashed **Add lift**, pinned **Finish workout** footer (`DRButton .primary .cta`, disabled until `draft.canFinish`). Finish → `DRConfirmSheet(.proceed)`; on confirm, the CTA shows the `DRLoader` bar-curl busy indicator (size 18, white) while `await session.submit()` runs, then presents `WorkoutSummaryView`. Discard → `DRConfirmSheet(.danger)`.
- **`ExerciseBlock` / `SetRow`** — as staged: two `DRStepper`s (weight step 5 / `0…905` / "BW" at 0; reps step 1 / `1…99`) + completion check (`--readiness-primed` fill + checkmark + `impact-light` haptic; never color alone). Per-lift ••• menu → Swap (reopen picker, keep sets) / Remove (destructive). Add set clones last set's values; Remove set drops the last (disabled at one). Numbers render on the mono `.fig` face.
- **`NumericKeypad`** (new) — `DRSheet`-anchored tap-to-type, raised by `DRStepper.onEdit`. Weight allows one decimal; reps integer-only. "Next · reps" advances weight→reps; "Done" commits. Mirrors the prototype's keypad.
- **`ExercisePicker`** (new) — `DRSheetScaffold(detents: [.large])`: search field + the user's logged-exercise list from `APIClient.listExercises()` (fetched on open; falls back to current plan/draft names when offline), each row a flat name (no category tag). When the typed query matches nothing, a **"+ Add '<query>'"** row creates an off-plan lift with that name. On pick: add (`addExercise`) or swap (`swapExercise`) per the picker context.
- **`WorkoutSummaryView`** (new) — sets/reps/volume stat strip (local), then a gold **PR card** when `response.prs` is non-empty with the **burst** celebration (palette-block burst erupting from the PR card + card pop-in; tap to replay; under `accessibilityReduceMotion` drops to end state), then a per-lift recap on a hard `.card` listing every logged set as a mono `.fig` chip with the PR set filled gold. "Done" dismisses to Home (draft already cleared on submit success).

#### Home change (`HomeView` / `PlanDetailCard`)

- `PlanDetailCard` session body gains a **Start workout** CTA (`DRButton`) that calls `session.startFromPlan(p)` and presents the sheet; it disables to **"Workout in progress"** while `activeDraft != nil`.
- An **"Start an empty workout"** ghost/text button below the card calls `session.startEmpty()` (hidden while a session is live).
- A **`ResumeBar`** (staged, complete; lands in `SyncFit/Views/Home/`) pinned via `.safeAreaInset(edge: .bottom)` whenever `activeDraft != nil`; tap re-presents the sheet.

#### APIClient

Add two methods directly on `APIClient` (the staged `APIClient+Workout.swift` extension notes `token`/`session` are `private`; folding the methods in is cleaner than relaxing access):

- `submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse` — `POST /api/log`, Bearer auth, ISO-8601 dates, `201/200` → decode, `401/400/other` → the existing `APIClientError` cases.
- `listExercises() async throws -> [String]` — `GET /api/exercises`, maps `{ exercises }` → names.

---

## Data contract

```swift
struct WorkoutLog: Codable {
  let planDayOfWeek: Int?     // nil = empty / off-plan; metadata only (not persisted)
  let title: String
  let startedAt: Date         // used as workout.performedAt
  let submittedAt: Date
  let exercises: [LoggedExercise]   // only completed sets are projected in
}
struct LoggedExercise: Codable { let name: String; let category: String?; let sets: [LoggedSet] }  // category ships nil
struct LoggedSet: Codable { let weight: Double; let reps: Int }   // weight 0 = bodyweight

// POST /api/log → 201 { id, prs } (200 on dedup, prs: [])
struct WorkoutLogResponse: Codable {
  let id: String
  let prs: [PRResult]
  struct PRResult: Codable { let exerciseName: String; let weight: Double; let reps: Int; let deltaLb: Double }
}

// GET /api/exercises → { exercises: [{ name }] }
```

Server zod schema for `POST /api/log`: `title` non-empty string; `startedAt`/`submittedAt` datetime; `exercises[].name` non-empty; `sets[].weight` finite ≥ 0; `sets[].reps` int ≥ 1. Empty `exercises` (no completed sets) is rejected `400` (Finish is gated client-side on ≥1 completed set, but the server validates too).

---

## Error handling

- **iOS submit failure** — draft kept, store untouched, error surfaced (alert), user retries from the Finish confirm. Only a `201/200` clears the draft.
- **iOS 401 on submit** — same treatment as `syncNow`/`fetchPlan`: clear token, bounce to pairing.
- **Picker fetch failure** — silent fallback to plan/draft names + free-text; no blocking error.
- **Web** — handler genericizes DB errors (no driver-message leak), returns typed status codes; PR detection failure must never block the write (compute defensively, default to `prs: []`).
- **Corrupt draft on disk** — `WorkoutDraftStore.load` clears and returns nil (mirrors `PlanCache`).

## Testing

- **Web unit (offline, no DB):** `workout-prs.test.ts` — no prior best (is a PR, delta = full weight), strict-greater, tie (no PR), bodyweight (no PR), delta math, multi-lift. `workout-log-handler.test.ts` — zod validation, 401, PR wiring, dedup→200 with id, via injected `auth`/`persist`/`loadBests`.
- **Web integration (`test:integration`, real DB, self-cleaning `itest-*`):** `log.integration.test.ts`-style direct route-handler import — submit → `201` + correct PRs against seeded history, resubmit → `200` dedup, missing/invalid auth → `401`. `exercises` route → distinct names ordered by frequency.
- **iOS XCTest:** `WorkoutDraftTests` — `addSet` clones last set, `removeLastSet` floors at one, `toLog` projects only completed sets and trims empty lifts, derived `completedSets`/`canFinish`. `WorkoutDraftStoreTests` — encode→decode round-trip and corrupt-clear, using a `UserDefaultsStore` fake (existing pattern).
- **Full gate before done:** `npm test` + `npx tsc --noEmit` + `npm run lint` + `npm run format:check` + `npm run build` + `npm run test:integration`; `xcodebuild test` from `ios/SyncFit/` via the `ios-build-checker` agent.

## Files

**Web (new):** `src/app/api/log/route.ts`, `src/lib/workout-log-handler.ts`, `src/lib/workout-prs.ts`, `src/app/api/exercises/route.ts`, `src/lib/exercise-list.ts`, `tests/workout-prs.test.ts`, `tests/workout-log-handler.test.ts`, `tests/log-submit.integration.test.ts`, `tests/exercises.integration.test.ts`.
**Web (edit):** `src/lib/manual-log.ts` (`LogResult.workoutId`, populate on insert + dedup lookup).

**iOS (vendor):** `Components/DRButton.swift`, `Components/DRStepper.swift`, `Components/DRSheet.swift`, `Components/DRText.swift`, `Components/DRLoader.swift`, `Assets.xcassets/loader-bar-curl.imageset/` (copy of `public/loader-bar-curl.svg`, template rendering).
**iOS (new):** `Workout/WorkoutDraft.swift`, `Views/Workout/LiveWorkoutView.swift` (+ `ExerciseBlock`/`SetRow`), `Views/Workout/NumericKeypad.swift`, `Views/Workout/ExercisePicker.swift`, `Views/Workout/WorkoutSummaryView.swift`, `Views/Home/ResumeBar.swift`, `SyncFitTests/WorkoutDraftTests.swift`, `SyncFitTests/WorkoutDraftStoreTests.swift`.
**iOS (edit):** `AppSession.swift` (draft state + lifecycle + autosave), `Views/HomeView.swift` (sheet presentation + resume bar + scenePhase save), `Views/Home/PlanDetailCard.swift` (Start CTA), `Net/APIClient.swift` (`submitLog` + `listExercises`), `project.yml`/regenerate.

## Open follow-ups (post-v1)

Muscle-group attribution (populate `category`, restore picker category groups + `--cat-*` tags); rest/duration timer; endurance live-logging; background submit; surface decision revisit (cover vs sheet) once felt on-device.
