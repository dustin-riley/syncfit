// ios/SyncFit/SyncFit/Views/Workout/LiveWorkoutView.swift
// The live session, presented as a large sheet over Home. Composes
// DRStepper/DRButton/DRConfirmSheet over the WorkoutDraft. Dismissing
// the sheet = minimize (draft kept); discard is explicit.

import SwiftUI

struct LiveWorkoutView: View {
    @ObservedObject var draft: WorkoutDraft

    var onMinimize: () -> Void
    var onDiscard: () -> Void
    var onSubmit: () async -> WorkoutStore.SubmitOutcome
    /// Called when the post-submit summary is dismissed — the workout flow is
    /// fully over (distinct from minimize, which keeps the draft).
    var onFinished: () -> Void
    var loadExercises: () async -> [String]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var modal: Modal?
    @State private var editing: EditTarget?      // active numeric-keypad field
    @State private var submitting = false
    @State private var summary: WorkoutSummary?
    @State private var submitError: String?

    // One consolidated sheet source (multiple `.sheet` modifiers on one view
    // are unreliable; the summary uses a separate `.fullScreenCover`).
    private enum Modal: Identifiable {
        case finish, discard
        case picker(swap: UUID?)
        var id: String {
            switch self {
            case .finish: return "finish"
            case .discard: return "discard"
            case .picker(let s): return "picker-\(s?.uuidString ?? "new")"
            }
        }
    }

    // The set/field the bottom keypad is editing.
    private struct EditTarget: Equatable { let exID: UUID; let setID: UUID; let field: SetField }

    var body: some View {
        VStack(spacing: 0) {
            grabber
            header
            progressMeter
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach($draft.exercises) { $ex in
                        let exID = ex.id
                        ExerciseBlock(
                            exercise: $ex,
                            onAddSet: { draft.addSet(to: exID) },
                            onRemoveSet: { draft.removeLastSet(from: exID) },
                            onSwap: { modal = .picker(swap: exID) },
                            onRemove: { draft.removeExercise(exID) },
                            onEditSet: { setID, field in editing = EditTarget(exID: exID, setID: setID, field: field) }
                        )
                    }
                    if draft.exercises.isEmpty {
                        Text("Empty workout — add your first lift below.")
                            .font(.custom(DRFont.body, size: 14))
                            .foregroundStyle(DRColor.textMuted)
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                    }
                    addLiftButton
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
            finishFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DRColor.bgIos)
        .presentationDetents([.fraction(0.92)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(16)
        .overlay(alignment: .bottom) { keypadOverlay }
        .animation(.easeOut(duration: DRDuration.base), value: editing)
        .sheet(item: $modal) { sheetContent($0) }
        .fullScreenCover(item: $summary) { s in
            WorkoutSummaryView(summary: s) {
                summary = nil
                onFinished()
            }
        }
        .alert("Couldn't submit",
               isPresented: Binding(get: { submitError != nil },
                                    set: { if !$0 { submitError = nil } })) {
            Button("OK", role: .cancel) { submitError = nil }
        } message: { Text(submitError ?? "") }
    }

    // MARK: chrome

    private var grabber: some View {
        Capsule().fill(DRColor.textMuted.opacity(0.55))
            .frame(width: 36, height: 4).padding(.top, DRSpace.s2)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(draft.title)
                    .font(.custom(DRFont.display, size: 24).weight(.heavy))
                    .foregroundStyle(DRColor.text)
                Text([draft.modality.isEmpty ? "freestyle" : draft.modality, "today"]
                        .joined(separator: " · ").uppercased())
                    .font(.custom(DRFont.mono, size: 10.5)).tracking(0.84)
                    .foregroundStyle(DRColor.textMuted)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                chipButton("chevron.down", label: "minimize", action: onMinimize)
                chipButton("ellipsis", label: "options") { modal = .discard }
            }
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 12)
    }

    private func chipButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                .foregroundStyle(DRColor.rule)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .fill(DRColor.surface).drShadow(.hardSm))
                .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
                    .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var progressMeter: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                let frac = draft.totalSets == 0 ? 0 : CGFloat(draft.completedSets) / CGFloat(draft.totalSets)
                ZStack(alignment: .leading) {
                    Rectangle().fill(DRColor.surfaceSunken)
                    Rectangle().fill(DRColor.readinessPrimed).frame(width: geo.size.width * frac)
                }
                .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
            }
            .frame(height: 6)
            Text("\(draft.completedSets)/\(draft.totalSets) sets")
                .font(.custom(DRFont.mono, size: 11)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted).fixedSize()
        }
        .padding(.horizontal, 18).padding(.bottom, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: DRDuration.base), value: draft.completedSets)
    }

    private var addLiftButton: some View {
        Button { modal = .picker(swap: nil) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text("Add lift").font(.custom(DRFont.body, size: 14).weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(15)
            .foregroundStyle(DRColor.rule)
            .overlay(Rectangle().strokeBorder(DRColor.rule,
                style: StrokeStyle(lineWidth: DRRule.width, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }

    private var finishFooter: some View {
        DRButton("Finish workout", systemImage: "flag.fill",
                 variant: .primary, size: .cta, fullWidth: true,
                 busy: submitting, busyTitle: "Submitting…") {
            modal = .finish
        }
        .disabled(!draft.canFinish || submitting)
        .opacity(draft.canFinish ? 1 : 0.4)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(DRColor.surface
            .overlay(Rectangle().frame(height: DRRule.width).foregroundStyle(DRColor.rule), alignment: .top)
            .ignoresSafeArea(edges: .bottom))
    }

    // MARK: modal routing

    @ViewBuilder
    private func sheetContent(_ m: Modal) -> some View {
        switch m {
        case .finish:
            DRConfirmSheet(
                variant: .proceed, systemImage: "flag.fill",
                title: "Finish this workout?",
                message: "\(draft.completedSets) of \(draft.totalSets) sets logged · \(draft.title). We'll save and sync it.",
                confirmTitle: "Finish & submit",
                onConfirm: {
                    modal = nil
                    Task {
                        submitting = true
                        let result = await onSubmit()
                        submitting = false
                        switch result {
                        case .success(let s): summary = s
                        case .unauthorized:
                            submitError = "Your device was unpaired. Re-pair to submit — your workout is saved."
                        case .failed:
                            submitError = "Check your connection and try again."
                        }
                    }
                },
                onCancel: { modal = nil })
        case .discard:
            DRConfirmSheet(
                variant: .danger, systemImage: "trash",
                title: "Discard this workout?",
                message: "\(draft.title) · \(draft.completedSets) logged sets. This can't be undone.",
                confirmTitle: "Discard workout",
                onConfirm: { modal = nil; onDiscard() },
                onCancel: { modal = nil })
        case .picker(let swapID):
            ExercisePicker(
                isSwap: swapID != nil,
                loadExercises: loadExercises,
                onPick: { name in
                    if let id = swapID { draft.swapExercise(id, toName: name, category: nil) }
                    else { draft.addExercise(name: name, category: nil) }
                })
        }
    }

    // MARK: numeric-keypad overlay (stepper WITH keypad fallback)

    @ViewBuilder
    private var keypadOverlay: some View {
        if let t = editing {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { editing = nil }
                DRNumericKeypad(
                    value: fieldBinding(t),
                    mode: t.field == .weight ? .decimal : .integer,
                    unitLabel: t.field == .weight ? "weight · lbs" : "reps",
                    primaryTitle: t.field == .weight ? "Next · reps" : "Done",
                    format: { t.field == .weight ? ($0 == 0 ? "BW" : LiveWorkoutFormat.weight($0)) : String(Int($0)) }
                ) {
                    // weight → advance to reps in the same set; reps → close.
                    if t.field == .weight {
                        editing = EditTarget(exID: t.exID, setID: t.setID, field: .reps)
                    } else {
                        editing = nil
                    }
                }
                .transition(.move(edge: .bottom))
            }
        }
    }

    /// Live binding into the draft for whichever set/field the keypad edits.
    private func fieldBinding(_ t: EditTarget) -> Binding<Double> {
        Binding(
            get: {
                guard let ex = draft.exercises.first(where: { $0.id == t.exID }),
                      let s = ex.sets.first(where: { $0.id == t.setID }) else { return 0 }
                return t.field == .weight ? s.weight : Double(s.reps)
            },
            set: { newVal in
                guard let ei = draft.exercises.firstIndex(where: { $0.id == t.exID }),
                      let si = draft.exercises[ei].sets.firstIndex(where: { $0.id == t.setID }) else { return }
                if t.field == .weight { draft.exercises[ei].sets[si].weight = newVal }
                else { draft.exercises[ei].sets[si].reps = Int(newVal) }
            }
        )
    }
}

// MARK: - Exercise block

private struct ExerciseBlock: View {
    @Binding var exercise: DraftExercise
    var onAddSet: () -> Void
    var onRemoveSet: () -> Void
    var onSwap: () -> Void
    var onRemove: () -> Void
    var onEditSet: (UUID, SetField) -> Void

    private var targetLine: String {
        guard let t = exercise.target else { return "no target · freestyle" }
        let w = t.weight == 0 ? "" : " · \(LiveWorkoutFormat.weight(t.weight))lb"
        return "target \(t.sets)×\(t.reps)\(w)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name).font(.custom(DRFont.display, size: 17).weight(.bold))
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

            HStack(spacing: 8) {
                Text("SET").frame(width: 30, alignment: .leading)
                Text("WEIGHT").frame(maxWidth: .infinity)
                Text("REPS").frame(maxWidth: .infinity)
                Text("DONE").frame(width: 44)
            }
            .font(.custom(DRFont.mono, size: 9).weight(.semibold)).tracking(0.9)
            .foregroundStyle(DRColor.textMuted)
            .padding(.horizontal, 14).padding(.bottom, 6)

            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { idx, $set in
                let setID = set.id
                SetRow(index: idx, set: $set, onEdit: { field in onEditSet(setID, field) })
            }

            HStack {
                Button(action: onAddSet) { footLabel("plus", "Add set", muted: false) }.buttonStyle(.plain)
                Spacer()
                Button(action: onRemoveSet) { footLabel("minus", "Remove set", muted: true) }
                    .buttonStyle(.plain).disabled(exercise.sets.count <= 1)
            }
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Fill + hard shadow sit BEHIND the content; the ink border is a front
        // overlay so the opaque per-set-row backgrounds can't paint over the
        // card's side edges (DRCardSurface keeps the border behind, which the
        // set rows would cover — the border would then show only on the
        // translucent done-row tint).
        .background(Rectangle().fill(DRColor.surface).drShadow(.hard))
        .overlay(Rectangle().strokeBorder(DRColor.rule, lineWidth: DRRule.width))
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
    var onEdit: (SetField) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.custom(DRFont.display, size: 15).weight(.bold)).monospacedDigit()
                .foregroundStyle(DRColor.textMuted).frame(width: 30, alignment: .leading)

            DRStepper(value: $set.weight, unit: "lbs", step: 5, range: 0...905,
                      format: { $0 == 0 ? "BW" : LiveWorkoutFormat.weight($0) }) {
                onEdit(.weight)
            }
            .opacity(set.done ? 0.55 : 1)

            DRStepper(value: Binding(get: { Double(set.reps) },
                                     set: { set.reps = Int($0) }),
                      unit: "reps", step: 1, range: 1...99) {
                onEdit(.reps)
            }
            .opacity(set.done ? 0.55 : 1)

            Button {
                set.done.toggle()
                if set.done { DRHaptic.tap() }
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
            .buttonStyle(.plain).frame(width: 44)
            .accessibilityLabel(set.done ? "mark set incomplete" : "mark set complete")
        }
        .padding(.horizontal, 14).frame(minHeight: 52)
        .background(set.done ? DRColor.readinessPrimed.opacity(0.07) : DRColor.surface)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .top)
    }
}

// MARK: - Format helper

/// Which numeric field a set-row edit targets (raises the keypad).
enum SetField { case weight, reps }

enum LiveWorkoutFormat {
    /// Trim ".0" on integer weights — matches PlanDetailCard.formatPrescription.
    static func weight(_ w: Double) -> String {
        w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
    }
}
