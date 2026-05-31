// ios/SyncFit/SyncFit/Views/Workout/WorkoutSummaryView.swift
// Post-submit recap: stat strip, gold PR card with burst celebration,
// per-lift recap chips. PRs are the server's authoritative verdicts.

import SwiftUI

struct WorkoutSummary: Identifiable {
    let id = UUID()
    let title: String
    let totalSets: Int
    let totalReps: Int
    let volume: Double
    let prs: [WorkoutLogResponse.PRResult]
    let exercises: [Recap]

    struct Recap: Identifiable {
        let id = UUID()
        let name: String
        let sets: [RecapSet]
    }
    struct RecapSet: Identifiable {
        let id = UUID()
        let weight: Double
        let reps: Int
        let isPR: Bool
    }

    init(draft: WorkoutDraft, response: WorkoutLogResponse) {
        self.title = draft.title
        self.prs = response.prs
        let prByName = Dictionary(grouping: response.prs, by: \.exerciseName)

        var recaps: [Recap] = []
        var sets = 0, reps = 0
        var vol = 0.0
        for ex in draft.exercises {
            let done = ex.sets.filter(\.done)
            guard !done.isEmpty else { continue }
            let pr = prByName[ex.name]?.first
            let recapSets = done.map { s in
                RecapSet(weight: s.weight, reps: s.reps,
                         isPR: pr != nil && s.weight == pr!.weight && s.reps == pr!.reps)
            }
            sets += done.count
            reps += done.reduce(0) { $0 + $1.reps }
            vol += done.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
            recaps.append(Recap(name: ex.name, sets: recapSets))
        }
        self.totalSets = sets
        self.totalReps = reps
        self.volume = vol
        self.exercises = recaps
    }
}

struct WorkoutSummaryView: View {
    let summary: WorkoutSummary
    var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstKey = 0

    private var hasPR: Bool { !summary.prs.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                statStrip
                if hasPR { prCard.zIndex(1) }
                ForEach(summary.exercises) { recapCard($0) }
                DRButton("Done", variant: .ink, size: .cta, fullWidth: true, action: onDone)
                    .padding(.top, 8)
            }
            .padding(16)
        }
        .background(DRColor.bgIos.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WORKOUT COMPLETE")
                .font(.custom(DRFont.mono, size: 10)).tracking(0.9)
                .foregroundStyle(DRColor.textMuted)
            Text(summary.title)
                .font(.custom(DRFont.display, size: 28).weight(.heavy))
                .foregroundStyle(DRColor.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var statStrip: some View {
        HStack(spacing: 0) {
            stat("\(summary.totalSets)", "sets")
            divider
            stat("\(summary.totalReps)", "reps")
            divider
            stat(volumeText, "lbs volume")
        }
        .frame(maxWidth: .infinity)
        .background(DRCardSurface(style: .hard))
    }

    private var volumeText: String {
        summary.volume >= 1000
            ? String(format: "%.1fk", summary.volume / 1000)
            : String(Int(summary.volume))
    }

    private func stat(_ value: String, _ unit: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.custom(DRFont.display, size: 28).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.text)
            Text(unit.uppercased()).font(.custom(DRFont.mono, size: 9)).tracking(0.8)
                .foregroundStyle(DRColor.textMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
    }

    private var divider: some View {
        Rectangle().frame(width: DRRule.width).foregroundStyle(DRColor.rule)
    }

    private var prCard: some View {
        Button { if hasPR { burstKey += 1 } } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "trophy.fill").font(.system(size: 13, weight: .bold))
                    Text("\(summary.prs.count) NEW \(summary.prs.count == 1 ? "PR" : "PRS")")
                        .font(.custom(DRFont.mono, size: 11)).tracking(0.8)
                }
                .foregroundStyle(DRColor.prInk)
                ForEach(summary.prs, id: \.exerciseName) { pr in
                    HStack {
                        Text(pr.exerciseName).font(.custom(DRFont.body, size: 15).weight(.semibold))
                            .foregroundStyle(DRColor.prInk)
                        Spacer()
                        Text("\(LiveWorkoutFormat.weight(pr.weight))lb × \(pr.reps)")
                            .font(.custom(DRFont.mono, size: 13)).foregroundStyle(DRColor.prInk)
                        Text("▲ \(LiveWorkoutFormat.weight(pr.deltaLb))lb")
                            .font(.custom(DRFont.mono, size: 12).weight(.bold))
                            .foregroundStyle(DRColor.prInk)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Rectangle().fill(DRColor.pr).drShadow(.hard))
            .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
            // Confetti rides ABOVE the card content and overflows its bounds;
            // the prCard's .zIndex(1) (applied at the call site) keeps the
            // overflow above the recap cards below instead of behind them.
            .overlay { if !reduceMotion { Burst(trigger: burstKey, palette: Self.palette) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(summary.prs.count) new personal records. Tap to replay celebration.")
    }

    private func recapCard(_ recap: WorkoutSummary.Recap) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(recap.name).font(.custom(DRFont.display, size: 16).weight(.bold))
                    .foregroundStyle(DRColor.text)
                Spacer()
                Text("\(recap.sets.count) \(recap.sets.count == 1 ? "set" : "sets")")
                    .font(.custom(DRFont.mono, size: 10)).tracking(0.6)
                    .foregroundStyle(DRColor.textMuted)
            }
            FlowChips(sets: recap.sets)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRCardSurface(style: .hard))
    }

    static let palette: [Color] = [
        DRColor.primary, DRColor.accentOchre, DRColor.accentTeal,
        DRColor.readinessStrained, DRColor.success,
    ]
}

// Simple wrapping row of set chips.
private struct FlowChips: View {
    let sets: [WorkoutSummary.RecapSet]
    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 76), spacing: 8)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(sets) { s in
                HStack(spacing: 2) {
                    Text("\(LiveWorkoutFormat.weight(s.weight))")
                    Text("×").foregroundStyle(DRColor.textMuted)
                    Text("\(s.reps)")
                }
                .font(.custom(DRFont.mono, size: 12).weight(.semibold)).monospacedDigit()
                .foregroundStyle(s.isPR ? DRColor.prInk : DRColor.text)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(s.isPR ? DRColor.pr : DRColor.bg)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
            }
        }
    }
}

// Palette-block burst — 18 blocks radiate out over 900ms. Mirrors the prototype
// Burst (lw-components.jsx + the lw-fly keyframes): each block scales 0.4→1,
// flies out + spins, and — crucially — stays fully opaque for ~85% of the
// flight (fade-in 15%, hold, fade-out 15%) so it reads as the full
// --duration-celebration (900ms), not a quick blip.
private struct Burst: View {
    let trigger: Int
    let palette: [Color]

    private struct Particle: Identifiable {
        let id = UUID()
        let dx: CGFloat
        let dy: CGFloat
        let rot: Double
        let size: CGFloat
    }

    // Spread radially with jitter; lifted up 30pt like the prototype. Computed
    // once so a replay re-runs the same confetti rather than reshuffling.
    @State private var particles: [Particle] = (0..<18).map { i in
        let ang = Double(i) / 18 * 2 * .pi + Double.random(in: -0.5...0.5)
        let dist = Double.random(in: 90...160)
        return Particle(
            dx: CGFloat(cos(ang) * dist),
            dy: CGFloat(sin(ang) * dist - 30),
            rot: Double.random(in: -270...270),
            size: CGFloat(Double.random(in: 7...16)))
    }

    // motion (0→1) drives position + rotation + scale on the ease-out fly curve;
    // opacity rides its own wall-time timeline so it can hold (not fade with the
    // front-loaded motion curve). Both reset to 0 before each launch.
    @State private var motion: CGFloat = 0
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            ForEach(Array(particles.enumerated()), id: \.element.id) { idx, p in
                Rectangle()
                    .fill(palette[idx % palette.count])
                    .frame(width: p.size, height: p.size)
                    .scaleEffect(0.4 + motion * 0.6)
                    .rotationEffect(.degrees(Double(motion) * p.rot))
                    .offset(x: motion * p.dx, y: motion * p.dy)
                    .opacity(opacity)
            }
        }
        .allowsHitTesting(false)
        .onAppear { fire() }
        .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        // Snap back to the start with animations disabled, then launch on the
        // next runloop tick — guarantees the replay always plays forward from 0
        // (never interpolating backward from the previous end state).
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            motion = 0
            opacity = 0
        }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)) { motion = 1 }
            withAnimation(.linear(duration: 0.135)) { opacity = 1 }                 // fade in  (0–15%)
            withAnimation(.easeOut(duration: 0.135).delay(0.765)) { opacity = 0 }   // fade out (85–100%)
        }
    }
}
