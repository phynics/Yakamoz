import SwiftUI
import YakamozNetwork

/// Creates a Timeline on a Node: a title, a Runtime, and the folder it works in.
struct NewTimelineSheet: View {
    @State var form: NewTimelineForm
    let runtimes: [NetworkRuntime]
    let onCreate: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            TextField("Title", text: $form.title)
            Picker("Runtime", selection: Binding(
                get: { form.runtimeID },
                set: { id in Task { await form.selectRuntime(id) } }
            )) {
                if form.runtimeID == nil { Text("Choose…").tag(UUID?.none) }
                ForEach(runtimes) { Text($0.name).tag(Optional($0.key.objectID)) }
            }
            if form.allowedFolders.isEmpty {
                LabeledContent("Project", value: "Scratch folder")
            } else {
                TextField("Project", text: $form.folder, prompt: Text("Scratch folder"))
                Menu("Allowed Folders") {
                    ForEach(form.allowedFolders, id: \.self) { folder in
                        Button(folder) { form.folder = folder }
                    }
                }
                Text("The path is on the Node, not on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let message = form.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    Task {
                        guard let id = await form.create() else { return }
                        onCreate(id)
                        dismiss()
                    }
                }
                .disabled(!form.canCreate)
            }
        }
        .task { if form.runtimeID == nil, runtimes.count == 1 { await form.selectRuntime(runtimes[0].key.objectID) } }
    }
}
