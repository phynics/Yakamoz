import SwiftUI
import YakamozNetwork

/// Bindings allow snapshots to render every state without opening a file or running a Node.
struct MacServiceSettingsView: View {
    @Binding var files: MacServiceFiles
    @Binding var enabled: Bool
    let status: MacService.Status
    let retry: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle("Keep Timelines on this Mac", isOn: $enabled)
                    .disabled(status == .stopping || (!enabled && !files.isComplete))
                Text("Runs Gnostic in the background while Yakamoz is open. Quitting or switching this off can interrupt work. Other machines lose access to Timelines held here until the service returns.")
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            }
            Section("Service") {
                HStack {
                    statusLabel
                    Spacer()
                    if case .failed = status { Button("Retry", action: retry) }
                }
                if let explanation {
                    Text(explanation)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section {
                picker("Gnostic executable", value: $files.executable)
                picker("Configuration file", value: $files.manifest)
                picker("State folder", value: $files.stateFolder, folder: true)
            } header: {
                Text("Local installation")
            } footer: {
                Text("Choose a trusted gnostic command and its configuration. Use the same state folder each time. Gnostic keeps the history there when you turn this off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(enabled || status != .off)
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var statusLabel: some View {
        switch status {
        case .off: Label("Off", systemImage: "power")
        case .checking: Label("Checking this Mac…", systemImage: "magnifyingglass")
        case .starting: Label("Starting Gnostic…", systemImage: "clock")
        case .serving: Label("Running · Waiting for discovery", systemImage: "antenna.radiowaves.left.and.right")
        case .ready:
            Label { Text("Ready on this network") } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .stopping: Label("Stopping Gnostic…", systemImage: "clock")
        case .failed(.inUse), .failed(.alreadyVisible):
            Label("Managed elsewhere", systemImage: "desktopcomputer")
        case .failed:
            Label { Text("Service unavailable") } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
    }

    private var explanation: String? {
        switch status {
        case .off where !files.isComplete:
            "Choose the three locations below to enable this service."
        case .serving:
            "Gnostic has advertised its objects. Check that Network uses the same transport, host, port and namespace."
        case .failed(let error):
            switch error {
            case .executable: "Choose an installed executable named gnostic."
            case .manifest: "Choose a readable Gnostic configuration file with schema version 2."
            case .stateFolder: "Choose a writable folder for Gnostic’s state."
            case .inUse: "Another process has the state folder open. Yakamoz will leave it running. Retry after it releases the folder."
            case .alreadyVisible: "This machine ID is already visible on the network. Retry after the previous service disappears."
            case .launch: "Couldn’t launch Gnostic. Check the installation and file permissions."
            case let .exited(code): "Gnostic exited unexpectedly (status \(code)). Check its configuration and network before retrying."
            }
        default: nil
        }
    }

    private func picker(_ title: String, value: Binding<URL?>, folder: Bool = false) -> some View {
        HStack {
            Text(title).fixedSize()
            Spacer(minLength: 8)
            if let url = value.wrappedValue {
                Text(url.path)
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(url.path)
            }
            Button("Choose…") {
                let panel = NSOpenPanel()
                panel.title = title
                panel.canChooseDirectories = folder
                panel.canChooseFiles = !folder
                panel.showsHiddenFiles = true
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK { value.wrappedValue = panel.url }
            }
            .fixedSize()
            .accessibilityLabel("Choose \(title.lowercased())")
        }
    }
}
