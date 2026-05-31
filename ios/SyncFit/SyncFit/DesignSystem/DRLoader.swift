// ============================================================
// Dustin Riley Design System — iOS recipe: DRLoader
//
// The bar-curl busy indicator. Artwork is the shared
// loader-bar-curl.svg (asset catalog); motion is the per-platform
// recipe from the Bar Curl Loader Spec §06 — the bar rotates ±26°
// around its midpoint on the web cubic-bezier(0.4,0,0.6,1), 1400ms
// full cycle (700ms each half). Reduce Motion stretches the cycle
// to 2800ms; it never stops (a frozen loader reads as broken).
// ============================================================

import SwiftUI

public struct DRLoader: View {
    public var size: CGFloat
    public var tint: Color

    @State private var rotating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 32, tint: Color = DRColor.primary) {
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        Image("loader-bar-curl")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(rotating ? 26 : -26))
            .animation(
                .timingCurve(0.4, 0, 0.6, 1, duration: reduceMotion ? 1.4 : 0.7)
                    .repeatForever(autoreverses: true),
                value: rotating
            )
            .onAppear { rotating = true }
            .accessibilityLabel("Loading")
    }
}
