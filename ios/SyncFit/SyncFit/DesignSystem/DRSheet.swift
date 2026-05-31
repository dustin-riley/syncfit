// ============================================================
// Dustin Riley Design System — iOS recipe: DRSheet
//
// The SwiftUI parallel of the web `.sheet`. Consumes DRColor /
// DRRadius / DRRule / DRSpace and DRText / DRButton. Mirrors the
// Sheets & Modals spec: shared visual treatment (radius, ink top
// border, inverted hard shadow, grabber, head/body/foot), shared
// detent VOCABULARY (compact / medium / large / full), forked
// detent APPLICATION (iOS uses .presentationDetents, which gives
// drag-to-resize + swipe-to-dismiss for free).
//
// Authored alongside the Live Workout milestone. Q-02 trigger: the
// live session uses three sheets — finish confirm, discard confirm
// (destructive), and the add/swap exercise picker. Rather than each
// hand-rolling chrome, they compose DRSheetScaffold + DRDetent.
//
// Usage — drive presentation with the native .sheet, then map the
// detent vocabulary onto it and scaffold the content:
//
//     .sheet(isPresented: $showPicker) {
//         DRSheetScaffold(title: "Add lift", detents: [.large]) {
//             ExercisePickerBody(...)
//         }
//     }
// ============================================================

import SwiftUI

// MARK: - Detent vocabulary

public enum DRDetent {
    case compact   // ~33% · single-action prompts (confirm)
    case medium    // ~60% · focused output, short forms (default)
    case large     // ~90% · deep sub-views with their own scroll
    case full      // cover · multi-step flows (no grabber, no scrim)

    public var swiftUIValue: PresentationDetent {
        switch self {
        case .compact: return .fraction(0.33)
        case .medium:  return .fraction(0.60)
        case .large:   return .fraction(0.92)
        case .full:    return .large
        }
    }
    var showsGrabber: Bool { self != .full }
}

public extension Set where Element == PresentationDetent {
    /// Map a list of DRDetents onto the native detent set.
    static func dr(_ detents: [DRDetent]) -> Set<PresentationDetent> {
        Set(detents.map(\.swiftUIValue))
    }
}

// MARK: - Scaffold

/// Wraps sheet content in the canonical chrome: grabber + optional
/// head (title / close) + scrollable body + optional pinned footer.
/// Apply the matching `.presentationDetents` via the modifier helper
/// so the look and the native behaviour stay in lockstep.
public struct DRSheetScaffold<Body: View, Footer: View>: View {
    let title: String?
    let detents: [DRDetent]
    let onClose: (() -> Void)?
    @ViewBuilder var content: () -> Body
    @ViewBuilder var footer: () -> Footer

    public init(title: String? = nil,
                detents: [DRDetent] = [.medium],
                onClose: (() -> Void)? = nil,
                @ViewBuilder content: @escaping () -> Body,
                @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }) {
        self.title = title
        self.detents = detents
        self.onClose = onClose
        self.content = content
        self.footer = footer
    }

    private var primaryDetent: DRDetent { detents.first ?? .medium }

    public var body: some View {
        VStack(spacing: 0) {
            if primaryDetent.showsGrabber {
                Capsule()
                    .fill(DRColor.textMuted.opacity(0.55))
                    .frame(width: 36, height: 4)
                    .padding(.top, DRSpace.s2)
            }

            if let title {
                HStack(alignment: .center, spacing: DRSpace.s3) {
                    DRText(title, style: .h3)
                    Spacer(minLength: DRSpace.s3)
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DRColor.rule)
                                .frame(width: 28, height: 28)
                                .background(DRColor.surface)
                                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                                .drShadow(.hardSm)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 12)
                .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .bottom)
            }

            ScrollView { content().padding(.horizontal, 18).padding(.vertical, 12) }

            let foot = footer()
            if !(foot is EmptyView) {
                foot
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(DRColor.surface)
                    .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DRColor.bgIos)
        .presentationDetents(.dr(detents))
        .presentationDragIndicator(.hidden)   // we draw our own grabber
        .presentationCornerRadius(14)
    }
}

// MARK: - Destructive / proceed confirm

/// The compact confirm composition (spec §04): icon + title + copy,
/// then a primary/destructive action stacked above a ghost Cancel.
/// No separate class on web — same idea here, one ready-made view.
///
///     .sheet(isPresented: $confirmDiscard) {
///         DRConfirmSheet(
///             variant: .danger, systemImage: "trash",
///             title: "Discard this workout?",
///             message: "Heavy lifts · 4 logged sets. This can't be undone.",
///             confirmTitle: "Discard workout",
///             onConfirm: discard, onCancel: { confirmDiscard = false })
///     }
public struct DRConfirmSheet: View {
    public enum Variant { case proceed, danger }

    let variant: Variant
    let systemImage: String
    let title: String
    let message: String
    let confirmTitle: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    public init(variant: Variant = .proceed,
                systemImage: String,
                title: String,
                message: String,
                confirmTitle: String,
                onConfirm: @escaping () -> Void,
                onCancel: @escaping () -> Void) {
        self.variant = variant
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    private var tint: Color { variant == .danger ? DRColor.readinessDepleted : DRColor.readinessPrimed }

    public var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(DRColor.textMuted.opacity(0.55)).frame(width: 36, height: 4)
                .padding(.top, DRSpace.s2)

            VStack(spacing: DRSpace.s2) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(tint)
                    .padding(.bottom, DRSpace.s1)
                DRText(title, style: .h4, color: variant == .danger ? DRColor.readinessDepleted : DRColor.text)
                    .multilineTextAlignment(.center)
                DRText(message, style: .bodySm, color: DRColor.textMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, DRSpace.s4)
            .padding(.horizontal, 18)

            VStack(spacing: DRSpace.s2) {
                DRButton(confirmTitle,
                         variant: variant == .danger ? .danger : .primary,
                         size: .cta, fullWidth: true, action: onConfirm)
                DRButton("Cancel", variant: .ghost, size: .cta, fullWidth: true, action: onCancel)
            }
            .padding(.horizontal, 18)
            .padding(.top, DRSpace.s4)
            .padding(.bottom, DRSpace.s5)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .background(DRColor.bg)
        .presentationDetents(.dr([.compact]))
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(14)
    }
}

// MARK: - Preview

#Preview("Confirm · discard") {
    Color(DRColor.bgIos).ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            DRConfirmSheet(
                variant: .danger, systemImage: "trash",
                title: "Discard this workout?",
                message: "Heavy lifts · 4 logged sets. This can't be undone.",
                confirmTitle: "Discard workout",
                onConfirm: {}, onCancel: {})
        }
}
