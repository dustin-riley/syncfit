// ============================================================
// Dustin Riley Design System — iOS recipe: DRText
//
// The SwiftUI parallel of the web type system. Consumes DRFont /
// DRFontSize / DRLineHeight from ../tokens/Tokens.swift and binds
// each style to an iOS Dynamic Type anchor via
// Font.custom(_:size:relativeTo:), so the user's text-size setting
// still scales the result.
//
// Authored for v0.6 as the first SwiftUI recipe (Q-02 trigger:
// SyncFit's screens hard-code .font(.system(size:)) everywhere,
// which bypasses the type scale, the Outfit/DM Sans families, and
// Dynamic Type. DRText is the chokepoint that fixes all three —
// and the place per-scheme color lands for the dark-mode milestone.
//
// Mapping + clamp policy: ../specs/Dynamic Type Spec.html (§02).
// Base sizes come from DRFontSize (v0.5 scale); where the spec's
// example sizes differ (e.g. metric 76 vs 96) the spec predates the
// v0.5 metric rescale — the clamp *factors* are what carry forward.
// ============================================================

import SwiftUI

// MARK: - Style

/// A semantic type token. Each case knows its base size, family,
/// weight, Dynamic Type anchor, line-height, tracking, and clamp.
public enum DRTextStyle {
    // Display + headings (Outfit)
    case display, h1, h2, h3, h4, h5
    // Body (DM Sans)
    case bodyLg, body, bodySm, caption
    // Metric readouts (Outfit) — big numbers, tight clamps
    case metricSm, metricMd, metricLg, metricXl
    // Mono UI label / eyebrow / chip text (JetBrains Mono)
    case monoLabel

    /// Base point size, from DRFontSize (1rem = 16pt).
    public var size: CGFloat {
        switch self {
        case .display:  return DRFontSize.display
        case .h1:       return DRFontSize.h1
        case .h2:       return DRFontSize.h2
        case .h3:       return DRFontSize.h3
        case .h4:       return DRFontSize.h4
        case .h5:       return DRFontSize.h5
        case .bodyLg:   return DRFontSize.bodyLg
        case .body:     return DRFontSize.body
        case .bodySm:   return DRFontSize.bodySm
        case .caption:  return DRFontSize.caption
        case .metricSm: return DRFontSize.metricSm
        case .metricMd: return DRFontSize.metricMd
        case .metricLg: return DRFontSize.metricLg
        case .metricXl: return DRFontSize.metricXl
        case .monoLabel: return 11   // caption2-class UI label
        }
    }

    /// Font family name (resolved by Font.custom). Outfit for
    /// display/metric, DM Sans for body, JetBrains Mono for labels.
    public var family: String {
        switch self {
        case .display, .h1, .h2, .h3, .h4, .h5,
             .metricSm, .metricMd, .metricLg, .metricXl:
            return DRFont.display
        case .bodyLg, .body, .bodySm, .caption:
            return DRFont.body
        case .monoLabel:
            return DRFont.mono
        }
    }

    /// Resting (non-Bold-Text) weight.
    public var weight: Font.Weight {
        switch self {
        case .display, .h1, .metricSm, .metricMd, .metricLg, .metricXl:
            return .bold
        case .h2, .h3, .h4:
            return .semibold
        case .h5, .monoLabel:
            return .medium
        case .bodyLg, .body, .bodySm, .caption:
            return .regular
        }
    }

    /// Dynamic Type anchor — the system text style the custom font
    /// inherits scaling from. See spec §02 mapping table.
    public var anchor: Font.TextStyle {
        switch self {
        case .display, .h1, .metricLg, .metricXl: return .largeTitle
        case .h2, .metricMd:                      return .title
        case .h3:                                 return .title2
        case .h4:                                 return .title3
        case .bodyLg:                             return .body
        case .h5, .body:                          return .callout
        case .bodySm, .metricSm:                  return .subheadline
        case .caption:                            return .caption
        case .monoLabel:                          return .caption2
        }
    }

    /// Line-height multiplier, from DRLineHeight (metrics run tight).
    public var lineHeight: CGFloat {
        switch self {
        case .display:  return DRLineHeight.display
        case .h1:       return DRLineHeight.h1
        case .h2:       return DRLineHeight.h2
        case .h3:       return DRLineHeight.h3
        case .h4:       return DRLineHeight.h4
        case .h5:       return DRLineHeight.h5
        case .bodyLg:   return DRLineHeight.bodyLg
        case .body:     return DRLineHeight.body
        case .bodySm:   return DRLineHeight.bodySm
        case .caption, .monoLabel: return DRLineHeight.caption
        case .metricSm, .metricMd, .metricLg, .metricXl: return 1.0
        }
    }

    /// Tracking as a fraction of the font size (CSS letter-spacing in
    /// em). Tokens.swift defers tracking to DRText; values mirror the
    /// spec's letter-spacing: tight on big display/metric, open on the
    /// mono label. Multiply by `size` to get points (see `kerning`).
    public var trackingEm: CGFloat {
        switch self {
        case .display:                          return -0.025
        case .h1, .metricLg, .metricXl:         return -0.020
        case .metricMd, .metricSm, .h2:         return -0.015
        case .h3, .h4:                          return -0.010
        case .h5:                               return -0.005
        case .bodyLg, .body, .bodySm:           return  0.0
        case .caption:                          return  0.01
        case .monoLabel:                        return  0.08
        }
    }

    /// Point kerning to apply via `.kerning()`.
    public var kerning: CGFloat { size * trackingEm }

    /// Extra inter-line spacing for `.lineSpacing()` (SwiftUI's
    /// lineSpacing is additive, not a multiplier): size × (lh − 1).
    public var lineSpacing: CGFloat { size * (lineHeight - 1) }

    /// Upper bound on Dynamic Type growth, or nil for uncapped (scales
    /// to AX5). Metrics clamp tight, display soft, body/labels free —
    /// see spec §02 "why clamp". The clamp is applied at the *view*
    /// level (a subtree modifier), never baked into the font.
    public var maxDynamicType: DynamicTypeSize? {
        switch self {
        case .metricSm, .metricMd, .metricLg, .metricXl:
            return .accessibility1          // ≈ 1.4–1.5×
        case .display, .h1:
            return .accessibility2          // ≈ 1.6–1.8×
        default:
            return nil                      // uncapped to AX5
        }
    }

    /// The resolved `Font`. When Bold Text accessibility is on, the
    /// resting weight bumps one step heavier. Outfit (400–800) and
    /// DM Sans (400–700) both ship enough weights to absorb the bump.
    public func font(bold: Bool) -> Font {
        let w = bold ? weight.drBumped : weight
        return Font.custom(family, size: size, relativeTo: anchor).weight(w)
    }
}

// MARK: - Weight bump (Bold Text)

extension Font.Weight {
    /// One step heavier, for the `.legibilityWeight == .bold` path.
    var drBumped: Font.Weight {
        switch self {
        case .ultraLight: return .thin
        case .thin:       return .light
        case .light:      return .regular
        case .regular:    return .medium
        case .medium:     return .semibold
        case .semibold:   return .bold
        case .bold:       return .heavy
        case .heavy:      return .black
        default:          return .black
        }
    }
}

// MARK: - Dynamic Type clamp modifier

/// Applies a per-subtree Dynamic Type ceiling when the style defines
/// one. Kept as a modifier (not a font property) because SwiftUI's
/// dynamicTypeSize governs the whole subtree — see spec §03.
private struct DRDynamicTypeClamp: ViewModifier {
    let max: DynamicTypeSize?
    func body(content: Content) -> some View {
        if let max {
            content.dynamicTypeSize(...max)
        } else {
            content
        }
    }
}

// MARK: - View

/// Drop-in text view. Reads `.legibilityWeight` from the environment
/// so Bold Text support is automatic — the view rebuilds when the
/// user toggles the setting, no observers needed.
///
///     DRText("Heavy lifts", style: .h3)
///     DRText("76", style: .metricLg, color: DRColor.primary)
public struct DRText: View {
    @Environment(\.legibilityWeight) private var legibility

    private let content: String
    private let style: DRTextStyle
    private let color: Color

    public init(_ content: String,
                style: DRTextStyle,
                color: Color = DRColor.text) {
        self.content = content
        self.style = style
        self.color = color
    }

    public var body: some View {
        Text(content)
            .font(style.font(bold: legibility == .bold))
            .kerning(style.kerning)
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(color)
            .modifier(DRDynamicTypeClamp(max: style.maxDynamicType))
    }
}

// MARK: - Modifier form

/// Apply a DRText style to any view (e.g. a `Text` built with
/// interpolation, or a `Label`). Same resolution as `DRText`.
///
///     Text("\(value) ms").drTextStyle(.metricMd)
public extension View {
    func drTextStyle(_ style: DRTextStyle,
                     color: Color = DRColor.text,
                     bold legibilityBold: Bool = false) -> some View {
        self
            .font(style.font(bold: legibilityBold))
            .kerning(style.kerning)
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(color)
            .modifier(DRDynamicTypeClamp(max: style.maxDynamicType))
    }
}

// MARK: - Preview

#Preview("Type scale") {
    ScrollView {
        VStack(alignment: .leading, spacing: DRSpace.s4) {
            DRText("Display", style: .display)
            DRText("Heading 1", style: .h1)
            DRText("Heading 2", style: .h2)
            DRText("Card title — H3", style: .h3)
            DRText("Lede / body large", style: .bodyLg, color: DRColor.textMuted)
            DRText("Default body text sits here and wraps across a couple of lines to show line-height.", style: .body)
            DRText("Secondary meta", style: .bodySm, color: DRColor.textMuted)
            DRText("HEART-RATE VARIABILITY", style: .monoLabel, color: DRColor.textMuted)
            DRText("76", style: .metricLg, color: DRColor.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DRSpace.s5)
    }
    .background(DRColor.bgIos)
}
