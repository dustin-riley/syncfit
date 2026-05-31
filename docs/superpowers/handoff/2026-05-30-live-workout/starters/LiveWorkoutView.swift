// ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
//
// STARTER for the Live Workout feature. Composes the v0.6 recipes
// (DRButton, DRStepper, DRConfirmSheet) over the consumer-owned
// WorkoutDraft model. Mirrors the reference prototype, Live Workout.html.
//
// This is a scaffold, not the finished feature: the exercise picker and
// numeric keypad are stubbed as `// TODO(consumer)` sheets, and the
// summary/celebration is its own screen (WorkoutSummaryView) not included
// here. Everything that IS here is wired and should compile against the
// current token + recipe layer.
//
// Surface decision (cover vs sheet) is still open — this starter uses the
// recommended full-screen cover. Present it from HomeView with:
//
//     .fullScreenCover(item: $session.activeDraft) { draft in
//         LiveWorkoutView(draft: draft,
//                         onMinimize: { /* keep draft, dismiss */ },
//                         onSubmit: { log in await session.submitWorkout(log) },
//                         onDiscard: { session.discardDraft() })
//     }

import SwiftUI

struct LiveWorkoutView: View {
    @ObservedObject var draft: WorkoutDraft

    var onMinimize: () -> Void
    var onSubmit: (WorkoutLog) async -> Void
    var onDiscard: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Sheets / overlays
    @State private var confirm: ConfirmKind?
    @State private var picker: PickerContext?
    @State private var submitting = false

    private enum ConfirmKind: Identifiable { case finish, discard; var id: Int { hashValue } }
    private struct PickerContext: Identifiable {
        let id = UUID()
        let swapExerciseID: UUID?        // nil == add a new lift
        var isSwap: Bool { swapExerciseID != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            progressMeter
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach($draft.exercises) { $ex in
                        ExerciseBlock(
                            exercise: $ex,
                            onAddSet: { draft.addSet(to: ex.id) },
                            onRemoveSet: { draft.removeLastSet(from: ex.id) },
                            onSwap: { picker = PickerContext(swapExerciseID: ex.id) },
                            onRemove: { draft.removeExercise(ex.id) }
                        )
                    }
                    addLiftButton
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            finishFooter
        }
        .background(DRColor.bgIos.ignoresSafeArea())
        .sheet(item: $confirm) { kind in confirmSheet(kind) }
        .sheet(item: $picker) { ctx in
            // TODO(consumer): ExercisePicker — DRSheetScaffold([.large]) with a
            // search field + category-grouped library. On pick:
            //   ctx.isSwap ? draft.swapExercise(id, to:…) : draft.addExercise(…)
            ExercisePickerPlaceholder(isSwap: ctx.isSwap)
        }
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(draft.title)
                    .font(.custom(DRFont.display, size: 24).weight(.heavy))
                    .foregroundStyle(DRColor.text)
                Text([draft.modality.isEmpty ? "freestyle" : draft.modality, "today"]
                        .joined(separator: " · ").uppercased())
                    .font(.custom(DRFont.mono, size: 10.5))
                    .tracking(0.84)
                    .foregroundStyle(DRColor.textMuted)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                chipButton("chevron.down", label: "minimize", action: onMinimize)
                chipButton("ellipsis", label: "options") { confirm = .discard }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private func chipButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(DRColor.rule)
                .frame(width: 34, height: 34)
                .background(DRColor.surface)
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                .drShadow(.hardSm)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: progress

    private var progressMeter: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                let frac = draft.totalSets == 0 ? 0 : CGFloat(draft.completedSets) / CGFloat(draft.totalSets)
                ZStack(alignment: .leading) {
                    Rectangle().fill(DRColor.surfaceSunken)
                    Rectangle().fill(DRColor.readinessPrimed).frame(width: geo.size.width * frac)
                }
                .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: 1))
            }
            .frame(height: 6)
            Text("\(draft.completedSets)/\(draft.totalSets) sets")
                .font(.custom(DRFont.mono, size: 11)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted)
                .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: DRDuration.base), value: draft.completedSets)
    }

    // MARK: add lift

    private var addLiftButton: some View {
        Button { picker = PickerContext(swapExerciseID: nil) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text("Add lift").font(.custom(DRFont.body, size: 14).weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(15)
            .foregroundStyle(DRColor.rule)
            .overlay(RoundedRectangle(cornerRadius: 0)
                .strokeBorder(DRColor.rule, style: StrokeStyle(lineWidth: DRRule.width, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }

    // MARK: footer

    private var finishFooter: some View {
        VStack(spacing: 0) {
            DRButton("Finish workout", systemImage: "flag.fill",
                     variant: .primary, size: .cta, fullWidth: true) {
                confirm = .finish
            }
            .disabled(!draft.canFinish)
            .opacity(draft.canFinish ? 1 : 0.4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            DRColor.surface
                .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: confirm sheets

    @ViewBuilder
    private func confirmSheet(_ kind: ConfirmKind) -> some View {
        switch kind {
        case .finish:
            DRConfirmSheet(
                variant: .proceed, systemImage: "flag.fill",
                title: "Finish this workout?",
                message: "\(draft.completedSets) of \(draft.totalSets) sets logged · \(draft.title). We'll save and sync it.",
                confirmTitle: "Finish & submit",
                onConfirm: {
                    confirm = nil
                    Task {
                        submitting = true; defer { submitting = false }
                        await onSubmit(draft.toLog())
                        // TODO(consumer): present WorkoutSummaryView with the
                        // 201's authoritative PR list; clear the draft store.
                    }
                },
                onCancel: { confirm = nil })
        case .discard:
            DRConfirmSheet(
                variant: .danger, systemImage: "trash",
                title: "Discard this workout?",
                message: "\(draft.title) · \(draft.completedSets) logged sets. This can't be undone.",
                confirmTitle: "Discard workout",
                onConfirm: { confirm = nil; onDiscard() },
                onCancel: { confirm = nil })
        }
    }
}

// MARK: - Exercise block

private struct ExerciseBlock: View {
    @Binding var exercise: DraftExercise
    var onAddSet: () -> Void
    var onRemoveSet: () -> Void
    var onSwap: () -> Void
    var onRemove: () -> Void

    private var targetLine: String {
        guard let t = exercise.target else { return "no target · freestyle" }
        let w = t.weight == 0 ? "" : " · \(LiveWorkoutFormat.weight(t.weight))lb"
        return "target \(t.sets)×\(t.reps)\(w)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // head
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name)
                        .font(.custom(DRFont.display, size: 17).weight(.bold))
                        .foregroundStyle(DRColor.text)
                    Text(targetLine.uppercased())
                        .font(.custom(DRFont.mono, size: 10)).tracking(0.6)
                        .foregroundStyle(DRColor.textMuted)
                }
                Spacer(minLength: 10)
                Menu {
                    Button { onSwap() } label: { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") }
                    Button(role: .destructive) { onRemove() } label: { Label("Remove lift", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DRColor.textMuted).frame(width: 30, height: 30)
                }
            }
            .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 10)

            // column header
            HStack(spacing: 8) {
                Text("SET").frame(width: 30, alignment: .leading)
                Text("WEIGHT").frame(maxWidth: .infinity)
                Text("REPS").frame(maxWidth: .infinity)
                Text("DONE").frame(width: 44)
            }
            .font(.custom(DRFont.mono, size: 9).weight(.semibold)).tracking(0.9)
            .foregroundStyle(DRColor.textMuted)
            .padding(.horizontal, 14).padding(.bottom, 6)

            // set rows
            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { idx, $set in
                SetRow(index: idx, set: $set)
            }

            // foot
            HStack {
                Button(action: onAddSet) { footLabel("plus", "Add set", muted: false) }.buttonStyle(.plain)
                Spacer()
                Button(action: onRemoveSet) { footLabel("minus", "Remove set", muted: true) }
                    .buttonStyle(.plain).disabled(exercise.sets.count <= 1)
            }
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRColor.surface)
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        .drShadow(.hard)
    }

    private func footLabel(_ symbol: String, _ text: String, muted: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
            Text(text.uppercased()).font(.custom(DRFont.mono, size: 11).weight(.semibold)).tracking(0.8)
        }
        .foregroundStyle(muted ? DRColor.textMuted : DRColor.primary)
    }
}

// MARK: - Set row

private struct SetRow: View {
    let index: Int
    @Binding var set: DraftSet

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.custom(DRFont.display, size: 15).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted)
                .frame(width: 30, alignment: .leading)

            DRStepper(value: $set.weight, unit: "lbs", step: 5, range: 0...905,
                      format: { $0 == 0 ? "BW" : LiveWorkoutFormat.weight($0) }) {
                // TODO(consumer): raise the numeric keypad for tap-to-type.
            }

            DRStepper(value: Binding(get: { Double(set.reps) },
                                     set: { set.reps = Int($0) }),
                      unit: "reps", step: 1, range: 1...99) {
                // TODO(consumer): raise the numeric keypad for tap-to-type.
            }

            // completion check
            Button {
                set.done.toggle()
                if set.done { DRHapticBridge.impactLight() }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: DRRadius.chip)
                        .fill(set.done ? DRColor.readinessPrimed : DRColor.bg)
                        .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                            .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
                    if set.done {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .frame(width: 44)
            .accessibilityLabel(set.done ? "mark set incomplete" : "mark set complete")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
        .background(set.done ? DRColor.readinessPrimed.opacity(0.07) : DRColor.surface)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .top)
    }
}

// MARK: - Helpers

enum LiveWorkoutFormat {
    /// Trim ".0" on integer weights — matches PlanDetailCard.formatPrescription.
    static func weight(_ w: Double) -> String {
        w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
    }
}

/// Per-step / completion haptics. Thin bridge so this compiles before the
/// DRHaptic recipe lands (it should replace this).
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

// MARK: - Picker placeholder (consumer builds the real one)

private struct ExercisePickerPlaceholder: View {
    let isSwap: Bool
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 12) {
            Capsule().fill(DRColor.textMuted.opacity(0.55)).frame(width: 36, height: 4).padding(.top, 8)
            Text(isSwap ? "Swap exercise" : "Add lift")
                .font(.custom(DRFont.display, size: 20).weight(.bold))
            Text("TODO(consumer): search + category-grouped library.\nDRSheetScaffold(detents: [.large]).")
                .font(.custom(DRFont.mono, size: 12)).multilineTextAlignment(.center)
                .foregroundStyle(DRColor.textMuted)
            DRButton("Close", variant: .ghost) { dismiss() }
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DRColor.bgIos)
    }
}

// MARK: - Preview

#Preview("Live workout · cover") {
    LiveWorkoutView(
        draft: .fromPlan(.init(
            dayOfWeek: 3, title: "Heavy lifts", notes: "", modality: "strength",
            exercises: [
                .init(id: "1", name: "Back squat", targetSets: 4, targetReps: 5, targetWeight: 250),
                .init(id: "2", name: "Romanian deadlift", targetSets: 3, targetReps: 8, targetWeight: 185),
            ])),
        onMinimize: {}, onSubmit: { _ in }, onDiscard: {})
}
