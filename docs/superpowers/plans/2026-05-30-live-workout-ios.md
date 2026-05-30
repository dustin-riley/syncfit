# Live Workout — iOS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the iOS Live Workout feature — start a strength session (pre-filled from plan or empty), edit lifts/sets with a hard-edge stepper + numeric keypad, tick sets done, leave-and-resume, finish → submit → celebration summary with server PRs — plus the Home change (Start CTA + resume bar).

**Architecture:** Compose vendored Dustin Riley SwiftUI recipes (`DRButton`/`DRStepper`/`DRSheet`/`DRText`/`DRLoader`) over a consumer-owned `WorkoutDraft` (`ObservableObject`) persisted to disk via the `PlanCache` pattern. The live session is one draft object the whole time; nothing syncs until Finish & submit (`POST /api/log`). Set toggles/stepper edits are local `@Published` mutations (instant); disk autosave is debounced so it never blocks interaction.

**Tech Stack:** Swift / SwiftUI, XcodeGen, XCTest. iOS 17 deployment target.

**Prerequisite:** the **web API plan** (`2026-05-30-live-workout-web-api.md`) must be merged and deployed (or running on `localhost:3000` for Debug builds) — this plan integrates against `POST /api/log` and `GET /api/exercises`.

**Conventions for this plan:**
- All `xcodegen`/`xcodebuild` commands run from `ios/SyncFit/`.
- Verbatim source files are staged at `docs/superpowers/handoff/2026-05-30-live-workout/` (committed in the repo) — copy them with `cp`.
- Prefer the **`ios-build-checker` subagent** for build/test verification steps to keep multi-thousand-line `xcodebuild` output out of the session. The literal command is given for reference.

---

### Task 1: Vendor the SwiftUI recipes + DRLoader + loader asset

**Files:**
- Create: `ios/SyncFit/SyncFit/Components/DRButton.swift`, `DRStepper.swift`, `DRSheet.swift`, `DRText.swift`, `DRLoader.swift`
- Create: `ios/SyncFit/SyncFit/Assets.xcassets/loader-bar-curl.imageset/{Contents.json, loader-bar-curl.svg}`
- Modify: `ios/SyncFit/SyncFit/Components/DRStepper.swift` (add `impactLight()` to `DRHapticBridge`)

- [ ] **Step 1: Copy the four staged recipe files into the target**

```bash
cd ios/SyncFit/SyncFit
mkdir -p Components
H=../../../docs/superpowers/handoff/2026-05-30-live-workout/recipes
cp "$H/DRButton.swift" "$H/DRStepper.swift" "$H/DRSheet.swift" "$H/DRText.swift" Components/
```

- [ ] **Step 2: Add `impactLight()` to `DRHapticBridge` in `DRStepper.swift`**

`SetRow` (Task 8) needs the completion `impact-light` haptic, and the live session must have a single `DRHapticBridge`. The vendored recipe ships only `selection()`. In `Components/DRStepper.swift`, replace the `DRHapticBridge` enum (the `// MARK: - Haptic bridge` block) with:

```swift
enum DRHapticBridge {
    static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
    static func impactLight() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}
```

(The `LiveWorkoutView` we author in Task 8 deliberately does **not** redefine this enum — this is the one definition.)

- [ ] **Step 3: Create the `DRLoader` recipe**

Create `ios/SyncFit/SyncFit/Components/DRLoader.swift`:

```swift
// ============================================================
// Dustin Riley Design System — iOS recipe: DRLoader
//
// The bar-curl busy indicator. Artwork is the shared
// loader-bar-curl.svg (asset catalog); motion is the per-platform
// recipe from the Bar Curl Loader Spec §06 — the bar rotates ±26°
// around its midpoint on the web cubic-bezier(0.4,0,0.6,1), 1400ms
// full cycle (700ms each half). Reduce Motion stretches the cycle
// to 2800ms; it never stops (a frozen loader reads as broken).
// ============================================================

import SwiftUI

public struct DRLoader: View {
    public var size: CGFloat
    public var tint: Color

    @State private var rotating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 32, tint: Color = DRColor.primary) {
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        Image("loader-bar-curl")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(rotating ? 26 : -26))
            .animation(
                .timingCurve(0.4, 0, 0.6, 1, duration: reduceMotion ? 1.4 : 0.7)
                    .repeatForever(autoreverses: true),
                value: rotating
            )
            .onAppear { rotating = true }
            .accessibilityLabel("Loading")
    }
}
```

- [ ] **Step 4: Add the loader artwork to the asset catalog**

```bash
cd ios/SyncFit/SyncFit
mkdir -p Assets.xcassets/loader-bar-curl.imageset
cp ../../../public/loader-bar-curl.svg Assets.xcassets/loader-bar-curl.imageset/loader-bar-curl.svg
```

Create `Assets.xcassets/loader-bar-curl.imageset/Contents.json`:

```json
{
  "images" : [
    {
      "filename" : "loader-bar-curl.svg",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "preserves-vector-representation" : true,
    "template-rendering-intent" : "template"
  }
}
```

- [ ] **Step 5: Regenerate the project and build**

```bash
cd ios/SyncFit && xcodegen generate
```
Then build (prefer the `ios-build-checker` subagent; or):
`xcodebuild build -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -quiet`
Expected: build succeeds. (No view consumes the recipes yet; this proves they compile against `Tokens.swift`.)

- [ ] **Step 6: Commit**

```bash
git add ios/SyncFit/SyncFit/Components ios/SyncFit/SyncFit/Assets.xcassets/loader-bar-curl.imageset
git commit -m "feat(ios): vendor DRButton/DRStepper/DRSheet/DRText/DRLoader recipes + loader asset"
```

---

### Task 2: WorkoutDraft model + tests

**Files:**
- Create: `ios/SyncFit/SyncFit/Workout/WorkoutDraft.swift` (staged copy)
- Test: `ios/SyncFit/SyncFitTests/WorkoutDraftTests.swift`

- [ ] **Step 1: Drop in the staged model**

```bash
cd ios/SyncFit/SyncFit
mkdir -p Workout
cp ../../../docs/superpowers/handoff/2026-05-30-live-workout/starters/WorkoutDraft.swift Workout/WorkoutDraft.swift
```

This file is complete as staged: `WorkoutDraft : ObservableObject`, `DraftExercise`/`DraftSet`, `WorkoutDraftStore` (uses the existing `UserDefaultsStore`), and the `WorkoutLog`/`LoggedExercise`/`LoggedSet`/`WorkoutLogResponse` Codable wire shapes. It depends only on `PlanDay`/`PlanExercise` (exist in `Models/PlanWeek.swift`) and `UserDefaultsStore` (exists in `Plan/PlanCache.swift`).

- [ ] **Step 2: Write the failing model tests**

Create `ios/SyncFit/SyncFitTests/WorkoutDraftTests.swift`:

```swift
import XCTest
@testable import SyncFit

final class WorkoutDraftTests: XCTestCase {

    private func planDay() -> PlanDay {
        PlanDay(dayOfWeek: 3, title: "Heavy lifts", notes: "", modality: "strength",
            exercises: [
                PlanExercise(id: "1", name: "Back squat", targetSets: 3, targetReps: 5, targetWeight: 250),
            ])
    }

    func testFromPlanSeedsOneSetPerTargetSet() {
        let d = WorkoutDraft.fromPlan(planDay())
        XCTAssertEqual(d.title, "Heavy lifts")
        XCTAssertEqual(d.exercises.count, 1)
        XCTAssertEqual(d.exercises[0].sets.count, 3)
        XCTAssertEqual(d.exercises[0].sets.allSatisfy { $0.weight == 250 && $0.reps == 5 }, true)
        XCTAssertEqual(d.totalSets, 3)
        XCTAssertEqual(d.completedSets, 0)
        XCTAssertFalse(d.canFinish)
    }

    func testAddSetClonesLastSetValuesNotDone() {
        let d = WorkoutDraft.fromPlan(planDay())
        let exID = d.exercises[0].id
        d.exercises[0].sets[2].weight = 255
        d.addSet(to: exID)
        XCTAssertEqual(d.exercises[0].sets.count, 4)
        XCTAssertEqual(d.exercises[0].sets.last?.weight, 255)
        XCTAssertEqual(d.exercises[0].sets.last?.done, false)
    }

    func testRemoveLastSetFloorsAtOne() {
        let d = WorkoutDraft.fromPlan(planDay())
        let exID = d.exercises[0].id
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        d.removeLastSet(from: exID)
        XCTAssertEqual(d.exercises[0].sets.count, 1)
    }

    func testCompletedCountAndCanFinish() {
        let d = WorkoutDraft.fromPlan(planDay())
        d.exercises[0].sets[0].done = true
        XCTAssertEqual(d.completedSets, 1)
        XCTAssertTrue(d.canFinish)
    }

    func testToLogShipsOnlyCompletedSetsAndDropsEmptyLifts() {
        let d = WorkoutDraft.fromPlan(planDay())
        d.addExercise(name: "Bench", category: nil) // no sets completed
        d.exercises[0].sets[0].done = true
        d.exercises[0].sets[1].done = true
        let log = d.toLog()
        XCTAssertEqual(log.exercises.count, 1)               // empty Bench dropped
        XCTAssertEqual(log.exercises[0].name, "Back squat")
        XCTAssertEqual(log.exercises[0].sets.count, 2)       // only the two done sets
        XCTAssertEqual(log.planDayOfWeek, 3)
    }

    func testEmptyFactoryHasNoExercises() {
        let d = WorkoutDraft.empty()
        XCTAssertTrue(d.exercises.isEmpty)
        XCTAssertNil(d.planDayOfWeek)
    }
}
```

- [ ] **Step 3: Regenerate, run the tests (verify pass)**

```bash
cd ios/SyncFit && xcodegen generate
```
Run (prefer `ios-build-checker`; or):
`xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:SyncFitTests/WorkoutDraftTests`
Expected: all `WorkoutDraftTests` pass.

- [ ] **Step 4: Commit**

```bash
git add ios/SyncFit/SyncFit/Workout/WorkoutDraft.swift ios/SyncFit/SyncFitTests/WorkoutDraftTests.swift
git commit -m "feat(ios): WorkoutDraft model + store + wire shapes, with tests"
```

---

### Task 3: WorkoutDraftStore round-trip tests

**Files:**
- Test: `ios/SyncFit/SyncFitTests/WorkoutDraftStoreTests.swift`

- [ ] **Step 1: Write the tests**

Create `ios/SyncFit/SyncFitTests/WorkoutDraftStoreTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the tests (verify pass)**

Run (prefer `ios-build-checker`):
`xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:SyncFitTests/WorkoutDraftStoreTests`
Expected: all pass. (No `xcodegen` needed — the test file lands under the globbed `SyncFitTests/` dir, but run `xcodegen generate` first if the project hasn't been regenerated since adding it.)

- [ ] **Step 3: Commit**

```bash
git add ios/SyncFit/SyncFitTests/WorkoutDraftStoreTests.swift
git commit -m "test(ios): WorkoutDraftStore round-trip + corrupt-clear"
```

---

### Task 4: APIClient — `submitLog` + `listExercises` (+ tests)

The staged `APIClient+Workout.swift` notes `token`/`session` are `private`; fold the methods directly into `APIClient.swift` instead.

**Files:**
- Modify: `ios/SyncFit/SyncFit/Net/APIClient.swift`
- Modify: `ios/SyncFit/SyncFitTests/APIClientTests.swift`

- [ ] **Step 1: Write the failing tests (append to APIClientTests)**

Add these methods inside the `APIClientTests` class in `ios/SyncFit/SyncFitTests/APIClientTests.swift` (before the closing brace of the class, after `testGetPlanWeek500ThrowsServer`):

```swift
    // MARK: submitLog

    func testSubmitLogPostsBearerAndDecodesPRs() async throws {
        StubURLProtocol.handler = { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer t0k3n")
            XCTAssertEqual(req.url?.path, "/api/log")
            XCTAssertEqual(req.httpMethod, "POST")
            let body = #"{"id":"w1","prs":[{"exerciseName":"Squat","weight":250,"reps":5,"deltaLb":5}]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, body)
        }
        let log = WorkoutLog(
            planDayOfWeek: 3, title: "Heavy lifts",
            startedAt: Date(timeIntervalSince1970: 1_716_500_000),
            submittedAt: Date(timeIntervalSince1970: 1_716_503_600),
            exercises: [LoggedExercise(name: "Squat", category: nil,
                                       sets: [LoggedSet(weight: 250, reps: 5)])])
        let r = try await client(token: "t0k3n").submitLog(log)
        XCTAssertEqual(r.id, "w1")
        XCTAssertEqual(r.prs.count, 1)
        XCTAssertEqual(r.prs[0].exerciseName, "Squat")
        XCTAssertEqual(r.prs[0].deltaLb, 5)
    }

    func testSubmitLog401ThrowsUnauthorized() async {
        StubURLProtocol.handler = { req in
            (HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let log = WorkoutLog(planDayOfWeek: nil, title: "x", startedAt: Date(), submittedAt: Date(), exercises: [])
        do { _ = try await client(token: "bad").submitLog(log); XCTFail("expected throw") }
        catch APIClientError.unauthorized {} catch { XCTFail("got \(error)") }
    }

    // MARK: listExercises

    func testListExercisesDecodesNames() async throws {
        StubURLProtocol.handler = { req in
            XCTAssertEqual(req.url?.path, "/api/exercises")
            XCTAssertEqual(req.httpMethod, "GET")
            let body = #"{"exercises":[{"name":"Squat"},{"name":"Bench"}]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let names = try await client(token: "t0k3n").listExercises()
        XCTAssertEqual(names, ["Squat", "Bench"])
    }
```

- [ ] **Step 2: Run to verify they fail**

Run: `xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:SyncFitTests/APIClientTests`
Expected: FAIL (compile error — `submitLog`/`listExercises` not on `APIClient`).

- [ ] **Step 3: Implement the two methods**

In `ios/SyncFit/SyncFit/Net/APIClient.swift`, add inside the `APIClient` class (before the final closing brace, after `getPlanWeek()`):

```swift
    func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse {
        let url = baseURL.appendingPathComponent("/api/log")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        req.httpBody = try encoder.encode(log)

        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await session.data(for: req) }
        catch { throw APIClientError.transport(error.localizedDescription) }
        guard let http = resp as? HTTPURLResponse else {
            throw APIClientError.transport("non-HTTP response")
        }
        switch http.statusCode {
        case 200, 201:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            do { return try decoder.decode(WorkoutLogResponse.self, from: data) }
            catch { throw APIClientError.decoding(error.localizedDescription) }
        case 401: throw APIClientError.unauthorized
        case 400: throw APIClientError.badRequest
        default:  throw APIClientError.server(http.statusCode)
        }
    }

    private struct ExerciseListResponse: Codable {
        let exercises: [Item]
        struct Item: Codable { let name: String }
    }

    func listExercises() async throws -> [String] {
        let url = baseURL.appendingPathComponent("/api/exercises")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await session.data(for: req) }
        catch { throw APIClientError.transport(error.localizedDescription) }
        guard let http = resp as? HTTPURLResponse else {
            throw APIClientError.transport("non-HTTP response")
        }
        switch http.statusCode {
        case 200:
            do { return try JSONDecoder().decode(ExerciseListResponse.self, from: data).exercises.map(\.name) }
            catch { throw APIClientError.decoding(error.localizedDescription) }
        case 401: throw APIClientError.unauthorized
        default:  throw APIClientError.server(http.statusCode)
        }
    }
```

- [ ] **Step 4: Run to verify they pass**

Run: `xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:SyncFitTests/APIClientTests`
Expected: all `APIClientTests` pass.

- [ ] **Step 5: Commit**

```bash
git add ios/SyncFit/SyncFit/Net/APIClient.swift ios/SyncFit/SyncFitTests/APIClientTests.swift
git commit -m "feat(ios): APIClient.submitLog + listExercises, with tests"
```

---

### Task 5: AppSession — draft lifecycle, autosave, submit

**Files:**
- Modify: `ios/SyncFit/SyncFit/AppSession.swift`

- [ ] **Step 1: Add the Combine import**

At the top of `AppSession.swift`, after `import SwiftUI`, add:

```swift
import Combine
```

- [ ] **Step 2: Add the published state + stored deps**

After the existing `@Published private(set) var planFetchStatus` line, add:

```swift
    @Published private(set) var activeDraft: WorkoutDraft?
```

After `private let planCache: PlanCache`, add:

```swift
    private let draftStore: WorkoutDraftStore
    private var draftSaveCancellable: AnyCancellable?
```

In `init`, add a `draftStore` parameter (defaulted) and restore the draft. Change the `init` signature and body: add `draftStore: WorkoutDraftStore = WorkoutDraftStore(),` to the parameter list, and after the `if let cached = planCache.load() { … }` block add:

```swift
        self.draftStore = draftStore
        if let restored = draftStore.load() {
            self.activeDraft = restored
            observeDraft(restored)
        }
```

(Assign `self.draftStore = draftStore` before using it — place the assignment with the other `self.x = x` assignments near the top of `init`, then the restore block after the plan-cache load.)

- [ ] **Step 3: Add the lifecycle + submit methods**

Add these methods inside `AppSession` (before the closing brace, after `fetchPlan()`):

```swift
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
    /// failure returns nil and KEEPS the draft so the user can retry.
    func submitWorkout() async -> WorkoutSummary? {
        guard let draft = activeDraft, let token = deviceToken else { return nil }
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        do {
            let resp = try await api.submitLog(draft.toLog())
            let summary = WorkoutSummary(draft: draft, response: resp)
            draftSaveCancellable = nil
            draftStore.clear()
            activeDraft = nil
            return summary
        } catch APIClientError.unauthorized {
            keychain.clear()
            deviceToken = nil
            return nil
        } catch {
            return nil // draft kept; caller surfaces the error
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
```

- [ ] **Step 4: Build**

Run `xcodegen generate` then build (prefer `ios-build-checker`).
Expected: build succeeds. (`WorkoutSummary` is defined in Task 7's file; if building Task 5 in isolation before Task 7, this will not compile — build after Task 7, or stub `WorkoutSummary` temporarily. Recommended: implement Tasks 5–10 then build once at Task 11. For a checkpoint build now, proceed to Task 7 first.)

- [ ] **Step 5: Commit**

```bash
git add ios/SyncFit/SyncFit/AppSession.swift
git commit -m "feat(ios): AppSession live-workout lifecycle + debounced autosave + submit"
```

---

### Task 6: NumericKeypad

**Files:**
- Create: `ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift`

- [ ] **Step 1: Create the view**

Create `ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift`:

```swift
// ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift
// Tap-to-type entry raised by DRStepper.onEdit. Weight allows one
// decimal; reps are integer-only. Presented as a compact sheet.

import SwiftUI

enum KeypadField {
    case weight, reps
    var title: String { self == .weight ? "weight · lbs" : "reps" }
    var allowsDecimal: Bool { self == .weight }
}

struct NumericKeypad: View {
    let field: KeypadField
    let initial: Double
    var onCommit: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""

    private var display: String { entry.isEmpty ? "0" : entry }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(DRColor.textMuted.opacity(0.55))
                .frame(width: 36, height: 4).padding(.top, DRSpace.s2)

            HStack {
                Text(field.title.uppercased())
                    .font(.custom(DRFont.mono, size: 10)).tracking(0.8)
                    .foregroundStyle(DRColor.textMuted)
                Spacer()
                Text(display)
                    .font(.custom(DRFont.mono, size: 24).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DRColor.text)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .bottom)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 3), spacing: 1) {
                ForEach(keys, id: \.self) { key in keyButton(key) }
            }
            .padding(.vertical, 1)
            .background(DRColor.rule)

            DRButton("Done", variant: .primary, size: .cta, fullWidth: true) { commit() }
                .padding(.horizontal, 18).padding(.top, DRSpace.s3).padding(.bottom, DRSpace.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DRColor.bgIos)
        .presentationDetents([.fraction(0.5)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(14)
        .onAppear {
            let seeded = field.allowsDecimal
                ? LiveWorkoutFormat.weight(initial)
                : String(Int(initial))
            entry = (seeded == "0" || seeded == "BW") ? "" : seeded
        }
    }

    private var keys: [String] {
        ["1", "2", "3", "4", "5", "6", "7", "8", "9",
         field.allowsDecimal ? "." : " ", "0", "del"]
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key == " " {
            Color.clear.frame(height: 54)
        } else {
            Button { press(key) } label: {
                Group {
                    if key == "del" {
                        Image(systemName: "delete.left").font(.system(size: 20, weight: .medium))
                    } else {
                        Text(key).font(.custom(DRFont.display, size: 22).weight(.semibold))
                    }
                }
                .foregroundStyle(DRColor.text)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(DRColor.surface)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func press(_ key: String) {
        switch key {
        case "del":
            if !entry.isEmpty { entry.removeLast() }
        case ".":
            if field.allowsDecimal && !entry.contains(".") {
                entry = entry.isEmpty ? "0." : entry + "."
            }
        default:
            if entry == "0" { entry = key } else { entry += key }
        }
    }

    private func commit() {
        onCommit(Double(entry) ?? initial)
        dismiss()
    }
}
```

> `LiveWorkoutFormat` is defined in `LiveWorkoutView.swift` (Task 8); the two land together before the build in Task 11.

- [ ] **Step 2: Commit**

```bash
git add ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift
git commit -m "feat(ios): NumericKeypad tap-to-type entry"
```

---

### Task 7: ExercisePicker + WorkoutSummary model + WorkoutSummaryView

**Files:**
- Create: `ios/SyncFit/SyncFit/Views/Workout/ExercisePicker.swift`
- Create: `ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift`

- [ ] **Step 1: Create the ExercisePicker**

Create `ios/SyncFit/SyncFit/Views/Workout/ExercisePicker.swift`:

```swift
// ios/SyncFit/SyncFit/Views/Workout/ExercisePicker.swift
// History-driven add/swap picker: search over the user's logged
// exercise names, plus a free-text "Add" row for anything new.

import SwiftUI

struct ExercisePicker: View {
    let isSwap: Bool
    var loadExercises: () async -> [String]
    var onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var all: [String] = []
    @State private var loaded = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var filtered: [String] {
        let q = trimmed.lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.lowercased().contains(q) }
    }

    private var showAddRow: Bool {
        !trimmed.isEmpty &&
        !all.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        DRSheetScaffold(title: isSwap ? "Swap exercise" : "Add lift",
                        detents: [.large],
                        onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: 0) {
                searchField.padding(.bottom, DRSpace.s3)

                if showAddRow {
                    row(label: "Add “\(trimmed)”", system: "plus", tint: DRColor.primary) {
                        pick(trimmed)
                    }
                }
                ForEach(filtered, id: \.self) { name in
                    row(label: name, system: nil, tint: DRColor.text) { pick(name) }
                }
                if filtered.isEmpty && !showAddRow {
                    Text(loaded ? "No lifts match." : "Loading…")
                        .font(.custom(DRFont.body, size: 14))
                        .foregroundStyle(DRColor.textMuted)
                        .frame(maxWidth: .infinity).padding(.top, DRSpace.s5)
                }
            }
        }
        .task {
            all = await loadExercises()
            loaded = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(DRColor.textMuted)
            TextField("Search lifts…", text: $query)
                .font(.custom(DRFont.body, size: 16))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
        }
        .padding(.horizontal, 12).frame(height: 44)
        .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
            .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
    }

    private func row(label: String, system: String?, tint: Color,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let system {
                    Image(systemName: system).font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tint)
                }
                Text(label).font(.custom(DRFont.body, size: 16)).foregroundStyle(tint)
                Spacer()
            }
            .padding(.vertical, 13)
            .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ name: String) {
        onPick(name.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}
```

- [ ] **Step 2: Create the WorkoutSummary model + view (with burst celebration)**

Create `ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift`:

```swift
// ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift
// Post-submit recap: stat strip, gold PR card with burst celebration,
// per-lift recap chips. PRs are the server's authoritative verdicts.

import SwiftUI

struct WorkoutSummary: Identifiable {
    let id = UUID()
    let title: String
    let totalSets: Int
    let totalReps: Int
    let volume: Double
    let prs: [WorkoutLogResponse.PRResult]
    let exercises: [Recap]

    struct Recap: Identifiable {
        let id = UUID()
        let name: String
        let sets: [RecapSet]
    }
    struct RecapSet: Identifiable {
        let id = UUID()
        let weight: Double
        let reps: Int
        let isPR: Bool
    }

    init(draft: WorkoutDraft, response: WorkoutLogResponse) {
        self.title = draft.title
        self.prs = response.prs
        let prByName = Dictionary(grouping: response.prs, by: \.exerciseName)

        var recaps: [Recap] = []
        var sets = 0, reps = 0
        var vol = 0.0
        for ex in draft.exercises {
            let done = ex.sets.filter(\.done)
            guard !done.isEmpty else { continue }
            let pr = prByName[ex.name]?.first
            let recapSets = done.map { s in
                RecapSet(weight: s.weight, reps: s.reps,
                         isPR: pr != nil && s.weight == pr!.weight && s.reps == pr!.reps)
            }
            sets += done.count
            reps += done.reduce(0) { $0 + $1.reps }
            vol += done.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
            recaps.append(Recap(name: ex.name, sets: recapSets))
        }
        self.totalSets = sets
        self.totalReps = reps
        self.volume = vol
        self.exercises = recaps
    }
}

struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstKey = 0

    private var hasPR: Bool { !summary.prs.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                statStrip
                if hasPR { prCard }
                ForEach(summary.exercises) { recapCard($0) }
                DRButton("Done", variant: .ink, size: .cta, fullWidth: true, action: onDone)
                    .padding(.top, 8)
            }
            .padding(16)
        }
        .background(DRColor.bgIos.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WORKOUT COMPLETE")
                .font(.custom(DRFont.mono, size: 10)).tracking(0.9)
                .foregroundStyle(DRColor.textMuted)
            Text(summary.title)
                .font(.custom(DRFont.display, size: 28).weight(.heavy))
                .foregroundStyle(DRColor.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var statStrip: some View {
        HStack(spacing: 0) {
            stat("\(summary.totalSets)", "sets")
            divider
            stat("\(summary.totalReps)", "reps")
            divider
            stat(volumeText, "lbs volume")
        }
        .frame(maxWidth: .infinity)
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }

    private var volumeText: String {
        summary.volume >= 1000
            ? String(format: "%.1fk", summary.volume / 1000)
            : String(Int(summary.volume))
    }

    private func stat(_ value: String, _ unit: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.custom(DRFont.display, size: 28).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.text)
            Text(unit.uppercased()).font(.custom(DRFont.mono, size: 9)).tracking(0.8)
                .foregroundStyle(DRColor.textMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
    }

    private var divider: some View {
        Rectangle().frame(width: DRRule.width).foregroundStyle(DRColor.rule)
    }

    private var prCard: some View {
        Button { if hasPR { burstKey += 1 } } label: {
            ZStack {
                if !reduceMotion { Burst(trigger: burstKey, palette: Self.palette) }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "trophy.fill").font(.system(size: 13, weight: .bold))
                        Text("\(summary.prs.count) NEW \(summary.prs.count == 1 ? "PR" : "PRS")")
                            .font(.custom(DRFont.mono, size: 11)).tracking(0.8)
                    }
                    .foregroundStyle(DRColor.prInk)
                    ForEach(summary.prs, id: \.exerciseName) { pr in
                        HStack {
                            Text(pr.exerciseName).font(.custom(DRFont.body, size: 15).weight(.semibold))
                                .foregroundStyle(DRColor.prInk)
                            Spacer()
                            Text("\(LiveWorkoutFormat.weight(pr.weight))lb × \(pr.reps)")
                                .font(.custom(DRFont.mono, size: 13)).foregroundStyle(DRColor.prInk)
                            Text("▲ \(LiveWorkoutFormat.weight(pr.deltaLb))lb")
                                .font(.custom(DRFont.mono, size: 12).weight(.bold))
                                .foregroundStyle(DRColor.prInk)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(DRColor.pr)
            .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
            .drShadow(.hard)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(summary.prs.count) new personal records. Tap to replay celebration.")
    }

    private func recapCard(_ recap: WorkoutSummary.Recap) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(recap.name).font(.custom(DRFont.display, size: 16).weight(.bold))
                    .foregroundStyle(DRColor.text)
                Spacer()
                Text("\(recap.sets.count) \(recap.sets.count == 1 ? "set" : "sets")")
                    .font(.custom(DRFont.mono, size: 10)).tracking(0.6)
                    .foregroundStyle(DRColor.textMuted)
            }
            FlowChips(sets: recap.sets)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }

    static let palette: [Color] = [
        DRColor.primary, DRColor.accentOchre, DRColor.accentTeal,
        DRColor.readinessStrained, DRColor.success,
    ]
}

// Simple wrapping row of set chips.
private struct FlowChips: View {
    let sets: [WorkoutSummary.RecapSet]
    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 76), spacing: 8)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(sets) { s in
                HStack(spacing: 2) {
                    Text("\(LiveWorkoutFormat.weight(s.weight))")
                    Text("×").foregroundStyle(DRColor.textMuted)
                    Text("\(s.reps)")
                }
                .font(.custom(DRFont.mono, size: 12).weight(.semibold)).monospacedDigit()
                .foregroundStyle(s.isPR ? DRColor.prInk : DRColor.text)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(s.isPR ? DRColor.pr : DRColor.bg)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: 1))
            }
        }
    }
}

// Palette-block burst — 18 blocks radiate out over 900ms, then fade.
private struct Burst: View {
    let trigger: Int
    let palette: [Color]
    @State private var fired = false

    var body: some View {
        ZStack {
            ForEach(0..<18, id: \.self) { i in
                let angle = Double(i) / 18 * 2 * .pi
                Rectangle()
                    .fill(palette[i % palette.count])
                    .frame(width: 9, height: 9)
                    .offset(x: fired ? cos(angle) * 120 : 0,
                            y: fired ? sin(angle) * 120 - 24 : 0)
                    .rotationEffect(.degrees(fired ? Double((i % 5) - 2) * 140 : 0))
                    .opacity(fired ? 0 : 1)
            }
        }
        .allowsHitTesting(false)
        .onAppear { replay() }
        .onChange(of: trigger) { _, _ in replay() }
    }

    private func replay() {
        fired = false
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)) { fired = true }
    }
}
```

- [ ] **Step 3: Commit**

```bash
git add ios/SyncFit/SyncFit/Views/Workout/ExercisePicker.swift ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift
git commit -m "feat(ios): ExercisePicker (history + free-text) + WorkoutSummaryView with burst"
```

---

### Task 8: LiveWorkoutView (large-sheet surface)

Authored fresh (adapts the staged cover scaffold to the sheet, wires the keypad/picker/summary, and consolidates all modals into one `.sheet`). Do **not** copy the staged `LiveWorkoutView.swift` — it redefines `DRHapticBridge` and targets a cover.

**Files:**
- Create: `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift`

- [ ] **Step 1: Create the view**

Create `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift`:

```swift
// ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
// The live session, presented as a large sheet over Home. Composes
// DRStepper/DRButton/DRConfirmSheet over the WorkoutDraft. Dismissing
// the sheet = minimize (draft kept); discard is explicit.

import SwiftUI

struct LiveWorkoutView: View {
    @ObservedObject var draft: WorkoutDraft

    var onMinimize: () -> Void
    var onDiscard: () -> Void
    var onSubmit: () async -> WorkoutSummary?
    var loadExercises: () async -> [String]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var modal: Modal?
    @State private var submitting = false
    @State private var summary: WorkoutSummary?
    @State private var submitError: String?

    // One consolidated sheet source (multiple `.sheet` modifiers on one view
    // are unreliable; the summary uses a separate `.fullScreenCover`).
    private enum Modal: Identifiable {
        case finish, discard
        case picker(swap: UUID?)
        case keypad(KeypadBox)
        var id: String {
            switch self {
            case .finish: return "finish"
            case .discard: return "discard"
            case .picker(let s): return "picker-\(s?.uuidString ?? "new")"
            case .keypad(let b): return "keypad-\(b.id)"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            grabber
            header
            progressMeter
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach($draft.exercises) { $ex in
                        ExerciseBlock(
                            exercise: $ex,
                            onAddSet: { draft.addSet(to: ex.id) },
                            onRemoveSet: { draft.removeLastSet(from: ex.id) },
                            onSwap: { modal = .picker(swap: ex.id) },
                            onRemove: { draft.removeExercise(ex.id) },
                            raiseKeypad: raiseKeypad
                        )
                    }
                    if draft.exercises.isEmpty {
                        Text("Empty workout — add your first lift below.")
                            .font(.custom(DRFont.body, size: 14))
                            .foregroundStyle(DRColor.textMuted)
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                    }
                    addLiftButton
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
            finishFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DRColor.bgIos)
        .presentationDetents([.fraction(0.92)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(16)
        .sheet(item: $modal) { sheetContent($0) }
        .fullScreenCover(item: $summary) { s in
            WorkoutSummaryView(summary: s) {
                summary = nil
                onMinimize()
            }
        }
        .alert("Couldn't submit",
               isPresented: Binding(get: { submitError != nil },
                                    set: { if !$0 { submitError = nil } })) {
            Button("OK", role: .cancel) { submitError = nil }
        } message: { Text(submitError ?? "") }
    }

    // MARK: chrome

    private var grabber: some View {
        Capsule().fill(DRColor.textMuted.opacity(0.55))
            .frame(width: 36, height: 4).padding(.top, DRSpace.s2)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(draft.title)
                    .font(.custom(DRFont.display, size: 24).weight(.heavy))
                    .foregroundStyle(DRColor.text)
                Text([draft.modality.isEmpty ? "freestyle" : draft.modality, "today"]
                        .joined(separator: " · ").uppercased())
                    .font(.custom(DRFont.mono, size: 10.5)).tracking(0.84)
                    .foregroundStyle(DRColor.textMuted)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                chipButton("chevron.down", label: "minimize", action: onMinimize)
                chipButton("ellipsis", label: "options") { modal = .discard }
            }
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 12)
    }

    private func chipButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                .foregroundStyle(DRColor.rule)
                .frame(width: 34, height: 34)
                .background(DRColor.surface)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                .drShadow(.hardSm)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var progressMeter: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                let frac = draft.totalSets == 0 ? 0 : CGFloat(draft.completedSets) / CGFloat(draft.totalSets)
                ZStack(alignment: .leading) {
                    Rectangle().fill(DRColor.surfaceSunken)
                    Rectangle().fill(DRColor.readinessPrimed).frame(width: geo.size.width * frac)
                }
                .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: 1))
            }
            .frame(height: 6)
            Text("\(draft.completedSets)/\(draft.totalSets) sets")
                .font(.custom(DRFont.mono, size: 11)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted).fixedSize()
        }
        .padding(.horizontal, 18).padding(.bottom, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: DRDuration.base), value: draft.completedSets)
    }

    private var addLiftButton: some View {
        Button { modal = .picker(swap: nil) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text("Add lift").font(.custom(DRFont.body, size: 14).weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(15)
            .foregroundStyle(DRColor.rule)
            .overlay(Rectangle().strokeBorder(DRColor.rule,
                style: StrokeStyle(lineWidth: DRRule.width, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }

    private var finishFooter: some View {
        Button { modal = .finish } label: {
            HStack(spacing: DRSpace.s2) {
                if submitting { DRLoader(size: 18, tint: .white) }
                else { Image(systemName: "flag.fill").font(.system(size: 17, weight: .semibold)) }
                Text(submitting ? "Submitting…" : "Finish workout")
            }
        }
        .buttonStyle(DRButtonStyle(variant: .primary, size: .cta, fullWidth: true))
        .disabled(!draft.canFinish || submitting)
        .opacity(draft.canFinish ? 1 : 0.4)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(DRColor.surface
            .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
            .ignoresSafeArea(edges: .bottom))
    }

    // MARK: modal routing

    @ViewBuilder
    private func sheetContent(_ m: Modal) -> some View {
        switch m {
        case .finish:
            DRConfirmSheet(
                variant: .proceed, systemImage: "flag.fill",
                title: "Finish this workout?",
                message: "\(draft.completedSets) of \(draft.totalSets) sets logged · \(draft.title). We'll save and sync it.",
                confirmTitle: "Finish & submit",
                onConfirm: {
                    modal = nil
                    Task {
                        submitting = true
                        let result = await onSubmit()
                        submitting = false
                        if let result { summary = result }
                        else { submitError = "Check your connection and try again." }
                    }
                },
                onCancel: { modal = nil })
        case .discard:
            DRConfirmSheet(
                variant: .danger, systemImage: "trash",
                title: "Discard this workout?",
                message: "\(draft.title) · \(draft.completedSets) logged sets. This can't be undone.",
                confirmTitle: "Discard workout",
                onConfirm: { modal = nil; onDiscard() },
                onCancel: { modal = nil })
        case .picker(let swapID):
            ExercisePicker(
                isSwap: swapID != nil,
                loadExercises: loadExercises,
                onPick: { name in
                    if let id = swapID { draft.swapExercise(id, toName: name, category: nil) }
                    else { draft.addExercise(name: name, category: nil) }
                })
        case .keypad(let box):
            NumericKeypad(field: box.field, initial: box.initial, onCommit: box.commit)
        }
    }

    private func raiseKeypad(_ field: KeypadField, _ current: Double, _ commit: @escaping (Double) -> Void) {
        modal = .keypad(KeypadBox(field: field, initial: current, commit: commit))
    }
}

// Boxes the keypad context so it can ride in the Modal enum.
struct KeypadBox: Identifiable {
    let id = UUID()
    let field: KeypadField
    let initial: Double
    let commit: (Double) -> Void
}

// MARK: - Exercise block

private struct ExerciseBlock: View {
    @Binding var exercise: DraftExercise
    var onAddSet: () -> Void
    var onRemoveSet: () -> Void
    var onSwap: () -> Void
    var onRemove: () -> Void
    var raiseKeypad: (KeypadField, Double, @escaping (Double) -> Void) -> Void

    private var targetLine: String {
        guard let t = exercise.target else { return "no target · freestyle" }
        let w = t.weight == 0 ? "" : " · \(LiveWorkoutFormat.weight(t.weight))lb"
        return "target \(t.sets)×\(t.reps)\(w)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name).font(.custom(DRFont.display, size: 17).weight(.bold))
                        .foregroundStyle(DRColor.text)
                    Text(targetLine.uppercased())
                        .font(.custom(DRFont.mono, size: 10)).tracking(0.6)
                        .foregroundStyle(DRColor.textMuted)
                }
                Spacer(minLength: 10)
                Menu {
                    Button { onSwap() } label: { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") }
                    Button(role: .destructive) { onRemove() } label: { Label("Remove lift", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DRColor.textMuted).frame(width: 30, height: 30)
                }
            }
            .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 10)

            HStack(spacing: 8) {
                Text("SET").frame(width: 30, alignment: .leading)
                Text("WEIGHT").frame(maxWidth: .infinity)
                Text("REPS").frame(maxWidth: .infinity)
                Text("DONE").frame(width: 44)
            }
            .font(.custom(DRFont.mono, size: 9).weight(.semibold)).tracking(0.9)
            .foregroundStyle(DRColor.textMuted)
            .padding(.horizontal, 14).padding(.bottom, 6)

            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { idx, $set in
                SetRow(index: idx, set: $set, raiseKeypad: raiseKeypad)
            }

            HStack {
                Button(action: onAddSet) { footLabel("plus", "Add set", muted: false) }.buttonStyle(.plain)
                Spacer()
                Button(action: onRemoveSet) { footLabel("minus", "Remove set", muted: true) }
                    .buttonStyle(.plain).disabled(exercise.sets.count <= 1)
            }
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }

    private func footLabel(_ symbol: String, _ text: String, muted: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
            Text(text.uppercased()).font(.custom(DRFont.mono, size: 11).weight(.semibold)).tracking(0.8)
        }
        .foregroundStyle(muted ? DRColor.textMuted : DRColor.primary)
    }
}

// MARK: - Set row

private struct SetRow: View {
    let index: Int
    @Binding var set: DraftSet
    var raiseKeypad: (KeypadField, Double, @escaping (Double) -> Void) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.custom(DRFont.display, size: 15).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted).frame(width: 30, alignment: .leading)

            DRStepper(value: $set.weight, unit: "lbs", step: 5, range: 0...905,
                      format: { $0 == 0 ? "BW" : LiveWorkoutFormat.weight($0) }) {
                raiseKeypad(.weight, set.weight) { set.weight = $0 }
            }

            DRStepper(value: Binding(get: { Double(set.reps) },
                                     set: { set.reps = Int($0) }),
                      unit: "reps", step: 1, range: 1...99) {
                raiseKeypad(.reps, Double(set.reps)) { set.reps = Int($0.rounded()) }
            }

            Button {
                set.done.toggle()
                if set.done { DRHapticBridge.impactLight() }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: DRRadius.chip)
                        .fill(set.done ? DRColor.readinessPrimed : DRColor.bg)
                        .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                            .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                    if set.done {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain).frame(width: 44)
            .accessibilityLabel(set.done ? "mark set incomplete" : "mark set complete")
        }
        .padding(.horizontal, 14).frame(minHeight: 52)
        .background(set.done ? DRColor.readinessPrimed.opacity(0.07) : DRColor.surface)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .top)
    }
}

// MARK: - Format helper

enum LiveWorkoutFormat {
    /// Trim ".0" on integer weights — matches PlanDetailCard.formatPrescription.
    static func weight(_ w: Double) -> String {
        w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
    }
}
```

- [ ] **Step 2: Commit**

```bash
git add ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
git commit -m "feat(ios): LiveWorkoutView large-sheet surface (steppers, keypad, picker, summary)"
```

---

### Task 9: ResumeBar

**Files:**
- Create: `ios/SyncFit/SyncFit/Views/Home/ResumeBar.swift` (staged copy)

- [ ] **Step 1: Drop in the staged ResumeBar**

```bash
cd ios/SyncFit/SyncFit
cp ../../../docs/superpowers/handoff/2026-05-30-live-workout/starters/ResumeBar.swift Views/Home/ResumeBar.swift
```

This file is complete as staged (ink bar, pulsing primed dot, mono progress, primary Resume; Reduce-Motion aware). It depends only on `WorkoutDraft` + the tokens.

- [ ] **Step 2: Commit**

```bash
git add ios/SyncFit/SyncFit/Views/Home/ResumeBar.swift
git commit -m "feat(ios): ResumeBar home affordance"
```

---

### Task 10: Home wiring — Start CTA, empty-workout button, resume bar, sheet, scenePhase save

**Files:**
- Modify: `ios/SyncFit/SyncFit/Views/Home/PlanDetailCard.swift`
- Modify: `ios/SyncFit/SyncFit/Views/HomeView.swift`

- [ ] **Step 1: Add a Start CTA to PlanDetailCard**

In `PlanDetailCard.swift`, change the struct's stored properties + add the CTA. Replace the property declaration `let day: ResolvedDay` with:

```swift
    let day: ResolvedDay
    var workoutActive: Bool = false
    var onStart: (() -> Void)? = nil
```

Then, inside `sessionBody(_:)`, after the exercises `VStack { … }.padding(.top, 11)` block (the end of the exercise list, before the closing brace of `sessionBody`), add the CTA:

```swift
        if let onStart {
            Button(action: onStart) {
                HStack(spacing: DRSpace.s2) {
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                    Text(workoutActive ? "Workout in progress" : "Start workout")
                }
            }
            .buttonStyle(DRButtonStyle(variant: .primary, size: .cta, fullWidth: true))
            .disabled(workoutActive)
            .opacity(workoutActive ? 0.4 : 1)
            .padding(.top, 14)
        }
```

(The defaulted `workoutActive`/`onStart` keep the existing `#Preview` calls compiling unchanged.)

- [ ] **Step 2: Wire HomeView — state, sheet, resume bar, scenePhase**

In `HomeView.swift`:

(a) Add state + scenePhase near the other `@State`s at the top of the struct:

```swift
    @State private var showWorkout = false
    @Environment(\.scenePhase) private var scenePhase
```

(b) Replace the session-day branch in `content` (the `else if let r = resolved { … }` block) so the plan card gets the Start wiring and the empty-workout button appears:

```swift
        } else if let r = resolved {
            sectionLabel("This week")
            WeekStrip(days: r.days, todayDow: r.todayDow, selectedDow: $selectedDow)
            sectionLabel(dayLabel(r: r))
            PlanDetailCard(
                day: r.days[selectedDow],
                workoutActive: session.activeDraft != nil,
                onStart: startCTA(for: r.days[selectedDow])
            )
            if session.activeDraft == nil {
                Button {
                    session.startEmpty()
                    showWorkout = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                        Text("Start an empty workout").font(.custom(DRFont.body, size: 14).weight(.semibold))
                    }
                    .foregroundStyle(DRColor.link)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity).padding(.top, 6)
            }
        }
```

(c) Add a helper that returns the Start closure only for session days (rest days get no CTA):

```swift
    private func startCTA(for day: ResolvedDay) -> (() -> Void)? {
        guard case .session(let p) = day else { return nil }
        return {
            session.startFromPlan(p)
            showWorkout = true
        }
    }
```

(d) Attach the resume bar, the workout sheet, and the background-save to the `ScrollView` in `body`. Add these modifiers to the `ScrollView { … }` (alongside `.background`, `.refreshable`, etc.):

```swift
            .safeAreaInset(edge: .bottom) {
                if let draft = session.activeDraft {
                    ResumeBar(draft: draft) { showWorkout = true }
                }
            }
            .sheet(isPresented: $showWorkout) {
                if let draft = session.activeDraft {
                    LiveWorkoutView(
                        draft: draft,
                        onMinimize: { showWorkout = false; session.saveDraftNow() },
                        onDiscard: { showWorkout = false; session.discardDraft() },
                        onSubmit: { await session.submitWorkout() },
                        loadExercises: { await session.loadExerciseNames() }
                    )
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { session.saveDraftNow() }
            }
```

> Resume detail: when `submitWorkout()` succeeds it sets `activeDraft = nil`; the summary is presented by `LiveWorkoutView`'s own `.fullScreenCover`, and its Done handler calls `onMinimize` → `showWorkout = false`, returning to Home with the resume bar gone and the Start CTA re-enabled.

- [ ] **Step 3: Commit**

```bash
git add ios/SyncFit/SyncFit/Views/Home/PlanDetailCard.swift ios/SyncFit/SyncFit/Views/HomeView.swift
git commit -m "feat(ios): Home Start CTA + empty-workout + resume bar + workout sheet"
```

---

### Task 11: Regenerate, full build + test, gate

**Files:** none (verification)

- [ ] **Step 1: Regenerate the Xcode project**

```bash
cd ios/SyncFit && xcodegen generate
```

- [ ] **Step 2: Full build + test via the ios-build-checker subagent**

Dispatch the `ios-build-checker` subagent to run the suite and surface only errors/failures. Equivalent command:
`xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`
Expected: build succeeds; all tests pass (`WorkoutDraftTests`, `WorkoutDraftStoreTests`, `APIClientTests`, plus the existing suite). Fix any compile errors surfaced (SwiftUI type-inference in `WorkoutSummaryView`/`LiveWorkoutView` is the likeliest culprit — break up large `body` expressions into computed subviews if the compiler times out).

- [ ] **Step 3: Manual smoke (optional but recommended)**

With the web app running (`npm run dev`) and a paired simulator: Start workout → tick a set → minimize → resume → finish & submit → confirm the summary shows server PRs → confirm the workout appears in the web `/progress` page. Then Start → discard → confirm the draft is gone after relaunch.

- [ ] **Step 4: Commit any build fixups**

```bash
git add -A && git commit -m "fix(ios): live workout build fixups" || echo "nothing to commit"
```

---

## Self-review notes (coverage)

- Spec "recipe vendoring" → Task 1 (incl. `DRHapticBridge.impactLight()` dedupe + `DRLoader` + asset). "WorkoutDraft + autosave" → Tasks 2, 5 (debounced sink + `saveDraftNow` on minimize/background). "large-sheet surface, dismiss = minimize" → Task 8 (`.presentationDetents([.fraction(0.92)])`, `onMinimize`) + Task 10 (`.sheet(isPresented:)`, resume bar). "stepper + keypad" → Task 6 + Task 8 `raiseKeypad`. "history picker + free-text" → Task 7 `ExercisePicker` + Task 5 `loadExerciseNames`. "summary + burst, Reduce-Motion" → Task 7 (`Burst`, `reduceMotion` gate, replay-on-tap). "DRLoader on Finish" → Task 8 footer. "Home Start CTA / empty / resume bar" → Tasks 9, 10. "submit server-authoritative PRs, keep draft on failure, 401 → unpair" → Task 5 `submitWorkout`. "APIClient submitLog/listExercises" → Task 4 (folded in, not the staged extension).
- No placeholders: every step has concrete code/commands; verbatim files are `cp`-ed from committed staged sources.
- Type consistency: `KeypadField`/`KeypadBox` (Task 6/8), `raiseKeypad` signature identical across `LiveWorkoutView`→`ExerciseBlock`→`SetRow`, `WorkoutSummary(draft:response:)` init (Task 7) matches `submitWorkout` call site (Task 5), `LiveWorkoutFormat.weight` defined once (Task 8) and consumed by Tasks 6/7, `DRHapticBridge` defined once (Task 1) and consumed by Task 8.
- Cross-plan dependency: `WorkoutLog`/`WorkoutLogResponse` JSON (Task 2/4) match the web `WorkoutLogSchema` + response (`{ id, prs }`) from the web-api plan.
```
