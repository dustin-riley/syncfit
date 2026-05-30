// ============================================================
// Dustin Riley Design System — iOS recipe: DRHaptic
//
// The one haptic surface in the system. Every recipe and consumer
// routes feedback through these five methods instead of reaching for
// UIFeedbackGenerator directly — so the mapping from action-semantics
// to physical haptic lives in exactly one place.
//
// This consolidates two earlier shims: DRStepper and the Live Workout
// starter each declared a private `DRHapticBridge`, which (a) collided
// as a duplicate type once both were in the same module and (b) drifted
// on which methods existed. DRHaptic replaces both.
//
// The mapping is the union of two ratified specs — they don't conflict,
// they cover different surfaces:
//
//   Press State Spec §03 — button presses:
//     · filled primary / ink button touch-down → impact-light  → tap()
//     · segmented controls                      → selection     → select()
//     · ghost / secondary                       → silent
//
//   Gesture Vocabulary Spec — the action color-map + gesture triggers:
//     · constructive  (mark complete · log set · confirm)   impact-light  → tap()
//     · neutral/adjust (reschedule · move · flag · toggle)  selection     → select()
//     · destructive   (delete · discard · remove)           impact-medium → commit()
//     · long-press / full-swipe gesture trigger             impact-medium → commit()
//
//   v0.3 token audit — system feedback:
//     · PR / goal reached         notification(.success) → celebrate()
//     · depleted readiness / fail notification(.warning) → warn()
//
// Value-adjust controls (DRStepper, DRNumericKeypad) fire `select()` —
// they're the same family as the segmented control and native UIStepper,
// per the neutral/adjust row of the action map.
// ============================================================

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public enum DRHaptic {

    /// impact-light — affirmative / constructive feedback.
    /// Filled primary & ink button touch-down (Press State §03), and the
    /// constructive action family: mark complete, log set, confirm.
    public static func tap() { impact(.light) }

    /// selection — value adjustment & threshold crossings.
    /// Stepper step, numeric-keypad keypress, segmented / chip toggle,
    /// pull-to-refresh threshold cross, swipe-action snap-open.
    public static func select() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    /// impact-medium — destructive actions and high-commitment gesture
    /// triggers: delete / discard / remove, long-press preview, full-swipe.
    /// (Button-driven destructive confirms feel the button's own touch-down
    /// per Press State; `commit()` is for the gesture-driven commits that
    /// have no button — see Gesture Vocabulary Spec.)
    public static func commit() { impact(.medium) }

    /// notification(.success) — a goal was reached (PR celebration burst).
    public static func celebrate() { notify(.success) }

    /// notification(.warning) — depleted readiness or a failed action.
    public static func warn() { notify(.warning) }

    // MARK: - generators

    #if canImport(UIKit)
    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred()
    }
    private static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
    #else
    private static func impact(_ style: Any) {}
    private static func notify(_ type: Any) {}
    #endif
}
