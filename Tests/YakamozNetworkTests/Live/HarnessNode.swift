import Foundation
@testable import YakamozNetwork

/// The Node that `Scripts/node-harness.sh` starts. The IDs match its manifest.
enum HarnessNode {
    static let transport: NetworkTransportKind = ProcessInfo.processInfo.environment["YAKAMOZ_E2E_TRANSPORT"] == "zenoh" ? .zenoh : .mqtt
    static let port = ProcessInfo.processInfo.environment["YAKAMOZ_E2E_PORT"].flatMap { Int($0) }
    static let mosquitto = ProcessInfo.processInfo.environment["YAKAMOZ_E2E_MOSQUITTO"]
    static var isAvailable: Bool { port != nil }

    static let fixtureRuntimeID = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    static let fixtureTimelineID = UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!
    /// Its Runtime asks for permission in every Turn.
    static let askingTimelineID = UUID(uuidString: "00000000-0000-4000-8000-0000000000B3")!
    static let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!

    static func configuration() -> NetworkBrokerConfiguration {
        NetworkBrokerConfiguration(
            transport: transport, host: "127.0.0.1", port: port ?? 0, namespace: "yakamoz-e2e",
            identity: "yakamoz-e2e", isEnabled: true
        )
    }
}
