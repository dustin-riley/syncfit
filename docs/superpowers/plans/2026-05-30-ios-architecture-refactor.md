# iOS Architecture Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restructure the SyncFit iOS companion into a feature-first layout with a fenced design system, and split the `AppSession` god-object into three `@Observable` feature stores over a shared authenticated-API layer — with no change to runtime behavior.

**Architecture:** Feature-first folders (`App/`, `DesignSystem/`, `Core/`, `Features/{Pairing,Home,Plan,Workout,HealthSync}/`). A `Backend` protocol (impl'd by `APIClient` and the new `AuthedAPI`) removes the duplicated inline `APIClient` constructions and centralizes 401 handling at one `AuthedAPI.onUnauthorized = { session.clearToken() }` chokepoint. `AppSession` becomes `SessionStore` + `PlanStore` + `WorkoutStore`, injected via the SwiftUI environment. `WorkoutDraft` stays an `ObservableObject` (its Combine autosave is kept intact).

**Tech Stack:** Swift 5.9, SwiftUI (iOS 17 target), Observation framework (`@Observable`), Combine (draft autosave), XcodeGen, XCTest.

**Source of truth:** `docs/superpowers/specs/2026-05-30-ios-architecture-refactor-design.md`

**Working directory for all commands:** `ios/SyncFit/` unless stated otherwise.

**Verification at every task boundary:** regenerate the project and run the suite via the `ios-build-checker` subagent (keeps multi-thousand-line `xcodebuild` output out of the session):
- Regenerate: `cd ios/SyncFit && xcodegen generate`
- Test: `xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`

(If `iPhone 17 Pro` is unavailable, pick any installed simulator from `xcrun simctl list devices available`.)

---

## Task 1: Folder reorg + design-system fence

Pure file moves into the target taxonomy + fixing the stale `../tokens/Tokens.swift` comment references. No code logic changes. `project.yml` globs `- path: SyncFit` with `createIntermediateGroups: true`, so moving files inside `SyncFit/` needs only `xcodegen generate` — **no `project.yml` edits**. SyncFit is a single Swift module, so moving files touches zero `import` statements and all tests keep passing.

**Files (moves, via `git mv`):**

- `App/`: `SyncFitApp.swift`, `Config.swift`, and `Views/RootView.swift` → `App/RootView.swift`
- `DesignSystem/`: `Tokens.swift` + all of `Components/DR*.swift` (flatten `Components/` away: `DRButton`, `DRCard`, `DRHaptic`, `DRLoader`, `DRNumericKeypad`, `DRSheet`, `DRStepper`, `DRText`)
- `Core/Net/`: `Net/APIClient.swift`
- `Core/Keychain/`: `Keychain/KeychainStore.swift`
- `Features/Pairing/`: `Views/PairingView.swift`, `Net/PairingClient.swift`, `Models/PairResponse.swift`
- `Features/Home/`: `Views/HomeView.swift`, `Views/Home/ResumeBar.swift`, `Views/Home/WeekStrip.swift`, `Views/Home/PlanDetailCard.swift`
- `Features/Plan/`: `Models/PlanWeek.swift`, `Plan/PlanResolver.swift`, `Plan/PlanCache.swift`
- `Features/Workout/`: `Workout/WorkoutDraft.swift`, `Views/Workout/LiveWorkoutView.swift`, `Views/Workout/WorkoutSummaryView.swift`, `Views/Workout/ExercisePicker.swift`
- `Features/HealthSync/`: `Views/PermissionView.swift`, `Health/HealthKitClient.swift`, `Health/HealthKitReading.swift`, `Health/MetricPicker.swift`, `Coordinator/SyncCoordinator.swift`, `Models/HealthMetricUpload.swift`

After moves, these directories are empty and should be gone: `Components/`, `Views/`, `Views/Home/`, `Views/Workout/`, `Net/`, `Keychain/`, `Plan/`, `Workout/`, `Health/`, `Coordinator/`, `Models/`.

- [ ] **Step 1: Create the new directory skeleton and move files**

Run from `ios/SyncFit/SyncFit/`:

```bash
cd ios/SyncFit/SyncFit
mkdir -p App DesignSystem Core/Net Core/Keychain \
  Features/Pairing Features/Home Features/Plan Features/Workout Features/HealthSync

git mv SyncFitApp.swift Config.swift App/
git mv Views/RootView.swift App/
git mv Tokens.swift DesignSystem/
git mv Components/*.swift DesignSystem/
git mv Net/APIClient.swift Core/Net/
git mv Keychain/KeychainStore.swift Core/Keychain/
git mv Views/PairingView.swift Net/PairingClient.swift Models/PairResponse.swift Features/Pairing/
git mv Views/HomeView.swift Views/Home/ResumeBar.swift Views/Home/WeekStrip.swift Views/Home/PlanDetailCard.swift Features/Home/
git mv Models/PlanWeek.swift Plan/PlanResolver.swift Plan/PlanCache.swift Features/Plan/
git mv Workout/WorkoutDraft.swift Views/Workout/LiveWorkoutView.swift Views/Workout/WorkoutSummaryView.swift Views/Workout/ExercisePicker.swift Features/Workout/
git mv Views/PermissionView.swift Features/HealthSync/
git mv Health/HealthKitClient.swift Health/HealthKitReading.swift Health/MetricPicker.swift Features/HealthSync/
git mv Coordinator/SyncCoordinator.swift Features/HealthSync/
git mv Models/HealthMetricUpload.swift Features/HealthSync/

# Remove the now-empty old directories
rmdir Components Views/Home Views/Workout Views Net Keychain Plan Workout Health Coordinator Models
```

- [ ] **Step 2: Fix the stale design-system path comments**

The `DesignSystem/DR*.swift` headers reference `../tokens/Tokens.swift`. After the move, `Tokens.swift` is a sibling. Update every occurrence:

Run:
```bash
cd ios/SyncFit/SyncFit/DesignSystem
grep -rl "../tokens/Tokens.swift" .
```
Expected: lists `DRButton.swift`, `DRCard.swift`, `DRText.swift`, and any other DR file referencing it.

For each listed file, replace the comment substring `../tokens/Tokens.swift` with `Tokens.swift` (same-directory sibling). Example for `DRButton.swift`:

```
// DRTapTarget from ../tokens/Tokens.swift, and DRText for the label.
```
becomes
```
// DRTapTarget from Tokens.swift, and DRText for the label.
```

- [ ] **Step 3: Regenerate the Xcode project**

Run:
```bash
cd ios/SyncFit && xcodegen generate
```
Expected: `Created project at .../SyncFit.xcodeproj` with no errors.

- [ ] **Step 4: Build + test (no behavior change)**

Use the `ios-build-checker` subagent to run the suite (see "Verification" above).
Expected: build succeeds; all existing tests pass (13 test files, unchanged).

- [ ] **Step 5: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "refactor(ios): feature-first folder taxonomy + fenced design system

Move all sources into App/DesignSystem/Core/Features without code changes;
fix stale ../tokens/Tokens.swift comment refs. No behavior change.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 2: Extract `UserDefaultsStore` into `Core/Persistence`

`UserDefaultsStore` (a shared protocol used by both `PlanCache` and `WorkoutDraftStore`) currently lives inside `Features/Plan/PlanCache.swift`. Move it to `Core/` so it reads as shared infrastructure rather than plan-specific.

**Files:**
- Create: `ios/SyncFit/SyncFit/Core/Persistence/UserDefaultsStore.swift`
- Modify: `ios/SyncFit/SyncFit/Features/Plan/PlanCache.swift` (remove the protocol + conformance)

- [ ] **Step 1: Create the extracted file**

Create `ios/SyncFit/SyncFit/Core/Persistence/UserDefaultsStore.swift`:

```swift
import Foundation

/// The narrow slice of `UserDefaults` that the on-disk caches depend on, so they
/// can be unit-tested against an in-memory double. `UserDefaults` conforms as-is.
protocol UserDefaultsStore {
    func data(forKey key: String) -> Data?
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: UserDefaultsStore {}
```

- [ ] **Step 2: Remove the protocol + conformance from `PlanCache.swift`**

In `ios/SyncFit/SyncFit/Features/Plan/PlanCache.swift`, delete lines 3–10 (the `protocol UserDefaultsStore { … }` block and the `extension UserDefaults: UserDefaultsStore {}` line), leaving `import Foundation` followed directly by `struct PlanCache {`.

- [ ] **Step 3: Regenerate + build + test**

```bash
cd ios/SyncFit && xcodegen generate
```
Then run the suite via `ios-build-checker`.
Expected: build succeeds; `PlanCacheTests` and `WorkoutDraftStoreTests` (which reference `UserDefaultsStore`) still pass.

- [ ] **Step 4: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "refactor(ios): move UserDefaultsStore protocol to Core/Persistence

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 3: `Backend` protocol + `AuthedAPI` (TDD)

Introduce the auth layer. `Backend` declares the three request/response endpoints the feature stores call. `APIClient` already implements all three (same signatures), so it conforms via an empty extension. `AuthedAPI` is the production conformer: it builds an `APIClient` per call from a token provider and routes any 401 to a callback before rethrowing.

**Files:**
- Create: `ios/SyncFit/SyncFit/Core/Net/Backend.swift`
- Create: `ios/SyncFit/SyncFit/Core/Net/AuthedAPI.swift`
- Test: `ios/SyncFit/SyncFitTests/AuthedAPITests.swift`

- [ ] **Step 1: Write the failing test**

Create `ios/SyncFit/SyncFitTests/AuthedAPITests.swift`. (`StubURLProtocol` is the existing shared test helper used by `APIClientTests`/`SyncCoordinatorTests`.)

```swift
import XCTest
@testable import SyncFit

final class AuthedAPITests: XCTestCase {

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(StubURLProtocol.self)
        StubURLProtocol.handler = nil
    }
    override func tearDown() {
        URLProtocol.unregisterClass(StubURLProtocol.self)
        super.tearDown()
    }

    private func makeAPI(token: String? = "tok",
                         onUnauthorized: @escaping () -> Void = {}) -> AuthedAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return AuthedAPI(
            baseURL: URL(string: "http://test.local")!,
            tokenProvider: { token },
            onUnauthorized: onUnauthorized,
            session: URLSession(configuration: config))
    }

    func testGetPlanWeekDecodesOn200() async throws {
        StubURLProtocol.handler = { req in
            let body = #"{"days":[]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let api = makeAPI()
        let week = try await api.getPlanWeek()
        XCTAssertEqual(week.days.count, 0)
    }

    func test401FiresOnUnauthorizedAndRethrows() async {
        var fired = false
        StubURLProtocol.handler = { req in
            (HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let api = makeAPI(onUnauthorized: { fired = true })
        do {
            _ = try await api.getPlanWeek()
            XCTFail("expected throw")
        } catch APIClientError.unauthorized {
            XCTAssertTrue(fired, "onUnauthorized must fire on 401")
        } catch {
            XCTFail("expected .unauthorized, got \(error)")
        }
    }

    func testMissingTokenFiresOnUnauthorized() async {
        var fired = false
        let api = makeAPI(token: nil, onUnauthorized: { fired = true })
        do {
            _ = try await api.getPlanWeek()
            XCTFail("expected throw")
        } catch APIClientError.unauthorized {
            XCTAssertTrue(fired)
        } catch {
            XCTFail("expected .unauthorized, got \(error)")
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run the suite via `ios-build-checker`.
Expected: compile failure — `cannot find 'AuthedAPI' in scope`.

- [ ] **Step 3: Create `Backend.swift`**

Create `ios/SyncFit/SyncFit/Core/Net/Backend.swift`:

```swift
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
```

- [ ] **Step 4: Create `AuthedAPI.swift`**

Create `ios/SyncFit/SyncFit/Core/Net/AuthedAPI.swift`:

```swift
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
```

- [ ] **Step 5: Run the test to verify it passes**

Run the suite via `ios-build-checker` (regenerate first: `cd ios/SyncFit && xcodegen generate`).
Expected: `AuthedAPITests` all pass; existing tests unaffected.

- [ ] **Step 6: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "feat(ios): Backend protocol + AuthedAPI auth layer

Single token-managing wrapper over APIClient that centralizes 401 handling.
Not yet wired into the app (AppSession still drives behavior).

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 4: `SessionStore` (`@Observable`, TDD)

Extract `AppSession`'s identity/health/sync responsibilities into a standalone `@Observable` store. This file is created but not yet referenced — `AppSession` keeps driving the app until Task 7.

**Files:**
- Create: `ios/SyncFit/SyncFit/Features/HealthSync/SessionStore.swift`
- Test: `ios/SyncFit/SyncFitTests/SessionStoreTests.swift`

- [ ] **Step 1: Write the failing test**

Create `ios/SyncFit/SyncFitTests/SessionStoreTests.swift`:

```swift
import XCTest
@testable import SyncFit

@MainActor
final class SessionStoreTests: XCTestCase {

    private func makeKeychain() -> KeychainStore {
        KeychainStore(service: "com.dustinriley.syncfit.tests.\(UUID().uuidString)")
    }

    func testInitLoadsExistingTokenFromKeychain() {
        let kc = makeKeychain()
        try? kc.save(token: "existing")
        let store = SessionStore(health: FakeHealth(samples: []),
                                 keychain: kc)
        XCTAssertEqual(store.deviceToken, "existing")
    }

    func testRequestHealthAuthorizationUpdatesFlag() async throws {
        let store = SessionStore(health: FakeHealth(samples: []), keychain: makeKeychain())
        XCTAssertFalse(store.healthAuthorized)
        try await store.requestHealthAuthorization()
        XCTAssertTrue(store.healthAuthorized)
    }

    func testClearTokenClearsKeychainAndMemory() {
        let kc = makeKeychain()
        try? kc.save(token: "to-clear")
        let store = SessionStore(health: FakeHealth(samples: []), keychain: kc)
        XCTAssertEqual(store.deviceToken, "to-clear")
        store.clearToken()
        XCTAssertNil(store.deviceToken)
        XCTAssertNil(kc.load())
    }

    func testUnpairClearsToken() {
        let kc = makeKeychain()
        try? kc.save(token: "to-clear")
        let store = SessionStore(health: FakeHealth(samples: []), keychain: kc)
        store.unpair()
        XCTAssertNil(store.deviceToken)
        XCTAssertNil(kc.load())
    }
}
```

(`FakeHealth` already exists in `SyncCoordinatorTests.swift` and conforms to `HealthKitReading`; it is module-visible to this test.)

- [ ] **Step 2: Run the test to verify it fails**

Run the suite via `ios-build-checker`.
Expected: compile failure — `cannot find 'SessionStore' in scope`.

- [ ] **Step 3: Create `SessionStore.swift`**

Create `ios/SyncFit/SyncFit/Features/HealthSync/SessionStore.swift`:

```swift
import Foundation
import Observation

/// Owns the device identity (pairing token) and HealthKit auth + sync. The token's
/// single owner: the only type that mints (`pair`) or clears (`unpair`/`clearToken`)
/// it. `AuthedAPI.onUnauthorized` is wired to `clearToken` at the composition root.
@MainActor
@Observable
final class SessionStore {
    private(set) var healthAuthorized = false
    private(set) var deviceToken: String?
    private(set) var lastSyncedAt: Date?

    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let health: HealthKitReading
    @ObservationIgnored private let pairing: PairingClient
    @ObservationIgnored private let appTz: TimeZone

    init(health: HealthKitReading = HKHealthKitClient(),
         pairing: PairingClient = PairingClient(baseURL: Config.apiBaseURL),
         keychain: KeychainStore = KeychainStore(),
         appTz: TimeZone = Config.appTimeZone) {
        self.health = health
        self.pairing = pairing
        self.keychain = keychain
        self.appTz = appTz
        self.deviceToken = keychain.load()
        self.lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
    }

    func requestHealthAuthorization() async throws {
        healthAuthorized = try await health.requestAuthorization()
    }

    func pair(code: String, deviceName: String) async throws {
        let token = try await pairing.pair(code: code, deviceName: deviceName)
        try keychain.save(token: token)
        deviceToken = token
    }

    func unpair() { clearToken() }

    /// Clears the persisted + in-memory token, routing the app back to PairingView
    /// (RootView gates on `deviceToken == nil`). Called manually (unpair) and on any
    /// 401 (`AuthedAPI.onUnauthorized`).
    func clearToken() {
        keychain.clear()
        deviceToken = nil
    }

    func syncNow() async throws {
        guard let token = deviceToken else { return }
        // The one intentional inline APIClient construction: SyncCoordinator's contract
        // is concrete, and feeding it from the token owner here avoids a composition-root
        // retain cycle (AuthedAPI already depends on this store).
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        let coord = SyncCoordinator(health: health, api: api, appTz: appTz)
        do {
            try await coord.run()
            lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
        } catch APIClientError.unauthorized {
            clearToken()
            throw APIClientError.unauthorized
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Regenerate (`cd ios/SyncFit && xcodegen generate`) and run the suite via `ios-build-checker`.
Expected: `SessionStoreTests` pass; everything else still green.

> If the build reports a main-actor isolation error constructing `SessionStore` later in `SyncFitApp.init` (Task 7), the fix is to mark this `init` `nonisolated` — it only assigns stored properties and reads keychain/defaults. Leave it as-is for now; Task 7 calls it out.

- [ ] **Step 5: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "feat(ios): SessionStore (@Observable identity/health/sync store)

Extracted from AppSession; not yet wired. Token's single owner.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 5: `PlanStore` (`@Observable`, TDD)

Extract the weekly-plan fetch/cache/status responsibility. Depends on `Backend` (injected) + `PlanCache` + a `tokenProvider` closure.

**Files:**
- Create: `ios/SyncFit/SyncFit/Features/Plan/PlanStore.swift`
- Test: `ios/SyncFit/SyncFitTests/PlanStoreTests.swift`

- [ ] **Step 1: Write the failing test**

Create `ios/SyncFit/SyncFitTests/PlanStoreTests.swift`:

```swift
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
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run the suite via `ios-build-checker`.
Expected: compile failure — `cannot find 'PlanStore' in scope`.

- [ ] **Step 3: Create `PlanStore.swift`**

Create `ios/SyncFit/SyncFit/Features/Plan/PlanStore.swift`:

```swift
import Foundation
import Observation

/// Owns the weekly plan: in-memory copy, fetch timestamp, fetch status, and the
/// on-disk cache. On 401 it clears its own state — `AuthedAPI.onUnauthorized` has
/// already cleared the token, which routes RootView back to PairingView.
@MainActor
@Observable
final class PlanStore {
    enum PlanFetchStatus: Equatable {
        case idle
        case loading
        case ok
        case stale(reason: String)
        case failed(reason: String)
    }

    private(set) var planWeek: PlanWeek?
    private(set) var planFetchedAt: Date?
    private(set) var planFetchStatus: PlanFetchStatus = .idle

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let cache: PlanCache
    @ObservationIgnored private let tokenProvider: () -> String?

    init(backend: Backend,
         cache: PlanCache = PlanCache(),
         tokenProvider: @escaping () -> String?) {
        self.backend = backend
        self.cache = cache
        self.tokenProvider = tokenProvider
        // Synchronous cache load so HomeView's first paint shows the last-known
        // plan with no flash.
        if let cached = cache.load() {
            planWeek = cached.week
            planFetchedAt = cached.fetchedAt
        }
    }

    func fetchPlan() async {
        guard tokenProvider() != nil else { return }
        planFetchStatus = .loading
        do {
            let week = try await backend.getPlanWeek()
            let at = Date()
            planWeek = week
            planFetchedAt = at
            planFetchStatus = .ok
            cache.save(week, fetchedAt: at)
        } catch APIClientError.unauthorized {
            clearForSignOut()
        } catch {
            let reason = Self.reasonString(from: error)
            planFetchStatus = planWeek != nil ? .stale(reason: reason) : .failed(reason: reason)
        }
    }

    func clearForSignOut() {
        cache.clear()
        planWeek = nil
        planFetchedAt = nil
        planFetchStatus = .idle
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
}
```

- [ ] **Step 4: Run the test to verify it passes**

Regenerate + run the suite via `ios-build-checker`.
Expected: `PlanStoreTests` pass; everything else green.

- [ ] **Step 5: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "feat(ios): PlanStore (@Observable plan fetch/cache/status store)

Extracted from AppSession; not yet wired. Handles its own 401 state locally.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 6: `WorkoutStore` (`@Observable`, TDD)

Extract the live-workout draft lifecycle. Depends on `Backend` + `WorkoutDraftStore` + a `planProvider` (offline exercise-name fallback) + a `tokenProvider`. `WorkoutDraft` stays an `ObservableObject`; the store keeps its Combine debounced autosave.

**Files:**
- Create: `ios/SyncFit/SyncFit/Features/Workout/WorkoutStore.swift`
- Test: `ios/SyncFit/SyncFitTests/WorkoutStoreTests.swift`

- [ ] **Step 1: Write the failing test**

Create `ios/SyncFit/SyncFitTests/WorkoutStoreTests.swift`:

```swift
import XCTest
@testable import SyncFit

@MainActor
final class WorkoutStoreTests: XCTestCase {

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

    private final class FakeBackend: Backend {
        var submitResult: Result<WorkoutLogResponse, Error> = .success(WorkoutLogResponse(id: "x", prs: []))
        var exercises: [String] = []
        var exercisesError: Error?
        func getPlanWeek() async throws -> PlanWeek { PlanWeek(days: []) }
        func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse { try submitResult.get() }
        func listExercises() async throws -> [String] {
            if let e = exercisesError { throw e }
            return exercises
        }
    }

    private func make(backend: FakeBackend = FakeBackend(),
                      token: String? = "tok",
                      plan: PlanWeek? = nil) -> WorkoutStore {
        WorkoutStore(backend: backend,
                     draftStore: WorkoutDraftStore(store: InMemoryStore()),
                     planProvider: { plan },
                     tokenProvider: { token })
    }

    func testStartEmptyCreatesDraft() {
        let store = make()
        XCTAssertNil(store.activeDraft)
        store.startEmpty()
        XCTAssertNotNil(store.activeDraft)
        XCTAssertEqual(store.activeDraft?.exercises.count, 0)
    }

    func testSubmitSuccessClearsDraftAndReturnsSummary() async {
        let backend = FakeBackend()
        backend.submitResult = .success(WorkoutLogResponse(id: "w1", prs: []))
        let store = make(backend: backend)
        store.startEmpty()
        store.activeDraft?.addExercise(name: "Squat", category: nil)
        store.activeDraft?.exercises[0].sets[0].done = true
        let outcome = await store.submitWorkout()
        guard case .success = outcome else { return XCTFail("expected .success, got \(outcome)") }
        XCTAssertNil(store.activeDraft)
    }

    func testSubmitUnauthorizedKeepsDraft() async {
        let backend = FakeBackend()
        backend.submitResult = .failure(APIClientError.unauthorized)
        let store = make(backend: backend)
        store.startEmpty()
        store.activeDraft?.addExercise(name: "Squat", category: nil)
        store.activeDraft?.exercises[0].sets[0].done = true
        let outcome = await store.submitWorkout()
        guard case .unauthorized = outcome else { return XCTFail("expected .unauthorized, got \(outcome)") }
        XCTAssertNotNil(store.activeDraft, "draft kept so the user can re-pair and resubmit")
    }

    func testLoadExerciseNamesFallsBackToPlanOnError() async {
        let backend = FakeBackend()
        backend.exercisesError = APIClientError.transport("offline")
        let plan = PlanWeek(days: [
            PlanDay(dayOfWeek: 1, title: "A", notes: "", modality: "strength",
                    exercises: [PlanExercise(id: "x", name: "Bench",
                                             targetSets: 3, targetReps: 5, targetWeight: 135)])
        ])
        let store = make(backend: backend, plan: plan)
        let names = await store.loadExerciseNames()
        XCTAssertEqual(names, ["Bench"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run the suite via `ios-build-checker`.
Expected: compile failure — `cannot find 'WorkoutStore' in scope`.

- [ ] **Step 3: Create `WorkoutStore.swift`**

Create `ios/SyncFit/SyncFit/Features/Workout/WorkoutStore.swift`:

```swift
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
            // AuthedAPI already cleared the token; keep the draft so the user can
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
```

- [ ] **Step 4: Run the test to verify it passes**

Regenerate + run the suite via `ios-build-checker`.
Expected: `WorkoutStoreTests` pass; everything else green.

- [ ] **Step 5: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "feat(ios): WorkoutStore (@Observable live-draft lifecycle store)

Extracted from AppSession; not yet wired. Keeps the Combine draft autosave.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 7: Cutover — composition root, view migration, delete `AppSession`

This is the atomic switch: wire the three stores at the composition root, repoint every view, and delete `AppSession`. The build is red mid-task (between editing `SyncFitApp` and finishing the views) and green again at the end — do all edits before building.

**Files:**
- Modify: `ios/SyncFit/SyncFit/App/SyncFitApp.swift` (rewrite)
- Modify: `ios/SyncFit/SyncFit/App/RootView.swift`
- Modify: `ios/SyncFit/SyncFit/Features/Pairing/PairingView.swift`
- Modify: `ios/SyncFit/SyncFit/Features/HealthSync/PermissionView.swift`
- Modify: `ios/SyncFit/SyncFit/Features/Home/HomeView.swift`
- Modify: `ios/SyncFit/SyncFit/Features/Workout/LiveWorkoutView.swift`
- Delete: `ios/SyncFit/SyncFit/AppSession.swift` *(note: this file did NOT move in Task 1 — it is still at `SyncFit/AppSession.swift`)*

- [ ] **Step 1: Rewrite `SyncFitApp.swift` as the composition root**

Replace the entire contents of `ios/SyncFit/SyncFit/App/SyncFitApp.swift` with:

```swift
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
```

> If `xcodebuild` reports a main-actor isolation error on the three constructions in `init()`, mark the offending store `init`s `nonisolated` (in `SessionStore`/`PlanStore`/`WorkoutStore`). They only assign stored properties and read keychain/defaults/caches, so `nonisolated` is safe. Project is Swift 5.9 (non-strict concurrency), so this is unlikely to be needed.

- [ ] **Step 2: Migrate `RootView.swift`**

In `ios/SyncFit/SyncFit/App/RootView.swift`, replace:
```swift
    @EnvironmentObject var session: AppSession
```
with:
```swift
    @Environment(SessionStore.self) private var session
```
The body is unchanged (it reads `session.healthAuthorized` and `session.deviceToken`).

- [ ] **Step 3: Migrate `PairingView.swift`**

In `ios/SyncFit/SyncFit/Features/Pairing/PairingView.swift`, replace:
```swift
    @EnvironmentObject var session: AppSession
```
with:
```swift
    @Environment(SessionStore.self) private var session
```
The `session.pair(code:deviceName:)` call site is unchanged.

- [ ] **Step 4: Migrate `PermissionView.swift`**

In `ios/SyncFit/SyncFit/Features/HealthSync/PermissionView.swift`, replace:
```swift
    @EnvironmentObject var session: AppSession
```
with:
```swift
    @Environment(SessionStore.self) private var session
```
The `session.requestHealthAuthorization()` call site is unchanged.

- [ ] **Step 5: Migrate `HomeView.swift`**

In `ios/SyncFit/SyncFit/Features/Home/HomeView.swift`:

(a) Replace the environment declaration:
```swift
    @EnvironmentObject var session: AppSession
```
with the three stores:
```swift
    @Environment(SessionStore.self) private var session
    @Environment(PlanStore.self) private var plan
    @Environment(WorkoutStore.self) private var workout
```

(b) Repoint the call sites. Apply each substitution (plan-owned and workout-owned reads move off `session`; `syncNow`/`lastSyncedAt`/`unpair` stay on `session`):

- `session.planWeek` → `plan.planWeek` (occurs in `resolved`, `content`, and the `days.isEmpty` check)
- `session.planFetchStatus` → `plan.planFetchStatus` (the `staleBanner` guard and the `content` switch)
- `session.planFetchedAt` → `plan.planFetchedAt`
- `session.fetchPlan()` → `plan.fetchPlan()` (in `.refreshable` and `.task`)
- `session.activeDraft` → `workout.activeDraft`
- `session.startEmpty()` → `workout.startEmpty()`
- `session.startFromPlan(p)` → `workout.startFromPlan(p)`
- `session.saveDraftNow()` → `workout.saveDraftNow()`
- `session.discardDraft()` → `workout.discardDraft()`
- `session.submitWorkout()` → `workout.submitWorkout()`
- `session.loadExerciseNames()` → `workout.loadExerciseNames()`

(c) The "Unpair this device" menu button currently calls `session.unpair()`. Plan-clearing moved out of `unpair`, so the view now coordinates both stores. Replace:
```swift
                    Button("Unpair this device", role: .destructive) {
                        session.unpair()
                    }
```
with:
```swift
                    Button("Unpair this device", role: .destructive) {
                        session.unpair()
                        plan.clearForSignOut()
                    }
```

(d) `session.syncNow()` (in the toolbar sync button) and `session.lastSyncedAt` stay on `session` — no change.

(e) Fix the one stale comment that names the old type. In the `.onAppear` block, replace:
```swift
                // Cache-hit case: planWeek is already set from AppSession.init
```
with:
```swift
                // Cache-hit case: planWeek is already set from PlanStore.init
```

- [ ] **Step 6: Migrate `LiveWorkoutView.swift`**

In `ios/SyncFit/SyncFit/Features/Workout/LiveWorkoutView.swift`, replace the one type reference:
```swift
    var onSubmit: () async -> AppSession.SubmitOutcome
```
with:
```swift
    var onSubmit: () async -> WorkoutStore.SubmitOutcome
```
Everything else is unchanged — `@ObservedObject var draft: WorkoutDraft` stays (the draft remains an `ObservableObject`), and the `.success`/`.unauthorized`/`.failed` cases the body switches on are unqualified, so they still resolve against `WorkoutStore.SubmitOutcome`.

- [ ] **Step 7: Delete `AppSession.swift`**

```bash
cd /Users/dustin/Development/workout-tracker
git rm ios/SyncFit/SyncFit/AppSession.swift
```

- [ ] **Step 8: Regenerate, build, and test**

```bash
cd ios/SyncFit && xcodegen generate
```
Then run the full suite via `ios-build-checker`.
Expected: build succeeds; all tests pass — the 13 original test files plus the four new ones (`AuthedAPITests`, `SessionStoreTests`, `PlanStoreTests`, `WorkoutStoreTests`). No references to `AppSession` remain:
```bash
cd /Users/dustin/Development/workout-tracker
grep -rn "AppSession" ios/SyncFit/SyncFit ios/SyncFit/SyncFitTests
```
Expected: no output.

- [ ] **Step 9: Manual smoke (simulator)**

Build+run in the simulator and confirm the unchanged behavior end-to-end: permission gate → pairing → Home shows the plan (cache + fetch), start-from-plan and empty workouts open the live sheet, the draft autosaves (minimize/restore), submit shows the summary, sync button updates "synced …", and "Unpair this device" returns to pairing. (Use the `run` skill if helpful.)

- [ ] **Step 10: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add -A ios/SyncFit
git commit -m "refactor(ios): split AppSession into three @Observable stores

SyncFitApp composition root wires SessionStore/PlanStore/WorkoutStore over a
shared AuthedAPI; views read them via @Environment. AppSession deleted.
No behavior change.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Self-review notes (for the implementer)

- **Spec coverage:** Task 1 covers the taxonomy + design-system fence (spec "Target structure"); Task 2 covers `Core/Persistence` (spec "Target structure"); Task 3 covers `Backend`/`AuthedAPI` + 401 chokepoint (spec "Shared auth layer", "401 handling"); Tasks 4–6 cover the three-store decomposition (spec "Store decomposition"); Task 7 covers the composition root + view migration + `WorkoutDraft`-stays-`ObservableObject` (spec "Data flow & injection"). New store tests satisfy spec "Testing". Build mechanics (no `project.yml` edits) per spec "Build mechanics".
- **Behavior deltas (intentional, per spec "401 handling"):** a 401 during `loadExerciseNames` now clears the token (previously swallowed); plan cache is no longer eagerly cleared by `submitWorkout`'s 401 path (the token clear already bounces to pairing). Both are benign and documented in the spec.
- **Name consistency:** store method names match the current `AppSession` call sites verbatim (`startFromPlan`, `startEmpty`, `saveDraftNow`, `discardDraft`, `submitWorkout`, `loadExerciseNames`, `fetchPlan`, `pair`, `unpair`, `requestHealthAuthorization`, `syncNow`), minimizing view churn. The 401 callback is `clearToken`; the manual/plan-side reset is `clearForSignOut`.
