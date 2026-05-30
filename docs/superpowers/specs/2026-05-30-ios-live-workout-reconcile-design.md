# iOS Live Workout — render fix + v0.6.1 reconcile — design

Date: 2026-05-30
Branch: `feat/live-workout-ios`
Status: implemented 2026-05-30 on `feat/live-workout-ios`

> **Post-implementation note (2026-05-30).** All six units implemented per
> `docs/superpowers/plans/2026-05-30-ios-live-workout-reconcile.md`. `xcodebuild
> test` green (74 tests, incl. new `FontRegistrationTests`). Defect A (serif
> fallback) confirmed fixed by a simulator screenshot — UI now renders in
> Outfit/DM Sans/JetBrains Mono with no ghosting. One field-finding: the gwfh
> static TTFs embedded wrong family names ("Outfit Thin", "DM Sans 9pt") and
> JetBrains Mono Medium/SemiBold registered as separate families; fonts were
> re-instanced from the Google variable fonts and name-table-patched so all
> weights group under the canonical family for `Font.custom(_).weight(_)`.
> Defect B (doubled glyphs) fixed by moving every card `drShadow` onto its
> backing shape (canonical `DRCardSurface`); verified by audit that no
> `drShadow` remains on a text-bearing container. The live-workout/summary
> card visuals are best spot-checked on a paired, signed-in simulator build.

## Problem

The Live Workout surface is built on this branch but renders wrong in the
simulator (iPhone 17 Pro, iOS 26.3): every label drawn with `.font(.custom(…))`
appears as a doubled/overlapping serif (exercise titles, the `TARGET …` line,
the `SET / WEIGHT / REPS / DONE` column headers, the set-index numbers, and the
`ADD SET / REMOVE SET` controls). Stepper *values* (e.g. `100`, `8`) look fine.
The result does not match the web app's typography.

The branch has also drifted from the canonical v0.6.1 Live Workout handoff in
three interaction details (haptics, keypad presentation, finish button).

## Root cause — TWO independent defects

The screenshot has two unrelated causes. Fixing one does not fix the other.

**Defect A — serif typeface (wrong font).** The design references three type
families via `DRFont` — `display = "Outfit"`, `body = "DM Sans"`,
`mono = "JetBrains Mono"` (the same families the web app loads through
`next/font/google`). **None of the font files are bundled in the iOS target, and
there is no `UIAppFonts` entry.** Every `.font(.custom("Outfit", …))` therefore
falls back to the system serif. (Unit 1 fixes this.)

**Defect B — doubled / ghosted glyphs.** `drShadow(.hard)` is
`.shadow(color: rule, radius: 0, x: 4, y: 4)` — a zero-blur, near-black offset
shadow. The repo's cards are hand-rolled and apply `.drShadow(.hard)` to the
**whole text-bearing container**:

```swift
VStack { …header, table, rows… }
    .background(DRColor.surface)
    .overlay(Rectangle().strokeBorder(…))
    .drShadow(.hard)            // ← shadows the child Text glyphs too
```

so each label gets a hard near-black ghost offset by (4,4). The canonical
`DRCardSurface` (bundle `Components/DRCard.swift`) instead applies the shadow to
the **backing shape only** and never the text:

```swift
shape.fill(DRColor.surface).drShadow(…).overlay(shape.strokeBorder(…))
// …used as .background(DRCardSurface(style: .hard))
```

The target Home screenshot proves the intent: the "Heavy lifts" card has a clean
hard shadow but its text is not ghosted, and the "Start workout" button text has
no shadow. Bundling fonts (Defect A) would **not** fix this — Outfit glyphs would
ghost exactly like the serif ones. (Unit 2 fixes this.) The stepper *values*
escape the ghost because `DRStepper` applies no `drShadow` and clips to an opaque
fill; that is why only the card label text doubles.

`drShadow` audit — every site in the iOS target, all to be checked against the
shape-not-container rule: `ExerciseBlock` (LiveWorkoutView:297, the headline
case), three in `WorkoutSummaryView` (:104/:156/:178), the chip buttons
(LiveWorkoutView:122), `PlanDetailCard` (:28, soft `.md`), `DRSheet` (:104), and
`DRButton` (:115, already applied to the `shape`, kept as the reference pattern).

## Scope

**In:** fix the rendering — bundle/register the fonts (Defect A) and move card
shadows onto their backing shape via the canonical `DRCardSurface` (Defect B) —
and fully reconcile the Live Workout interactions to the canonical v0.6.1
handoff (DRHaptic, keypad bottom-overlay, DRButton(busy:)).

**Out / kept:** the existing `ExercisePicker` and `WorkoutSummaryView` are not
regressed — they are already built past the handoff scaffold. The submit/summary
data contract (`onSubmit: () async -> WorkoutSummary?` and the existing
`POST /api/log` plumbing in `AppSession`/`APIClient`) is left as-is; this design
does not refactor it.

## Reference material

- Design bundle: `claude.ai/design` handoff `syncfit-design-system` (v0.6.1).
- Canonical Swift: `project/handoff/live-workout-ios/LiveWorkoutView.swift`,
  `project/ios/Components/{DRHaptic,DRNumericKeypad,DRButton,DRLoader,DRStepper}.swift`.
- Handoff guide: `project/handoff/live-workout.md`; changelog v0.6.1.

## Units of work

### Unit 1 — Bundle & register the type families

- Vendor OFL static weights into `ios/SyncFit/SyncFit/Resources/Fonts/`:
  - **Outfit:** Regular, Medium, SemiBold, Bold, ExtraBold.
  - **DM Sans:** Regular, Medium, SemiBold, Bold.
  - **JetBrains Mono:** Regular, Medium, SemiBold, Bold.
  - Static weights (not variable fonts) so `Font.custom(family, …).weight(…)`
    resolves to a registered face reliably across the range the UI uses
    (`.regular` … `.heavy`, plus the DRText Bold-Text bump).
- Add a `UIAppFonts` array listing every bundled file to **both**
  `Info-Debug.plist` and `Info-Release.plist`. Mirroring the two plists is
  mandatory (existing project gotcha — non-ATS keys must stay in sync).
- Register the Fonts folder in `project.yml` (as bundled resources) so
  `xcodegen generate` includes them in the target; regenerate the project.
- Verify the registered family names are exactly `"Outfit"`, `"DM Sans"`,
  `"JetBrains Mono"` so they match `DRFont.display/body/mono` with no code
  change. (If a vendored file registers under a different family name, fix the
  file/selection rather than changing `DRFont`.)

Acceptance: in the simulator, label text renders in Outfit/DM Sans/JetBrains
Mono (no serif). (Doubling is addressed by Unit 2, not here.)

### Unit 2 — Fix the card surface (shadow on the shape, not the text)

This is the fix for Defect B (the doubled glyphs).

- Vendor `Components/DRCard.swift` from the bundle (`DRCardStyle`,
  `DRCardSurface`, `DRCard`, `DRCardButton`, `DRCardButtonStyle`). This is the
  canonical recipe SyncFit was always meant to have (`DRCard` was never
  vendored, so every card is hand-rolled).
- Route the hand-rolled cards through the shape-based surface so `drShadow` is
  applied to the backing `RoundedRectangle`/`Rectangle`, never the text-bearing
  container:
  - **`ExerciseBlock`** (LiveWorkoutView): replace
    `.background(surface).overlay(stroke).drShadow(.hard)` with
    `.background(DRCardSurface(style: .hard))` (square corners,
    `DRRadius.block = 0`, matching the current look). The internal header/table/
    row layout is unchanged.
  - **`WorkoutSummaryView`** (three sites :104/:156/:178): same conversion to
    `DRCardSurface`/`DRCard` so the summary + PR cards stop ghosting their text.
  - **`PlanDetailCard`** (:28): convert to `DRCardSurface`/`DRCard` so the Home
    card matches the canonical recipe and cannot ghost.
  - **chip buttons** (LiveWorkoutView:122) and **`DRSheet`** (:104): verify the
    `drShadow` sits on a shape/opaque-icon background; move it onto a backing
    shape if it wraps any `Text`.
- `DRButton` (:115) already applies `drShadow` to `shape` — leave it; it is the
  reference for the correct pattern.

Acceptance: in the simulator, no label/title/number anywhere in the live workout
or summary has a hard offset ghost; cards still show their hard offset shadow on
the card edge (matching the target Home screenshot).

### Unit 3 — Adopt the canonical `DRHaptic`

- Vendor `Components/DRHaptic.swift` from the bundle (the single haptic surface:
  `tap` / `select` / `commit` / `celebrate` / `warn`).
- `DRStepper`: replace `DRHapticBridge.selection()` with `DRHaptic.select()`.
- `LiveWorkoutView` SetRow completion: replace `DRHapticBridge.impactLight()`
  with `DRHaptic.tap()` (the constructive family).
- Delete the private `enum DRHapticBridge` shim from `DRStepper.swift`. No other
  `DRHapticBridge` references may remain in the target.

Acceptance: target compiles with zero `DRHapticBridge` references; stepper steps
fire `select()`, logging a set fires `tap()`.

### Unit 4 — Keypad → canonical bottom overlay

- Vendor `Components/DRNumericKeypad.swift` from the bundle (hard-edge keys,
  integer/decimal modes, `DRHaptic.select()` per keypress, full-width primary).
- In `LiveWorkoutView`, replace the `.sheet`-presented `NumericKeypad` with the
  canonical pattern:
  - An `editing` state of `EditTarget(exID, setID, field)` raised by
    `SetRow.onEdit(field)` (tapping a stepper value).
  - A bottom `.overlay(alignment: .bottom)` containing a tap-to-dismiss scrim
    and `DRNumericKeypad`, bound via a live `Binding<Double>` into the draft set,
    with `.transition(.move(edge: .bottom))` + `.animation(value: editing)`.
  - **Weight → reps advance:** committing weight moves `editing` to the same
    set's `.reps`; committing reps closes the keypad.
- Retire the repo's `Views/Workout/NumericKeypad.swift`, the `KeypadField`
  enum/`KeypadBox`, and the `.keypad` case of the `Modal` enum. Introduce the
  `SetField { case weight, reps }` enum used by the handoff if a field type is
  still needed.

Acceptance: tapping a stepper value raises the keypad as a bottom overlay over a
scrim; weight entry advances to reps; reps entry closes it; the draft updates
live.

### Unit 5 — Finish footer → `DRButton(busy:)`

- Replace the hand-rolled `.buttonStyle(DRButtonStyle(variant:.primary,…))` +
  inline `DRLoader`/`submitting` plumbing in `finishFooter` with
  `DRButton("Finish workout", systemImage: "flag.fill", variant: .primary,
  size: .cta, fullWidth: true, busy: submitting) { /* raise finish confirm */ }`,
  keeping the `.disabled(!draft.canFinish)` + `.opacity` treatment.
- If the repo's `DRButton`/`DRButtonStyle` does not yet expose the `busy:`
  parameter (renders `DRLoader`, blocks re-taps) and the filled primary/ink
  touch-down `DRHaptic.tap()` per v0.6.1, add them to `DRButton.swift` so it
  matches the canonical recipe. `submitting` continues to gate the in-flight
  `POST /api/log`.

Acceptance: while submit is in flight the Finish button shows the bar-curl
loader and is non-interactive; the existing confirm-sheet → submit → summary
flow is unchanged.

### Unit 6 — Verify & debug

- Regenerate the project (`xcodegen generate`) and build/test via the
  `ios-build-checker` agent (`xcodebuild test`).
- Run in the simulator and confirm both defects are resolved: label typography
  matches the web app (Defect A) and no text is ghosted (Defect B).
- Add an XCTest asserting `UIFont(name:…, size:)` resolves for one weight of each
  of the three families (a regression guard against a dropped `UIAppFonts`
  entry). Family-name strings tested must match `DRFont`.
- If any glyph artifact survives Units 1–2, apply systematic-debugging; the
  remaining suspect is `.monospacedDigit()` on a custom font (set-index numbers,
  stepper values). Fonts (Unit 1) and the shadow-on-shape fix (Unit 2) are the
  expected resolutions and should be confirmed before reaching for anything else.

Acceptance: `xcodebuild test` passes; simulator screenshot matches the intended
design; no `DRHapticBridge` / repo `NumericKeypad` references remain.

## Non-goals

- No change to the submit/PR data contract or `AppSession` summary plumbing.
- No new web work; web already loads these families via `next/font/google`.
- No muscle-group attribution or rest/duration timer (deferred per handoff).

## Verification gate

iOS-only change: `cd ios/SyncFit && xcodegen generate` then `xcodebuild test`
(via `ios-build-checker`) must be green, plus a manual simulator screenshot
confirming the visual match. Web `npm test` / `tsc` / `lint` are unaffected.
