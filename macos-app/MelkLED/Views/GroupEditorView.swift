//
//  GroupEditorView.swift
//  MelkLED
//
//  Sheet for creating or editing a group: a name plus a checklist of lights.
//  A light can belong to any number of groups.
//

import SwiftUI

struct GroupEditorView: View {
    @Environment(MelkController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    @State var draft: LightGroup
    let isNew: Bool
    var onSave: (LightGroup) -> Void = { _ in }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.memberIDs.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("e.g. Living Room"))
                }
                Section {
                    ForEach(controller.devices) { device in
                        Toggle(isOn: Binding(
                            get: { draft.memberIDs.contains(device.id) },
                            set: { included in
                                draft.memberIDs.removeAll { $0 == device.id }
                                if included { draft.memberIDs.append(device.id) }
                            }
                        )) {
                            HStack(spacing: 8) {
                                LightDot(state: device.state, size: 10)
                                Text(device.name)
                                Spacer()
                                Button("Identify") { controller.identify(device) }
                                    .buttonStyle(.link)
                                    .font(.caption)
                            }
                        }
                    }
                } header: {
                    Text("Lights")
                } footer: {
                    Text("Not sure which is which? Identify blinks a light.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(isNew ? "Create Group" : "Save") {
                    controller.saveGroup(draft)
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 440, height: 440)
    }
}
