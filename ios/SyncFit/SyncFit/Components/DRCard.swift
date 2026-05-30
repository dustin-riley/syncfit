// ============================================================
// Dustin Riley Design System — iOS recipe: DRCard
//
// The SwiftUI parallel of the web `.card`. Consumes DRColor /
// DRRadius / DRShadow / DRRule from ../tokens/Tokens.swift.
//
// Two styles, matching the web:
//   .hard  → canonical card. 1.5px `rule` stroke + block radius (0)
//            + offset hard shadow. Mirrors `.card` / `.card-hard`.
//   .soft  → pre-v0.2 chrome. hairline `border` + md radius + soft
//            shadow. Mirrors `.card--soft`.
//
// Authored for v0.6 alongside DRText. Q-02 trigger: SyncFit's
// PlanDetailCard hand-inlines the soft card recipe verbatim
// (RoundedRectangle(md).fill(surface) + stroke(border) + shadow).
// When dark mode forks the surface/border/shadow values, that
// inline recipe should become `DRCard(style: .soft) { … }`.
// ============================================================

import SwiftUI

// MARK: - Style

public enum DRCardStyle {
    /// Canonical hard-edge card: ink rule + offset shadow, square corners.
    case hard
    /// Soft-chrome card: hairline border + medium radius + soft shadow.
    case soft

    var cornerRadius: CGFloat {
        switch self {
        case .hard: return DRRadius.block   // 0 — square
        case .soft: return DRRadius.md      // 16
        }
    }

    var strokeColor: Color {
        switch self {
        case .hard: return DRColor.rule
        case .soft: return DRColor.border
        }
    }

    var strokeWidth: CGFloat {
        switch self {
        case .hard: return DRRule.width     // 1.5
        case .soft: return 1
        }
    }

    /// Resting elevation.
    var shadow: DRShadow {
        switch self {
        case .hard: return .hard            // 4,4 offset, zero blur
        case .soft: return .sm
        }
    }

    /// Pressed elevation (interactive cards only). Mirrors the web
    /// `.card.interactive:active` state: the hard card's shadow tucks
    /// from 4px to 2px; the soft card stays put.
    var pressedShadow: DRShadow {
        switch self {
        case .hard: return .hardSm          // 2,2
        case .soft: return .sm
        }
    }
}

// MARK: - Surface

/// The card's background chrome: filled rounded-rect + shadow + stroke.
/// Factored out so both the static `DRCard` and the interactive
/// `DRCardButtonStyle` draw an identical surface.
struct DRCardSurface: View {
    let style: DRCardStyle
    var pressed: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius)
        shape
            .fill(DRColor.surface)
            .drShadow(pressed ? style.pressedShadow : style.shadow)
            .overlay(
                shape.strokeBorder(style.strokeColor, lineWidth: style.strokeWidth)
            )
    }
}

// MARK: - Static card

/// A non-interactive card container.
///
///     DRCard {
///         DRText("Heavy lifts", style: .h3)
///         DRText("strength · focus on back squat", style: .bodySm,
///                color: DRColor.textMuted)
///     }
public struct DRCard<Content: View>: View {
    private let style: DRCardStyle
    private let padding: CGFloat
    private let content: Content

    public init(style: DRCardStyle = .hard,
                padding: CGFloat = DRSpace.s5,
                @ViewBuilder content: () -> Content) {
        self.style = style
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRCardSurface(style: style))
    }
}

// MARK: - Interactive card

/// A tappable card. Presses follow the web `.interactive:active`
/// state — the shadow tucks in on press, animated with the system's
/// standard curve at `fast` duration.
///
///     DRCardButton(style: .hard) { openSession() } content: {
///         DRText("Today's session", style: .h3)
///     }
public struct DRCardButton<Content: View>: View {
    private let style: DRCardStyle
    private let padding: CGFloat
    private let action: () -> Void
    private let content: Content

    public init(style: DRCardStyle = .hard,
                padding: CGFloat = DRSpace.s5,
                action: @escaping () -> Void,
                @ViewBuilder content: () -> Content) {
        self.style = style
        self.padding = padding
        self.action = action
        self.content = content()
    }

    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(DRCardButtonStyle(style: style))
    }
}

/// Button style that swaps the surface to its pressed elevation while
/// held. Reusable directly on any `Button` whose label should read as
/// a card.
public struct DRCardButtonStyle: ButtonStyle {
    let style: DRCardStyle

    public init(style: DRCardStyle = .hard) {
        self.style = style
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(DRCardSurface(style: style, pressed: configuration.isPressed))
            .animation(
                .timingCurve(DREase.standard.c1x, DREase.standard.c1y,
                             DREase.standard.c2x, DREase.standard.c2y,
                             duration: DRDuration.fast),
                value: configuration.isPressed
            )
    }
}

// MARK: - Preview

#Preview("Card styles") {
    ScrollView {
        VStack(alignment: .leading, spacing: DRSpace.s5) {

            DRText("Hard (canonical)", style: .monoLabel, color: DRColor.textMuted)
            DRCard(style: .hard) {
                DRText("Heavy lifts", style: .h3)
                DRText("strength · focus on back squat", style: .bodySm,
                       color: DRColor.textMuted)
                    .padding(.top, DRSpace.s1)
            }

            DRText("Soft", style: .monoLabel, color: DRColor.textMuted)
            DRCard(style: .soft) {
                DRText("Long run", style: .h3)
                DRText("endurance · 90 min easy", style: .bodySm,
                       color: DRColor.textMuted)
                    .padding(.top, DRSpace.s1)
            }

            DRText("Interactive (press me)", style: .monoLabel, color: DRColor.textMuted)
            DRCardButton(style: .hard, action: {}) {
                DRText("Today's session", style: .h3)
                DRText("tap to open", style: .bodySm, color: DRColor.textMuted)
                    .padding(.top, DRSpace.s1)
            }
        }
        .padding(DRSpace.s5)
    }
    .background(DRColor.bgIos)
}
