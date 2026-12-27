import Darwin
import Foundation
import Synchronization

/// The small part of the installed Gnostic CLI contract used by this Mac.
enum MacServiceProcess {
    private struct Manifest: Decodable {
        struct Node: Decodable { let id: UUID }
        struct Broker: Decodable {
            let host: String
            let port: Int
            let namespace: String
            let transport: String?
        }
        let node: Node
        let broker: Broker
        let schemaVersion: Int
    }

    static func inspect(_ files: MacServiceFiles) throws -> MacServiceNode {
        let manager = FileManager.default
        guard let executable = files.executable, executable.isFileURL, executable.lastPathComponent == "gnostic",
              (try? executable.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              manager.isExecutableFile(atPath: executable.path) else { throw MacService.Failure.executable }
        guard let url = files.manifest, url.isFileURL,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url)),
              manifest.schemaVersion == 2,
              let kind = NetworkTransportKind(rawValue: manifest.broker.transport ?? "mqtt")
        else { throw MacService.Failure.manifest }
        guard let folder = files.stateFolder, folder.isFileURL,
              (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              manager.isWritableFile(atPath: folder.path) else { throw MacService.Failure.stateFolder }
        try checkStateLock(in: folder)
        let broker = manifest.broker
        return MacServiceNode(id: manifest.node.id, network: .init(
            transport: kind, host: broker.host, port: broker.port, namespace: broker.namespace,
            identity: "", isEnabled: true
        ))
    }

    /// 0.5's StateFolderLock survives as an unlocked file after a normal exit or crash.
    /// Probe it without opening any journal or trusting its PID text. Gnostic itself
    /// acquires the exclusive lock at startup, including between this check and launch.
    private static func checkStateLock(in folder: URL) throws {
        let path = folder.appendingPathComponent(".gnostic-node.lock").path
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if errno == ENOENT { return }
            throw MacService.Failure.stateFolder
        }
        defer { close(descriptor) }
        if flock(descriptor, LOCK_SH | LOCK_NB) != 0 {
            throw errno == EWOULDBLOCK ? MacService.Failure.inUse : MacService.Failure.stateFolder
        }
    }

    @MainActor static func start(
        _ files: MacServiceFiles, receive: @escaping @MainActor @Sendable (MacServiceEvent) -> Void
    ) throws -> MacService.Stop {
        guard let executable = files.executable, let manifest = files.manifest, let state = files.stateFolder
        else { throw MacService.Failure.launch }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["serve", "--config", manifest.path, "--log-level", "info"]
        // Broker overrides inherited from the app must not redirect the selected service.
        var environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("GNOSTIC_MQTT_") && $0.key != "GNOSTIC_TRANSPORT" && $0.key != "GNOSTIC_CONFIG"
        }
        environment["GNOSTIC_STATE_HOME"] = state.path
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        // ServeTrace's advertisement is the service-side signal. Drain stdout even
        // afterwards so a full pipe never blocks a Turn. Never persist the output.
        let marker = Data("advertised objects".utf8)
        let suffix = Mutex<Data?>(Data())
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { handle.readabilityHandler = nil; return }
            let advertised = suffix.withLock { previous -> Bool in
                guard var data = previous else { return false }
                data.append(chunk)
                if data.range(of: marker) != nil { previous = nil; return true }
                previous = data.suffix(marker.count - 1)
                return false
            }
            if advertised { Task { @MainActor in receive(.advertised) } }
        }
        process.terminationHandler = { child in
            let code = child.terminationStatus
            Task { @MainActor in receive(.exited(code)) }
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            throw MacService.Failure.launch
        }
        return { if process.isRunning { process.terminate() } }
    }
}
