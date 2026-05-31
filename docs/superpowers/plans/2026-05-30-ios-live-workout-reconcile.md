# iOS Live Workout — render fix + v0.6.1 reconcile — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the iOS Live Workout surface render correctly (web-matching typography, no ghosted glyphs) and reconcile its interactions to the canonical v0.6.1 design handoff.

**Architecture:** Two independent render defects + three interaction drifts. Defect A (serif fallback) is fixed by bundling the Outfit / DM Sans / JetBrains Mono OFL fonts and registering them via `UIAppFonts`. Defect B (doubled glyphs) is fixed by moving the hard `drShadow` off text-bearing card containers onto their backing shape (the canonical `DRCardSurface` pattern). The drifts are fixed by vendoring `DRHaptic` / `DRNumericKeypad` / `DRCard` from the design bundle and adopting the bottom-overlay keypad + `DRButton(busy:)`.

**Tech Stack:** Swift / SwiftUI, XcodeGen (`project.yml` is source of truth, `.xcodeproj` gitignored), XCTest, the vendored `DR*` token + recipe layer in `ios/SyncFit/SyncFit/`.

**Spec:** `docs/superpowers/specs/2026-05-30-ios-live-workout-reconcile-design.md`

---

## Conventions for every task

- The design bundle is extracted at `/tmp/design-extract/syncfit-design-system/`. If that path is gone, re-extract: `WebFetch` the design URL (returns a gzip), then `tar xf` it. The canonical recipe files live under `project/ios/Components/`.
- **Build/test runs go through the `ios-build-checker` agent** (keeps multi-thousand-line `xcodebuild` output out of the session). Dispatch it with: "Run `cd ios/SyncFit && xcodegen generate` then `xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`; report only build errors and failing test names." Substitute an available simulator from `xcrun simctl list devices available` if iPhone 17 Pro is absent.
- After adding any new `.swift` or resource file, run `cd ios/SyncFit && xcodegen generate` before building so Xcode picks it up.
- Commit after each task with the message shown in its final step.

---

## Task 1: Bundle & register the type families (Defect A)

**Files:**
- Create: `ios/SyncFit/SyncFit/Resources/Fonts/*.ttf` (13 files)
- Create: `ios/SyncFit/SyncFitTests/FontRegistrationTests.swift`
- Modify: `ios/SyncFit/SyncFit/Info-Debug.plist`
- Modify: `ios/SyncFit/SyncFit/Info-Release.plist`

- [ ] **Step 1: Write the failing test**

Create `ios/SyncFit/SyncFitTests/FontRegistrationTests.swift`:

```swift
import XCTest
import UIKit
@testable import SyncFit

/// Guards Defect A: the three DRFont families must be bundled + registered via
/// UIAppFonts, or every `.font(.custom(…))` silently falls back to the system
/// serif. Family-name strings must match Tokens.swift `DRFont`.
final class FontRegistrationTests: XCTestCase {
    func testDisplayFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.display, size: 17), "Outfit not registered")
    }
    func testBodyFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.body, size: 14), "DM Sans not registered")
    }
    func testMonoFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.mono, size: 11), "JetBrains Mono not registered")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Dispatch `ios-build-checker`: run `xcodegen generate` then the `xcodebuild test` command (see Conventions).
Expected: `FontRegistrationTests` all FAIL (`UIFont(name:)` returns nil — fonts not bundled).

- [ ] **Step 3: Download the OFL static weights**

Run (downloads ready-made static TTFs from Google Webfonts Helper):

```bash
cd /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit
mkdir -p Resources/Fonts && cd Resources/Fonts
base="https://gwfh.mranftl.com/api/fonts"
curl -fsSL "$base/outfit?download=zip&subsets=latin&variants=regular,500,600,700,800&formats=ttf" -o outfit.zip
curl -fsSL "$base/dm-sans?download=zip&subsets=latin&variants=regular,500,600,700&formats=ttf" -o dmsans.zip
curl -fsSL "$base/jetbrains-mono?download=zip&subsets=latin&variants=regular,500,600,700&formats=ttf" -o jbmono.zip
for z in outfit.zip dmsans.zip jbmono.zip; do unzip -o "$z" && rm "$z"; done
ls *.ttf
```

Expected: 13 `*.ttf` files (5 Outfit + 4 DM Sans + 4 JetBrains Mono), named like `outfit-v*-latin-600.ttf`.

> **If `gwfh.mranftl.com` is unreachable:** install fonttools (`python3 -m pip install --user fonttools`) and instance the variable fonts from the official repo instead. Example for one Outfit weight (repeat per weight 400/500/600/700/800; for DM Sans pin both axes `wght=… opsz=14`, family id `dmsans`, file `DMSans[opsz,wght].ttf`; for JetBrains Mono `jetbrainsmono`, file `JetBrainsMono[wght].ttf`):
> ```bash
> curl -fsSL "https://github.com/google/fonts/raw/main/ofl/outfit/Outfit%5Bwght%5D.ttf" -o /tmp/Outfit-var.ttf
> python3 -m fontTools.varLib.instancer /tmp/Outfit-var.ttf wght=600 -o outfit-600.ttf
> ```

- [ ] **Step 4: Rename to stable filenames**

Stable names decouple `UIAppFonts` from the upstream version string in the downloaded filenames. Run:

```bash
cd /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit/Resources/Fonts
mv outfit-*-regular.ttf Outfit-Regular.ttf
mv outfit-*-500.ttf     Outfit-Medium.ttf
mv outfit-*-600.ttf     Outfit-SemiBold.ttf
mv outfit-*-700.ttf     Outfit-Bold.ttf
mv outfit-*-800.ttf     Outfit-ExtraBold.ttf
mv dm-sans-*-regular.ttf DMSans-Regular.ttf
mv dm-sans-*-500.ttf     DMSans-Medium.ttf
mv dm-sans-*-600.ttf     DMSans-SemiBold.ttf
mv dm-sans-*-700.ttf     DMSans-Bold.ttf
mv jetbrains-mono-*-regular.ttf JetBrainsMono-Regular.ttf
mv jetbrains-mono-*-500.ttf     JetBrainsMono-Medium.ttf
mv jetbrains-mono-*-600.ttf     JetBrainsMono-SemiBold.ttf
mv jetbrains-mono-*-700.ttf     JetBrainsMono-Bold.ttf
ls
```

Expected: exactly the 13 stable-named `.ttf` files, nothing else.

- [ ] **Step 5: Add `UIAppFonts` to BOTH Info plists**

Read `ios/SyncFit/SyncFit/Info-Debug.plist`, then insert this block as a top-level key inside the root `<dict>` (mirror the exact same block into `Info-Release.plist` — the two plists are hand-mirrored per the project gotcha):

```xml
	<key>UIAppFonts</key>
	<array>
		<string>Outfit-Regular.ttf</string>
		<string>Outfit-Medium.ttf</string>
		<string>Outfit-SemiBold.ttf</string>
		<string>Outfit-Bold.ttf</string>
		<string>Outfit-ExtraBold.ttf</string>
		<string>DMSans-Regular.ttf</string>
		<string>DMSans-Medium.ttf</string>
		<string>DMSans-SemiBold.ttf</string>
		<string>DMSans-Bold.ttf</string>
		<string>JetBrainsMono-Regular.ttf</string>
		<string>JetBrainsMono-Medium.ttf</string>
		<string>JetBrainsMono-SemiBold.ttf</string>
		<string>JetBrainsMono-Bold.ttf</string>
	</array>
```

> No `project.yml` change is needed: the `SyncFit` target uses `sources: - path: SyncFit`, which recursively includes `Resources/Fonts/*.ttf` and XcodeGen copies unknown-type files in as bundle resources. (Confirm in Step 6 that they land in the built bundle.)

- [ ] **Step 6: Run the test to verify it passes**

Dispatch `ios-build-checker`: run `xcodegen generate` then `xcodebuild test`.
Expected: `FontRegistrationTests` all PASS (the three families now resolve). The full suite stays green.

- [ ] **Step 7: Commit**

```bash
cd /Users/dustin/Development/workout-tracker
git add ios/SyncFit/SyncFit/Resources/Fonts ios/SyncFit/SyncFit/Info-Debug.plist ios/SyncFit/SyncFit/Info-Release.plist ios/SyncFit/SyncFitTests/FontRegistrationTests.swift
git commit -m "fix(ios): bundle Outfit/DM Sans/JetBrains Mono so type matches web

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 2: Adopt the canonical `DRHaptic` (Unit 3)

**Files:**
- Create: `ios/SyncFit/SyncFit/Components/DRHaptic.swift`
- Modify: `ios/SyncFit/SyncFit/Components/DRStepper.swift` (`:58`, and remove `:136`–end shim)
- Modify: `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift:335`

- [ ] **Step 1: Vendor `DRHaptic.swift`**

Copy the canonical recipe verbatim into the target:

```bash
cp /tmp/design-extract/syncfit-design-system/project/ios/Components/DRHaptic.swift \
   /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit/Components/DRHaptic.swift
```

This adds `enum DRHaptic` with `tap()` / `select()` / `commit()` / `celebrate()` / `warn()`.

- [ ] **Step 2: Point `DRStepper` at `DRHaptic` and delete its private shim**

In `ios/SyncFit/SyncFit/Components/DRStepper.swift`, change the step haptic (line ~58):

```swift
            DRHaptic.select()
```

Then delete the entire `// MARK: - Haptic bridge (decoupled)` section at the bottom of the file (the `enum DRHapticBridge { … }` block starting at line ~136 through end of file), since `DRHaptic` now provides it.

- [ ] **Step 3: Point `LiveWorkoutView` set-completion at `DRHaptic`**

In `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift`, in `SetRow`'s completion toggle (line ~335), replace:

```swift
                if set.done { DRHapticBridge.impactLight() }
```

with:

```swift
                if set.done { DRHaptic.tap() }
```

- [ ] **Step 4: Verify no `DRHapticBridge` references remain**

```bash
cd /Users/dustin/Development/workout-tracker
grep -rn "DRHapticBridge" ios/SyncFit/SyncFit/
```

Expected: no output (zero matches).

- [ ] **Step 5: Build to verify it compiles**

Dispatch `ios-build-checker`: run `xcodegen generate` then `xcodebuild test`.
Expected: build succeeds, full suite green.

- [ ] **Step 6: Commit**

```bash
git add ios/SyncFit/SyncFit/Components/DRHaptic.swift ios/SyncFit/SyncFit/Components/DRStepper.swift ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
git commit -m "refactor(ios): route haptics through canonical DRHaptic, drop DRHapticBridge

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 3: Fix the card surface — shadow on the shape, not the text (Defect B)

**Files:**
- Create: `ios/SyncFit/SyncFit/Components/DRCard.swift`
- Modify: `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift:294-297` (`ExerciseBlock` background)
- Modify: `ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift` (`:102-104`, `:154-156`, `:176-178`)
- Modify: `ios/SyncFit/SyncFit/Views/Home/PlanDetailCard.swift:20-28`

**Why:** `drShadow(.hard)` = `.shadow(color: rule, radius: 0, x: 4, y: 4)`. SwiftUI applies a container's shadow to each child drawing layer, so the `Text` glyphs cast a hard near-black ghost. Putting the shadow on the backing shape (which the canonical `DRCardSurface` does) leaves the text un-shadowed.

- [ ] **Step 1: Vendor `DRCard.swift`**

```bash
cp /tmp/design-extract/syncfit-design-system/project/ios/Components/DRCard.swift \
   /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit/Components/DRCard.swift
```

This adds `DRCardStyle`, `struct DRCardSurface` (`shape.fill(surface).drShadow(…).overlay(stroke)`), `DRCard`, `DRCardButton`, `DRCardButtonStyle`. (All tokens it uses — `DRRadius.block/.md`, `DRColor.surface/.rule/.border`, `DRShadow.hard/.hardSm/.sm`, `DREase.standard`, `DRDuration.fast` — already exist.)

- [ ] **Step 2: Convert `ExerciseBlock` (surface + square + hard → exact `DRCardSurface` match)**

In `LiveWorkoutView.swift`, `ExerciseBlock.body`, replace the trailing chrome:

```swift
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }
```

with:

```swift
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRCardSurface(style: .hard))
    }
```

- [ ] **Step 3: Convert the two surface cards in `WorkoutSummaryView`**

In `WorkoutSummaryView.swift`, `statStrip` — replace:

```swift
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }
```

with:

```swift
        .background(DRCardSurface(style: .hard))
    }
```

Apply the **identical** replacement to `recapCard` (its trailing `.background(DRColor.surface).overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width)).drShadow(.hard)` → `.background(DRCardSurface(style: .hard))`).

- [ ] **Step 4: Convert the PR card (non-surface fill → inline shape shadow)**

`prCard` fills `DRColor.pr`, so `DRCardSurface` (which hardcodes `surface`) doesn't fit; put the shadow on a backing `Rectangle` instead. In `prCard`, replace:

```swift
            .background(DRColor.pr)
            .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
            .drShadow(.hard)
        }
```

with:

```swift
            .background(Rectangle().fill(DRColor.pr).drShadow(.hard))
            .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        }
```

- [ ] **Step 5: Convert `PlanDetailCard` (preserve its soft look; shadow onto the shape)**

In `PlanDetailCard.swift`, replace the trailing chrome (`:20-28`):

```swift
        .background(
            RoundedRectangle(cornerRadius: DRRadius.md)
                .fill(DRColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DRRadius.md)
                .stroke(DRColor.border, lineWidth: 1)
        )
        .drShadow(.md)
    }
```

with (shadow moves onto the filled shape; radius/fill/stroke/shadow tokens unchanged, so the Home card looks identical minus the text ghost):

```swift
        .background(
            RoundedRectangle(cornerRadius: DRRadius.md)
                .fill(DRColor.surface)
                .drShadow(.md)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DRRadius.md)
                .stroke(DRColor.border, lineWidth: 1)
        )
    }
```

- [ ] **Step 6: Build + verify the ghost is gone**

Run `cd ios/SyncFit && xcodegen generate`, then dispatch `ios-build-checker` for `xcodebuild test` (expected: green). Then launch the app in the simulator (Xcode Run, or `xcrun simctl` + the `run` skill) and start a workout: confirm no exercise title, target line, column header, set number, or summary stat has a hard offset ghost, while the cards still show their offset edge shadow.

- [ ] **Step 7: Commit**

```bash
git add ios/SyncFit/SyncFit/Components/DRCard.swift ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift ios/SyncFit/SyncFit/Views/Home/PlanDetailCard.swift
git commit -m "fix(ios): move card hard-shadow onto backing shape (kills text ghosting)

Vendor canonical DRCard/DRCardSurface; route ExerciseBlock + summary cards
through it; inline shape-shadow for the PR card and PlanDetailCard.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 4: Keypad → canonical bottom overlay (Unit 4)

**Files:**
- Create: `ios/SyncFit/SyncFit/Components/DRNumericKeypad.swift`
- Delete: `ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift`
- Modify: `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift` (modal enum, body overlay, `ExerciseBlock`, `SetRow`, helpers)

**Behavior target:** tapping a stepper value raises `DRNumericKeypad` as a bottom overlay over a tap-to-dismiss scrim, bound live to that set's field; committing weight advances focus to reps, committing reps closes it.

- [ ] **Step 1: Vendor `DRNumericKeypad.swift`**

```bash
cp /tmp/design-extract/syncfit-design-system/project/ios/Components/DRNumericKeypad.swift \
   /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit/Components/DRNumericKeypad.swift
```

It exposes `DRNumericKeypad(value:mode:unitLabel:primaryTitle:format:onPrimary:)`, commits the bound value live on each keypress, and fires `DRHaptic.select()` per key (depends on Task 2's `DRHaptic`).

- [ ] **Step 2: Delete the old sheet-based keypad**

```bash
rm /Users/dustin/Development/workout-tracker/ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift
```

This removes the `KeypadField` enum and `NumericKeypad` view; the next steps replace every reference.

- [ ] **Step 3: Replace the `Modal` enum (drop `.keypad`) and add keypad state**

In `LiveWorkoutView.swift`, replace the state declarations + `Modal` enum:

```swift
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
```

with:

```swift
    @State private var modal: Modal?
    @State private var editing: EditTarget?      // active numeric-keypad field
    @State private var submitting = false
    @State private var summary: WorkoutSummary?
    @State private var submitError: String?

    // One consolidated sheet source (multiple `.sheet` modifiers on one view
    // are unreliable; the summary uses a separate `.fullScreenCover`).
    private enum Modal: Identifiable {
        case finish, discard
        case picker(swap: UUID?)
        var id: String {
            switch self {
            case .finish: return "finish"
            case .discard: return "discard"
            case .picker(let s): return "picker-\(s?.uuidString ?? "new")"
            }
        }
    }

    // The set/field the bottom keypad is editing.
    private struct EditTarget: Equatable { let exID: UUID; let setID: UUID; let field: SetField }
```

- [ ] **Step 4: Wire the keypad overlay into `body`**

In `LiveWorkoutView.body`, replace the modifier chain that begins at `.presentationDetents` and includes `.sheet(item: $modal)`:

```swift
        .presentationDetents([.fraction(0.92)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(16)
        .sheet(item: $modal) { sheetContent($0) }
        .fullScreenCover(item: $summary) { s in
```

with (adds the bottom overlay + its animation; keeps the sheet for finish/discard/picker):

```swift
        .presentationDetents([.fraction(0.92)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(16)
        .overlay(alignment: .bottom) { keypadOverlay }
        .animation(.easeOut(duration: DRDuration.base), value: editing)
        .sheet(item: $modal) { sheetContent($0) }
        .fullScreenCover(item: $summary) { s in
```

- [ ] **Step 5: Add the `keypadOverlay` + `fieldBinding`, and remove `raiseKeypad`/`KeypadBox`**

In `LiveWorkoutView.swift`, delete the old `raiseKeypad` method:

```swift
    private func raiseKeypad(_ field: KeypadField, _ current: Double, _ commit: @escaping (Double) -> Void) {
        modal = .keypad(KeypadBox(field: field, initial: current, commit: commit))
    }
}
```

and the standalone `KeypadBox` struct just below it:

```swift
// Boxes the keypad context so it can ride in the Modal enum.
struct KeypadBox: Identifiable {
    let id = UUID()
    let field: KeypadField
    let initial: Double
    let commit: (Double) -> Void
}
```

Replace both with the overlay + binding (keep the closing `}` of the `LiveWorkoutView` struct):

```swift
    // MARK: numeric-keypad overlay (stepper WITH keypad fallback)

    @ViewBuilder
    private var keypadOverlay: some View {
        if let t = editing {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { editing = nil }
                DRNumericKeypad(
                    value: fieldBinding(t),
                    mode: t.field == .weight ? .decimal : .integer,
                    unitLabel: t.field == .weight ? "weight · lbs" : "reps",
                    primaryTitle: t.field == .weight ? "Next · reps" : "Done",
                    format: { t.field == .weight ? ($0 == 0 ? "BW" : LiveWorkoutFormat.weight($0)) : String(Int($0)) }
                ) {
                    // weight → advance to reps in the same set; reps → close.
                    if t.field == .weight {
                        editing = EditTarget(exID: t.exID, setID: t.setID, field: .reps)
                    } else {
                        editing = nil
                    }
                }
                .transition(.move(edge: .bottom))
            }
        }
    }

    /// Live binding into the draft for whichever set/field the keypad edits.
    private func fieldBinding(_ t: EditTarget) -> Binding<Double> {
        Binding(
            get: {
                guard let ex = draft.exercises.first(where: { $0.id == t.exID }),
                      let s = ex.sets.first(where: { $0.id == t.setID }) else { return 0 }
                return t.field == .weight ? s.weight : Double(s.reps)
            },
            set: { newVal in
                guard let ei = draft.exercises.firstIndex(where: { $0.id == t.exID }),
                      let si = draft.exercises[ei].sets.firstIndex(where: { $0.id == t.setID }) else { return }
                if t.field == .weight { draft.exercises[ei].sets[si].weight = newVal }
                else { draft.exercises[ei].sets[si].reps = Int(newVal) }
            }
        )
    }
}
```

- [ ] **Step 6: Remove the `.keypad` case from `sheetContent`**

In `LiveWorkoutView.sheetContent(_:)`, delete the `.keypad` case:

```swift
        case .keypad(let box):
            NumericKeypad(field: box.field, initial: box.initial, onCommit: box.commit)
        }
```

so the `switch` ends after the `.picker` case:

```swift
                })
        }
    }
```

- [ ] **Step 7: Switch `ExerciseBlock`/`SetRow` from `raiseKeypad` to `onEditSet`/`onEdit`**

In `LiveWorkoutView.body`, the `ForEach($draft.exercises)` block, replace the `ExerciseBlock(...)` call:

```swift
                        ExerciseBlock(
                            exercise: $ex,
                            onAddSet: { draft.addSet(to: ex.id) },
                            onRemoveSet: { draft.removeLastSet(from: ex.id) },
                            onSwap: { modal = .picker(swap: ex.id) },
                            onRemove: { draft.removeExercise(ex.id) },
                            raiseKeypad: raiseKeypad
                        )
```

with:

```swift
                        let exID = ex.id
                        ExerciseBlock(
                            exercise: $ex,
                            onAddSet: { draft.addSet(to: exID) },
                            onRemoveSet: { draft.removeLastSet(from: exID) },
                            onEditSet: { setID, field in editing = EditTarget(exID: exID, setID: setID, field: field) },
                            onSwap: { modal = .picker(swap: exID) },
                            onRemove: { draft.removeExercise(exID) }
                        )
```

Then in the `ExerciseBlock` struct, replace its `raiseKeypad` property:

```swift
    var raiseKeypad: (KeypadField, Double, @escaping (Double) -> Void) -> Void
```

with:

```swift
    var onEditSet: (UUID, SetField) -> Void
```

and replace the set-row `ForEach` inside `ExerciseBlock.body`:

```swift
            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { idx, $set in
                SetRow(index: idx, set: $set, raiseKeypad: raiseKeypad)
            }
```

with:

```swift
            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { idx, $set in
                let setID = set.id
                SetRow(index: idx, set: $set, onEdit: { field in onEditSet(setID, field) })
            }
```

- [ ] **Step 8: Update `SetRow` to the `onEdit` signature**

Replace the whole `SetRow` struct with (note: completion haptic already `DRHaptic.tap()` from Task 2; steppers now call `onEdit(.weight)` / `onEdit(.reps)`):

```swift
private struct SetRow: View {
    let index: Int
    @Binding var set: DraftSet
    var onEdit: (SetField) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.custom(DRFont.display, size: 15).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted).frame(width: 30, alignment: .leading)

            DRStepper(value: $set.weight, unit: "lbs", step: 5, range: 0...905,
                      format: { $0 == 0 ? "BW" : LiveWorkoutFormat.weight($0) }) {
                onEdit(.weight)
            }

            DRStepper(value: Binding(get: { Double(set.reps) },
                                     set: { set.reps = Int($0) }),
                      unit: "reps", step: 1, range: 1...99) {
                onEdit(.reps)
            }

            Button {
                set.done.toggle()
                if set.done { DRHaptic.tap() }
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
```

- [ ] **Step 9: Add the `SetField` enum**

In `LiveWorkoutView.swift`, just above `enum LiveWorkoutFormat`, add:

```swift
/// Which numeric field a set-row edit targets (raises the keypad).
enum SetField { case weight, reps }
```

- [ ] **Step 10: Verify no stale keypad references remain**

```bash
cd /Users/dustin/Development/workout-tracker
grep -rn "KeypadField\|KeypadBox\|raiseKeypad\|NumericKeypad(" ios/SyncFit/SyncFit/
```

Expected: no output. (`DRNumericKeypad` is fine; the bare `NumericKeypad(` must be gone.)

- [ ] **Step 11: Build + verify the interaction**

`cd ios/SyncFit && xcodegen generate`, then `ios-build-checker` → `xcodebuild test` (green). In the simulator: tap a weight stepper value → keypad rises over a scrim → type → "Next · reps" jumps to reps → "Done" closes; tapping the scrim dismisses; the set row reflects typed values live.

- [ ] **Step 12: Commit**

```bash
git add ios/SyncFit/SyncFit/Components/DRNumericKeypad.swift ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
git rm ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift
git commit -m "feat(ios): keypad as canonical bottom overlay with weight→reps advance

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 5: Finish footer → `DRButton(busy:)` (Unit 5)

**Files:**
- Modify: `ios/SyncFit/SyncFit/Components/DRButton.swift` (add `busy:` + touch-down haptic)
- Modify: `ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift` (`finishFooter`)

- [ ] **Step 1: Add the touch-down haptic to `DRButtonStyle`**

In `DRButton.swift`, `DRButtonStyle.makeBody`, replace the final `.animation(...)` modifier on the returned view:

```swift
            .animation(
                .timingCurve(DREase.standard.c1x, DREase.standard.c1y,
                             DREase.standard.c2x, DREase.standard.c2y,
                             duration: DRDuration.fast),
                value: pressed
            )
    }
}
```

with (adds the Press State §03 filled-primary/ink touch-down `DRHaptic.tap()`):

```swift
            .animation(
                .timingCurve(DREase.standard.c1x, DREase.standard.c1y,
                             DREase.standard.c2x, DREase.standard.c2y,
                             duration: DRDuration.fast),
                value: pressed
            )
            .onChange(of: pressed) { _, isPressed in
                if isPressed, variant == .primary || variant == .ink { DRHaptic.tap() }
            }
    }
}
```

- [ ] **Step 2: Add `busy:` to the `DRButton` view**

In `DRButton.swift`, replace the `DRButton` struct's stored properties + `init`:

```swift
public struct DRButton: View {
    private let title: String
    private let systemImage: String?
    private let variant: DRButtonVariant
    private let size: DRButtonSize
    private let fullWidth: Bool
    private let action: () -> Void

    public init(_ title: String,
                systemImage: String? = nil,
                variant: DRButtonVariant = .primary,
                size: DRButtonSize = .standard,
                fullWidth: Bool = false,
                action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.size = size
        self.fullWidth = fullWidth
        self.action = action
    }
```

with (adds `busy`):

```swift
public struct DRButton: View {
    private let title: String
    private let systemImage: String?
    private let variant: DRButtonVariant
    private let size: DRButtonSize
    private let fullWidth: Bool
    private let busy: Bool
    private let action: () -> Void

    public init(_ title: String,
                systemImage: String? = nil,
                variant: DRButtonVariant = .primary,
                size: DRButtonSize = .standard,
                fullWidth: Bool = false,
                busy: Bool = false,
                action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.size = size
        self.fullWidth = fullWidth
        self.busy = busy
        self.action = action
    }
```

- [ ] **Step 3: Render the loader when `busy` and block re-taps**

In the same struct, replace `body`:

```swift
    public var body: some View {
        Button(action: action) {
            HStack(spacing: DRSpace.s2) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: size.fontSize + 2, weight: .semibold))
                }
                Text(title)
            }
        }
        .buttonStyle(DRButtonStyle(variant: variant, size: size, fullWidth: fullWidth))
    }
}
```

with:

```swift
    public var body: some View {
        Button(action: action) {
            HStack(spacing: DRSpace.s2) {
                if busy {
                    DRLoader(size: size.fontSize + 3, tint: variant.label)
                } else {
                    if let systemImage {
                        Image(systemName: systemImage).font(.system(size: size.fontSize + 2, weight: .semibold))
                    }
                    Text(title)
                }
            }
        }
        .buttonStyle(DRButtonStyle(variant: variant, size: size, fullWidth: fullWidth))
        .disabled(busy)
        .allowsHitTesting(!busy)
    }
}
```

- [ ] **Step 4: Replace `finishFooter` with `DRButton(busy:)`**

In `LiveWorkoutView.swift`, replace the whole `finishFooter` computed property:

```swift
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
```

with:

```swift
    private var finishFooter: some View {
        DRButton("Finish workout", systemImage: "flag.fill",
                 variant: .primary, size: .cta, fullWidth: true, busy: submitting) {
            modal = .finish
        }
        .disabled(!draft.canFinish || submitting)
        .opacity(draft.canFinish ? 1 : 0.4)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(DRColor.surface
            .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
            .ignoresSafeArea(edges: .bottom))
    }
```

- [ ] **Step 5: Build + verify the busy state**

`cd ios/SyncFit && xcodegen generate`, then `ios-build-checker` → `xcodebuild test` (green). In the simulator, finish a workout: while `POST /api/log` is in flight the button shows the bar-curl loader and is non-interactive; the confirm → submit → summary flow is unchanged.

- [ ] **Step 6: Commit**

```bash
git add ios/SyncFit/SyncFit/Components/DRButton.swift ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
git commit -m "feat(ios): DRButton(busy:) + press haptic; Finish footer uses it

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Task 6: Final verification (Unit 6)

**Files:** none (verification only)

- [ ] **Step 1: Full build + test**

`cd ios/SyncFit && xcodegen generate`, then dispatch `ios-build-checker`: `xcodebuild test -project SyncFit.xcodeproj -scheme SyncFit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`.
Expected: build succeeds; all tests pass (incl. `FontRegistrationTests`).

- [ ] **Step 2: Confirm both defects resolved in the simulator**

Run the app, open a planned workout. Confirm against the spec's acceptance:
- Defect A: all label text renders in Outfit / DM Sans / JetBrains Mono (no serif), matching the web typography.
- Defect B: no title/label/number anywhere in the live workout or summary shows a hard offset ghost; cards still show their edge shadow.

Capture a simulator screenshot for the record.

- [ ] **Step 3: Confirm no stale references**

```bash
cd /Users/dustin/Development/workout-tracker
grep -rn "DRHapticBridge\|KeypadField\|KeypadBox\|raiseKeypad" ios/SyncFit/SyncFit/ ; echo "exit: $?"
```

Expected: no matches (grep prints nothing; `exit: 1`).

- [ ] **Step 4: Mark the spec implemented**

Append a one-line post-implementation note at the top of `docs/superpowers/specs/2026-05-30-ios-live-workout-reconcile-design.md` recording the date implemented and the branch, per the repo's spec-amendment convention. Commit:

```bash
git add docs/superpowers/specs/2026-05-30-ios-live-workout-reconcile-design.md
git commit -m "docs(ios): mark live-workout reconcile spec implemented

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Self-review notes (covered)

- **Spec coverage:** Unit 1→Task 1, Unit 2→Task 3, Unit 3→Task 2, Unit 4→Task 4, Unit 5→Task 5, Unit 6→Task 6. (Tasks are ordered by dependency: fonts first; `DRHaptic` before the keypad/button that call it; `DRCard` before the card conversions.)
- **Kept / no-regression:** `ExercisePicker` and `WorkoutSummaryView` structure preserved (summary only swaps its card chrome); submit/summary data contract untouched.
- **Type consistency:** `EditTarget`/`SetField`/`onEditSet`/`onEdit` are introduced together in Task 4 and replace `KeypadField`/`KeypadBox`/`raiseKeypad` everywhere they appear; `busy:` is added to `DRButton` in Task 5 before it is used in `finishFooter`.
- **Chips note:** the `drShadow(.hardSm)` on the LiveWorkoutView chip buttons and `DRSheet` wrap SF Symbols whose color equals the shadow color (`rule`) at a 2px offset, so any ghost is imperceptible; left untouched to avoid editing the vendored `DRSheet`. Re-check in Task 6 Step 2 and only revisit if visibly ghosting.
