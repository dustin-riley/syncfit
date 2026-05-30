// ios/SyncFit/SyncFit/Views/Workout/NumericKeypad.swift
// Tap-to-type entry raised by DRStepper.onEdit. Weight allows one
// decimal; reps are integer-only. Presented as a compact sheet.

import SwiftUI

enum KeypadField {
    case weight, reps
    var title: String { self == .weight ? "weight · lbs" : "reps" }
    var allowsDecimal: Bool { self == .weight }
}

struct NumericKeypad: View {
    let field: KeypadField
    let initial: Double
    var onCommit: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""

    private var display: String { entry.isEmpty ? "0" : entry }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(DRColor.textMuted.opacity(0.55))
                .frame(width: 36, height: 4).padding(.top, DRSpace.s2)

            HStack {
                Text(field.title.uppercased())
                    .font(.custom(DRFont.mono, size: 10)).tracking(0.8)
                    .foregroundStyle(DRColor.textMuted)
                Spacer()
                Text(display)
                    .font(.custom(DRFont.mono, size: 24).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DRColor.text)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .bottom)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 3), spacing: 1) {
                ForEach(keys, id: \.self) { key in keyButton(key) }
            }
            .padding(.vertical, 1)
            .background(DRColor.rule)

            DRButton("Done", variant: .primary, size: .cta, fullWidth: true) { commit() }
                .padding(.horizontal, 18).padding(.top, DRSpace.s3).padding(.bottom, DRSpace.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DRColor.bgIos)
        .presentationDetents([.fraction(0.5)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(14)
        .onAppear {
            let seeded = field.allowsDecimal
                ? LiveWorkoutFormat.weight(initial)
                : String(Int(initial))
            entry = (seeded == "0" || seeded == "BW") ? "" : seeded
        }
    }

    private var keys: [String] {
        ["1", "2", "3", "4", "5", "6", "7", "8", "9",
         field.allowsDecimal ? "." : " ", "0", "del"]
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key == " " {
            Color.clear.frame(height: 54)
        } else {
            Button { press(key) } label: {
                Group {
                    if key == "del" {
                        Image(systemName: "delete.left").font(.system(size: 20, weight: .medium))
                    } else {
                        Text(key).font(.custom(DRFont.display, size: 22).weight(.semibold))
                    }
                }
                .foregroundStyle(DRColor.text)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(DRColor.surface)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func press(_ key: String) {
        switch key {
        case "del":
            if !entry.isEmpty { entry.removeLast() }
        case ".":
            if field.allowsDecimal && !entry.contains(".") {
                entry = entry.isEmpty ? "0." : entry + "."
            }
        default:
            if entry == "0" { entry = key } else { entry += key }
        }
    }

    private func commit() {
        onCommit(Double(entry) ?? initial)
        dismiss()
    }
}
