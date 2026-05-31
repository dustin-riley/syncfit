// ios/SyncFit/SyncFit/Views/Home/ResumeBar.swift
//
// The persistent "workout in progress" affordance, pinned to the bottom of
// Home while a draft exists. Ink fill (reads as system chrome, not content),
// pulsing primed dot, mono progress, primary Resume action.
//
// Safe Area & Grid spec: bottom-anchored, so it clears the home indicator
// (.ignoresSafeArea on the fill, padding restored on content) and is the
// single re-entry point — the plan card's Start CTA disables while live.
//
// Place as an overlay on HomeView's content:
//
//     .safeAreaInset(edge: .bottom) {
//         if let draft = workout.activeDraft {
//             ResumeBar(draft: draft) { sheetDraft = draft }
//         }
//     }

import SwiftUI

struct ResumeBar: View {
    @ObservedObject var draft: WorkoutDraft
    var onResume: () -> Void

    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onResume) {
            HStack(spacing: 12) {
                Circle()
                    .fill(DRColor.readinessPrimed)
                    .frame(width: 9, height: 9)
                    .opacity(pulsing && !reduceMotion ? 0.45 : 1)
                    .scaleEffect(pulsing && !reduceMotion ? 0.8 : 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.title)
                        .font(.custom(DRFont.display, size: 15).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("In progress · \(draft.completedSets) of \(draft.totalSets) sets logged".uppercased())
                        .font(.custom(DRFont.mono, size: 10)).tracking(0.6)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Text("Resume").font(.custom(DRFont.body, size: 13).weight(.semibold))
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(DRColor.onPrimary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(DRColor.primary)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip).strokeBorder(DRColor.onPrimary, lineWidth: DRRule.width))
                .clipShape(RoundedRectangle(cornerRadius: DRRadius.chip))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(
                DRColor.rule
                    .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
            )
        }
        .buttonStyle(.plain)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulsing = true }
        }
    }
}

#Preview("Resume bar") {
    VStack {
        Spacer()
        ResumeBar(
            draft: .fromPlan(.init(
                dayOfWeek: 3, title: "Heavy lifts", notes: "", modality: "strength",
                exercises: [.init(id: "1", name: "Back squat", targetSets: 4, targetReps: 5, targetWeight: 250)])),
            onResume: {})
    }
    .background(DRColor.bgIos)
}
