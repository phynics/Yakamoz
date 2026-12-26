import SwiftUI
import YakamozNetwork

/// Creates a Timeline on a Node: a title, a Runtime, and the folder it works in.
struct NewTimelineSheet: View {
    @State var form: NewTimelineForm
    let runtimes: [NetworkRuntime]
    var initialRuntimeID: UUID?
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
            switch form.folders {
            case .loading:
                LabeledContent("Project") {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading folders…")
                    }
                }
                Button("Use a Scratch Folder") { form.useScratchFolder() }
            case let .failed(reason):
                LabeledContent("Project", value: "Scratch folder")
                Label("The project folders did not load. \(reason)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Button("Load Folders Again") { Task { await form.retryFolders() } }
                    .disabled(form.isCreating)
            case .loaded([]):
                LabeledContent("Project", value: "Scratch folder")
            case .loaded:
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
            if let warning = form.duplicateWarning {
                Label(warning, systemImage: "doc.on.doc").foregroundStyle(.orange)
            }
            if form.isCreating {
                Label {
                    Text("Creating the Timeline… If you cancel now, it can still appear in the sidebar.")
                } icon: {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    form.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(form.duplicateWarning == nil ? "Create" : "Create Again") {
                    Task {
                        guard let id = await form.create() else { return }
                        onCreate(id)
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!form.canCreate)
            }
        }
        .task {
            guard form.runtimeID == nil else { return }
            if let initialRuntimeID {
                if runtimes.contains(where: { $0.key.objectID == initialRuntimeID }) { await form.selectRuntime(initialRuntimeID) }
            } else if runtimes.count == 1 {
                await form.selectRuntime(runtimes[0].key.objectID)
            }
        }
    }
}
