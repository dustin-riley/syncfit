// ============================================================
// Dustin Riley Design System — iOS recipe: DRStepper (NEW · v0.6)
//
// The set-entry primitive for logging reps and weight in the Live
// Workout flow. No web parallel today — this is an iOS-first recipe
// (Q-02: "absence on either side is no current need"). When a web
// surface needs the same control, a `.stepper` recipe is the normal
// next step; the token consumption here is the reference.
//
// Shape: a hard-edge − / value / + control. Consumes DRColor /
// DRRadius / DRRule / DREase / DRDuration / DRTapTarget. The
// numeric value renders on the mono face (the `.fig` treatment —
// tabular, slashed-zero) so stacked rows lock into columns.
//
// Behaviour mirrors the prototype:
//   · tap −/+            → one step
//   · press-and-hold     → repeat, accelerating (320ms → 60ms)
//   · tap the value      → `onEdit` fires; the consumer raises the
//                          numeric keypad for precise entry (the
//                          tap-to-type fallback)
// The whole control clears the 44pt HIG floor via minHeight.
// ============================================================

import SwiftUI

public struct DRStepper: View {
    @Binding var value: Double
    let unit: String
    let step: Double
    let range: ClosedRange<Double>
    /// How to render the number (e.g. integer reps vs. "BW" for 0 lb).
    let format: (Double) -> String
    /// Tap-to-type fallback — the consumer surfaces the numeric keypad.
    let onEdit: (() -> Void)?

    @State private var holdTask: Task<Void, Never>?

    public init(value: Binding<Double>,
                unit: String,
                step: Double = 1,
                range: ClosedRange<Double> = 0...9999,
                format: @escaping (Double) -> String = { v in
                    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
                },
                onEdit: (() -> Void)? = nil) {
        self._value = value
        self.unit = unit
        self.step = step
        self.range = range
        self.format = format
        self.onEdit = onEdit
    }

    private func bump(_ dir: Double) {
        let next = (value + dir * step).clamped(to: range)
        if next != value {
            value = next
            DRHapticBridge.selection()   // optional; no-op if DRHaptic absent
        }
    }

    /// Press-and-hold repeat with easing acceleration.
    private func startHold(_ dir: Double) {
        bump(dir)
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            var delay: UInt64 = 320_000_000
            try? await Task.sleep(nanoseconds: delay)
            while !Task.isCancelled {
                bump(dir)
                delay = max(60_000_000, UInt64(Double(delay) * 0.82))
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }
    private func stopHold() { holdTask?.cancel(); holdTask = nil }

    public var body: some View {
        HStack(spacing: 0) {
            stepButton(symbol: "minus", dir: -1)
                .accessibilityLabel("decrease \(unit)")

            Button { onEdit?() } label: {
                VStack(spacing: 1) {
                    Text(format(value))
                        .font(.custom(DRFont.mono, size: 17).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DRColor.text)
                    Text(unit.uppercased())
                        .font(.custom(DRFont.mono, size: 8.5))
                        .tracking(0.7)
                        .foregroundStyle(DRColor.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(Rectangle().frame(width: DRRule.width).foregroundStyle(DRColor.rule), alignment: .leading)
                .overlay(Rectangle().frame(width: DRRule.width).foregroundStyle(DRColor.rule), alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            stepButton(symbol: "plus", dir: 1)
                .accessibilityLabel("increase \(unit)")
        }
        .frame(minHeight: DRTapTarget.min)
        .background(DRColor.bg)
        .overlay(
            RoundedRectangle(cornerRadius: DRRadius.chip)
                .strokeBorder(DRColor.rule, lineWidth: DRRule.width)
        )
        .clipShape(RoundedRectangle(cornerRadius: DRRadius.chip))
    }

    private func stepButton(symbol: String, dir: Double) -> some View {
        // A bare label whose press is driven by a long-press gesture so we
        // can run the accelerating repeat; a plain tap still yields one step.
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(DRColor.rule)
            .frame(width: 36)
            .frame(maxHeight: .infinity)
            .background(DRColor.surface)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if holdTask == nil { startHold(dir) } }
                    .onEnded { _ in stopHold() }
            )
    }
}

// MARK: - Haptic bridge (decoupled)

/// DRStepper wants the `selection` haptic on each step (Gesture
/// Vocabulary spec), but DRHaptic may not have landed yet. This thin
/// bridge no-ops until it does, so the recipe compiles standalone.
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

private extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self {
        min(max(self, r.lowerBound), r.upperBound)
    }
}

// MARK: - Preview

#Preview("Stepper") {
    struct Demo: View {
        @State var weight: Double = 250
        @State var reps: Double = 5
        var body: some View {
            VStack(alignment: .leading, spacing: DRSpace.s5) {
                DRText("Weight · step 5", style: .monoLabel, color: DRColor.textMuted)
                DRStepper(value: $weight, unit: "lbs", step: 5, range: 0...905,
                          format: { $0 == 0 ? "BW" : String(Int($0)) }) {}
                    .frame(width: 160)

                DRText("Reps · step 1", style: .monoLabel, color: DRColor.textMuted)
                DRStepper(value: $reps, unit: "reps", step: 1, range: 1...99) {}
                    .frame(width: 140)
            }
            .padding(DRSpace.s5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(DRColor.bgIos)
        }
    }
    return Demo()
}
