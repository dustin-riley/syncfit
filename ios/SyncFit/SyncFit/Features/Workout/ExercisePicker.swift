// ios/SyncFit/SyncFit/Views/Workout/ExercisePicker.swift
// History-driven add/swap picker: search over the user's logged
// exercise names, plus a free-text "Add" row for anything new.

import SwiftUI

struct ExercisePicker: View {
    let isSwap: Bool
    var loadExercises: () async -> [String]
    var onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var all: [String] = []
    @State private var loaded = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var filtered: [String] {
        let q = trimmed.lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.lowercased().contains(q) }
    }

    private var showAddRow: Bool {
        !trimmed.isEmpty &&
        !all.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        DRSheetScaffold(title: isSwap ? "Swap exercise" : "Add lift",
                        detents: [.large],
                        onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: 0) {
                searchField.padding(.bottom, DRSpace.s3)

                if showAddRow {
                    row(label: "Add \u{201C}\(trimmed)\u{201D}", system: "plus", tint: DRColor.primary) {
                        pick(trimmed)
                    }
                }
                ForEach(filtered, id: \.self) { name in
                    row(label: name, system: nil, tint: DRColor.text) { pick(name) }
                }
                if filtered.isEmpty && !showAddRow {
                    Text(loaded ? "No lifts match." : "Loading…")
                        .font(.custom(DRFont.body, size: 14))
                        .foregroundStyle(DRColor.textMuted)
                        .frame(maxWidth: .infinity).padding(.top, DRSpace.s5)
                }
            }
        }
        .task {
            all = await loadExercises()
            loaded = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(DRColor.textMuted)
            TextField("Search lifts…", text: $query)
                .font(.custom(DRFont.body, size: 16))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
        }
        .padding(.horizontal, 12).frame(height: 44)
        .overlay(RoundedRectangle(cornerRadius: DRRadius.chip)
            .strokeBorder(DRColor.rule, lineWidth: DRRule.width))
    }

    private func row(label: String, system: String?, tint: Color,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let system {
                    Image(systemName: system).font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tint)
                }
                Text(label).font(.custom(DRFont.body, size: 16)).foregroundStyle(tint)
                Spacer()
            }
            .padding(.vertical, 13)
            .overlay(Rectangle().frame(height: 1).foregroundStyle(DRColor.border), alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ name: String) {
        onPick(name.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}
