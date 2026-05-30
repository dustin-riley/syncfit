# iOS Live Workout — render fix + v0.6.1 reconcile — design

Date: 2026-05-30
Branch: `feat/live-workout-ios`
Status: approved (brainstorming) — ready for implementation plan

## Problem

The Live Workout surface is built on this branch but renders wrong in the
simulator (iPhone 17 Pro, iOS 26.3): every label drawn with `.font(.custom(…))`
appears as a doubled/overlapping serif (exercise titles, the `TARGET …` line,
the `SET / WEIGHT / REPS / DONE` column headers, the set-index numbers, and the
`ADD SET / REMOVE SET` controls). Stepper *values* (e.g. `100`, `8`) look fine.
The result does not match the web app's typography.

The branch has also drifted from the canonical v0.6.1 Live Workout handoff in
three interaction details (haptics, keypad presentation, finish button).

## Root cause

The design references three type families via `DRFont` —
`display = "Outfit"`, `body = "DM Sans"`, `mono = "JetBrains Mono"` (the same
families the web app loads through `next/font/google`). **None of the font files
are bundled in the iOS target, and there is no `UIAppFonts` entry.** Every
`.font(.custom("Outfit", …))` therefore falls back to the system serif. The
missing-font fallback — compounded by `.monospacedDigit()` digit substitution
and `.tracking()` on the label runs — is what produces the doubled glyphs. The
stepper values escape the artifact because they sit on opaque, clipped fills
(`DRColor.bg` + `clipShape`) that occlude the ghosting.

Bundling the real fonts is expected to resolve both the serif appearance and the
doubling. Any residual artifact is handled by systematic-debugging (see Unit 5).

## Scope

**In:** fix the rendering by bundling/registering the fonts, and fully reconcile
the Live Workout interactions to the canonical v0.6.1 handoff (DRHaptic, keypad
bottom-overlay, DRButton(busy:)).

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
Mono (no serif), and the doubled glyphs are gone.

### Unit 2 — Adopt the canonical `DRHaptic`

- Vendor `Components/DRHaptic.swift` from the bundle (the single haptic surface:
  `tap` / `select` / `commit` / `celebrate` / `warn`).
- `DRStepper`: replace `DRHapticBridge.selection()` with `DRHaptic.select()`.
- `LiveWorkoutView` SetRow completion: replace `DRHapticBridge.impactLight()`
  with `DRHaptic.tap()` (the constructive family).
- Delete the private `enum DRHapticBridge` shim from `DRStepper.swift`. No other
  `DRHapticBridge` references may remain in the target.

Acceptance: target compiles with zero `DRHapticBridge` references; stepper steps
fire `select()`, logging a set fires `tap()`.

### Unit 3 — Keypad → canonical bottom overlay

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

### Unit 4 — Finish footer → `DRButton(busy:)`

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

### Unit 5 — Verify & debug

- Regenerate the project (`xcodegen generate`) and build/test via the
  `ios-build-checker` agent (`xcodebuild test`).
- Run in the simulator and confirm: label typography matches the web app and the
  doubled/serif glyphs are gone.
- Add an XCTest asserting `UIFont(name:…, size:)` resolves for one weight of each
  of the three families (a regression guard against a dropped `UIAppFonts`
  entry). Family-name strings tested must match `DRFont`.
- If any glyph artifact survives the font fix, apply systematic-debugging with
  these named suspects: (a) `drShadow(.hard)` (zero-radius offset shadow)
  applied over text-bearing subtrees; (b) `.monospacedDigit()` on a custom font.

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
