// ============================================================
// Dustin Riley Design System — iOS recipe: DRNumericKeypad
//
// The tap-to-type fallback for DRStepper. iOS-first, like DRStepper —
// no web parallel yet (the web set-entry surface uses a native numeric
// input). Q-02 trigger: the Live Workout set-entry decision is "stepper
// WITH keypad fallback", so tapping a stepper's value must raise a
// precise-entry keypad. That fallback now has a recipe to call.
//
// Hard-edge keys (1.5px ink rule + 2px offset shadow, tucking flush on
// press, exactly like DRButton). Bottom-anchored — present it as a
// safe-area inset / overlay under the field being edited. Each keypress
// fires `DRHaptic.select()`: value entry is the neutral/adjust family
// (same as DRStepper and the segmented control), per the Gesture
// Vocabulary action map.
// ============================================================

import SwiftUI

public struct DRNumericKeypad: View {
    public enum Mode { case integer, decimal }   // reps vs. weight

    @Binding var value: Double
    let mode: Mode
    let unitLabel: String        // "weight · lbs" / "reps"
    let primaryTitle: String     // "Next · reps" / "Done"
    let onPrimary: () -> Void
    let format: (Double) -> String

    /// Working buffer. Empty = show the current value as a placeholder;
    /// the first keypress starts a fresh entry (matches the prototype).
    @State private var buffer: String = ""

    public init(value: Binding<Double>,
                mode: Mode,
                unitLabel: String,
                primaryTitle: String,
                format: @escaping (Double) -> String = { v in
                    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
                },
                onPrimary: @escaping () -> Void) {
        self._value = value
        self.mode = mode
        self.unitLabel = unitLabel
        self.primaryTitle = primaryTitle
        self.format = format
        self.onPrimary = onPrimary
    }

    private var display: String { buffer.isEmpty ? format(value) : buffer }

    public var body: some View {
        VStack(spacing: 7) {
            // header — label + live value
            HStack {
                Text(unitLabel.uppercased())
                    .font(.custom(DRFont.mono, size: 10)).tracking(0.8)
                    .foregroundStyle(DRColor.textMuted)
                Spacer()
                Text(display)
                    .font(.custom(DRFont.mono, size: 22).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(DRColor.text)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)

            // 3×4 grid
            let cols = Array(repeating: GridItem(.flexible(), spacing: 7), count: 3)
            LazyVGrid(columns: cols, spacing: 7) {
                ForEach(1...9, id: \.self) { n in key("\(n)") { input("\(n)") } }
                // decimal (weight only)
                if mode == .decimal {
                    key(".") { input(".") }
                } else {
                    Color.clear.frame(height: 50)
                }
                key("0") { input("0") }
                key(systemImage: "delete.left") { input("del") }
            }

            // primary action — full width, primary fill
            Button(action: onPrimary) {
                Text(primaryTitle)
                    .font(.custom(DRFont.body, size: 15).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(DRColor.primary)
                    .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                        .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                    .clipShape(RoundedRectangle(cornerRadius: DRRadius.chip))
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 26)
        .background(
            DRColor.surfaceSunken
                .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: keys

    private func key(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.custom(DRFont.display, size: 22).weight(.bold))
                .foregroundStyle(DRColor.text)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(DRColor.bg)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                .clipShape(RoundedRectangle(cornerRadius: DRRadius.chip))
        }
        .buttonStyle(KeyButtonStyle())
    }

    private func key(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DRColor.rule)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(DRColor.surface)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                .clipShape(RoundedRectangle(cornerRadius: DRRadius.chip))
        }
        .buttonStyle(KeyButtonStyle())
    }

    // MARK: input

    private func input(_ k: String) {
        DRHaptic.select()           // value entry = neutral/adjust family
        var next = buffer
        switch k {
        case "del":
            next = String(next.dropLast())
        case ".":
            guard mode == .decimal, !next.contains(".") else { return }
            next = next.isEmpty ? "0." : next + "."
        default:
            // cap at 5 significant chars; leading-zero replace
            guard next.replacingOccurrences(of: ".", with: "").count < 5 else { return }
            next = (next == "0" ? "" : next) + k
        }
        buffer = next
        commit(next)
    }

    private func commit(_ str: String) {
        if str.isEmpty || str == "." { value = 0; return }
        switch mode {
        case .integer: value = Double(Int(str) ?? 0)
        case .decimal: value = Double(str) ?? 0
        }
    }
}

/// Hard-edge key press: slide into the 2px offset, collapse the shadow.
private struct KeyButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let off: CGFloat = (pressed && !reduceMotion) ? 2 : 0
        return configuration.label
            .drShadow(pressed ? DRShadow(color: .clear, radius: 0, x: 0, y: 0) : .hardSm)
            .offset(x: off, y: off)
            .animation(.timingCurve(DREase.standard.c1x, DREase.standard.c1y,
                                    DREase.standard.c2x, DREase.standard.c2y,
                                    duration: DRDuration.fast), value: pressed)
    }
}

// MARK: - Preview

#Preview("Numeric keypad") {
    struct Demo: View {
        @State private var weight: Double = 250
        var body: some View {
            VStack {
                Spacer()
                Text("weight: \(Int(weight)) lb")
                    .font(.custom(DRFont.mono, size: 14)).foregroundStyle(DRColor.textMuted)
                DRNumericKeypad(value: $weight, mode: .decimal,
                                unitLabel: "weight · lbs", primaryTitle: "Next · reps") {}
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DRColor.bgIos)
        }
    }
    return Demo()
}
