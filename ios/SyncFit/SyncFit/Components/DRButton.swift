// ============================================================
// Dustin Riley Design System — iOS recipe: DRButton
//
// The SwiftUI parallel of the web `.btn`. Consumes DRColor /
// DRRadius / DRShadow / DRRule / DRSpace / DREase / DRDuration /
// DRTapTarget from ../tokens/Tokens.swift, and DRText for the label.
//
// Authored alongside the Live Workout milestone. Q-02 trigger:
// SyncFit's first action-bearing surface (the live session's
// "Finish workout" CTA, the finish/discard confirm buttons) needs
// the canonical hard-edge button — 1.5px ink rule + 2px offset
// shadow that tucks to flush on press, exactly as `.btn` does on
// web. Until now SyncFit hand-rolled Buttons with `.system` fonts
// and ad-hoc fills; this is the chokepoint that fixes it.
//
// Variants mirror the web set (.btn / --ink / --ghost / --secondary
// / --danger) plus the size modifier (--cta). Hover has no iOS
// parallel; the press state is the one that carries over. Reduce
// Motion drops the translate but keeps the background shift, per
// the web `prefers-reduced-motion` rule.
// ============================================================

import SwiftUI

// MARK: - Variant + size

public enum DRButtonVariant {
    case primary     // orange filled            (.btn)
    case ink         // near-black filled        (.btn--ink)
    case ghost       // transparent, ink label   (.btn--ghost)
    case secondary   // paper filled, ink-ruled  (.btn--secondary)
    case danger      // destructive confirm       (.btn--danger)

    var fill: Color {
        switch self {
        case .primary:   return DRColor.primary
        case .ink:       return DRColor.rule
        case .ghost:     return .clear
        case .secondary: return DRColor.surface
        case .danger:    return DRColor.error
        }
    }
    var pressedFill: Color {
        switch self {
        case .primary:   return DRColor.primaryPressed
        case .ink:       return Color(hex: 0x0E0B08)
        case .ghost:     return DRColor.surfaceSunken
        case .secondary: return DRColor.border
        case .danger:    return Color(hex: 0x7A2922)
        }
    }
    var label: Color {
        switch self {
        case .primary, .ink, .danger: return .white
        case .ghost, .secondary:      return DRColor.rule
        }
    }
    /// Ghost has no structural stroke or shadow (it reads as text+hit-area).
    var hasChrome: Bool { self != .ghost }
}

public enum DRButtonSize {
    case standard   // .btn          · 44pt floor
    case cta        // .btn--cta     · 48pt comfortable

    var minHeight: CGFloat {
        switch self {
        case .standard: return DRTapTarget.min
        case .cta:      return DRTapTarget.comfortable
        }
    }
    var hPadding: CGFloat { self == .cta ? 28 : 22 }
    var fontSize: CGFloat { self == .cta ? 15 : 14 }
}

// MARK: - ButtonStyle

/// Hard-edge press behaviour shared by every DRButton. At rest the
/// button casts a 2×2 ink shadow; on press it slides into that offset
/// and the shadow collapses to zero — the web `.btn:active` metaphor.
public struct DRButtonStyle: ButtonStyle {
    let variant: DRButtonVariant
    let size: DRButtonSize
    let fullWidth: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(variant: DRButtonVariant = .primary,
                size: DRButtonSize = .standard,
                fullWidth: Bool = false) {
        self.variant = variant
        self.size = size
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: DRRadius.chip)
        let offset: CGFloat = (pressed && !reduceMotion) ? 2 : 0

        return configuration.label
            .font(.custom(DRFont.body, size: size.fontSize).weight(.semibold))
            .foregroundStyle(variant.label)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: size.minHeight)
            .padding(.horizontal, size.hPadding)
            // Rest shadow = hardSm (2,2); collapses on press. Cast it from the
            // filled shape only — applying it to the whole composite makes the
            // strokeBorder overlay shadow too, which reads as a doubled outline
            // instead of a solid hard edge.
            .background(
                shape.fill(pressed ? variant.pressedFill : variant.fill)
                    .drShadow(variant.hasChrome && !pressed ? .hardSm : DRShadow(color: .clear, radius: 0, x: 0, y: 0))
            )
            .overlay(
                variant.hasChrome
                    ? shape.strokeBorder(DRColor.rule, lineWidth: DRRule.width)
                    : nil
            )
            .offset(x: offset, y: offset)
            .contentShape(shape)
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

// MARK: - Convenience view

/// Drop-in button. Pass a string for the common text case, or use the
/// `DRButtonStyle` directly on any `Button` whose label is custom.
///
///     DRButton("Finish workout", variant: .primary, size: .cta,
///              fullWidth: true) { finish() }
///     DRButton("Discard workout", variant: .danger) { confirmDiscard() }
public struct DRButton: View {
    private let title: String
    private let systemImage: String?
    private let variant: DRButtonVariant
    private let size: DRButtonSize
    private let fullWidth: Bool
    private let busy: Bool
    private let busyTitle: String?
    private let action: () -> Void

    public init(_ title: String,
                systemImage: String? = nil,
                variant: DRButtonVariant = .primary,
                size: DRButtonSize = .standard,
                fullWidth: Bool = false,
                busy: Bool = false,
                busyTitle: String? = nil,
                action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.size = size
        self.fullWidth = fullWidth
        self.busy = busy
        self.busyTitle = busyTitle
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: DRSpace.s2) {
                if busy {
                    DRLoader(size: size.fontSize + 3, tint: variant.label)
                    Text(busyTitle ?? title)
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

// MARK: - Preview

#Preview("Button variants") {
    VStack(alignment: .leading, spacing: DRSpace.s4) {
        DRText("Variants", style: .monoLabel, color: DRColor.textMuted)
        HStack(spacing: DRSpace.s3) {
            DRButton("open it", variant: .primary) {}
            DRButton("read more", variant: .ink) {}
            DRButton("cancel", variant: .ghost) {}
        }
        DRButton("save draft", variant: .secondary) {}

        DRText("Primary CTA · 48pt", style: .monoLabel, color: DRColor.textMuted)
            .padding(.top, DRSpace.s3)
        DRButton("Finish workout", systemImage: "flag.fill",
                 variant: .primary, size: .cta, fullWidth: true) {}

        DRText("Destructive confirm", style: .monoLabel, color: DRColor.textMuted)
            .padding(.top, DRSpace.s3)
        DRButton("Discard workout", systemImage: "trash",
                 variant: .danger, size: .cta, fullWidth: true) {}
        DRButton("Cancel", variant: .ghost, fullWidth: true) {}
    }
    .padding(DRSpace.s5)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(DRColor.bgIos)
}
