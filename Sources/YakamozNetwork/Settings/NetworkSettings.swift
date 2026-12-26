import Foundation
import Observation

public enum NetworkTransportKind: String, CaseIterable, Sendable {
    case zenoh, mqtt

    #if arch(arm64)
    public static let preferred = Self.zenoh
    #else
    public static let preferred = Self.mqtt
    #endif

    public var port: Int { self == .zenoh ? 7447 : 1883 }
    public var name: String { self == .zenoh ? "Zenoh" : "MQTT" }
    public var endpoint: String { self == .zenoh ? "router" : "broker" }
}

/// Default connection values shown on a fresh install.
public enum NetworkSettingsDefaults {
    /// Loopback broker host.
    public static let host = "127.0.0.1"
    public static let port = NetworkTransportKind.preferred.port
    /// Axoloty namespace shared with the serving Node.
    public static let namespace = "gnostic"
    /// Axoloty client identity Yakamoz publishes.
    public static let identity = "yakamoz"
}

/// A `Sendable` snapshot of the non-secret network settings.
///
/// `NetworkSettings` is `@MainActor`-isolated; this value type lets sendable
/// consumers read a stable copy without crossing the main-actor boundary per
/// field. The broker password is deliberately absent: it lives only in the
/// secret store and is folded in by ``NetworkSettings/brokerConfiguration(secrets:)``.
public struct NetworkSettingsSnapshot: Sendable, Equatable {
    public var transport: NetworkTransportKind
    /// Endpoint host.
    public var host: String
    /// Endpoint port.
    public var port: Int
    /// The Axoloty namespace shared with the serving Node.
    public var namespace: String
    /// The Axoloty identity Yakamoz publishes.
    public var identity: String
    /// The broker username, or `nil`/empty for anonymous access.
    public var username: String
    /// Whether the client should connect on launch.
    public var isEnabled: Bool

    public init(
        transport: NetworkTransportKind = .mqtt,
        host: String,
        port: Int,
        namespace: String,
        identity: String,
        username: String,
        isEnabled: Bool
    ) {
        self.transport = transport
        self.host = host
        self.port = port
        self.namespace = namespace
        self.identity = identity
        self.username = username
        self.isEnabled = isEnabled
    }
}

/// The wire-facing broker configuration a ``GnosticClientTransport`` connects with.
///
/// Non-empty credential strings are normalized to `nil`, matching
/// `GnosticBrokerSettings`' own contract (MQTT forbids a blank username).
public struct NetworkBrokerConfiguration: Sendable, Equatable {
    public var transport: NetworkTransportKind
    /// Endpoint host.
    public var host: String
    /// Endpoint port.
    public var port: Int
    /// The Axoloty namespace shared with the serving Node.
    public var namespace: String
    /// The Axoloty identity Yakamoz publishes.
    public var identity: String
    /// The broker username, or `nil` for anonymous access.
    public var username: String?
    /// The broker password, or `nil` for anonymous access.
    public var password: String?
    /// Whether the client should connect at all.
    public var isEnabled: Bool

    public init(
        transport: NetworkTransportKind = .mqtt,
        host: String,
        port: Int,
        namespace: String,
        identity: String,
        username: String? = nil,
        password: String? = nil,
        isEnabled: Bool
    ) {
        self.transport = transport
        self.host = host
        self.port = port
        self.namespace = namespace
        self.identity = identity
        self.username = transport == .mqtt ? Self.normalized(username) : nil
        self.password = transport == .mqtt ? Self.normalized(password) : nil
        self.isEnabled = isEnabled
    }

    /// Whether both configurations reach the same objects. The login does not matter.
    func isSameNetwork(as other: NetworkBrokerConfiguration) -> Bool {
        transport == other.transport && (host, port, namespace) == (other.host, other.port, other.namespace)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

/// A validation problem with the network settings.
public enum NetworkSettingsIssue: Error, Hashable, Sendable, LocalizedError {
    case emptyHost
    case invalidPort(Int)
    case emptyNamespace
    case emptyIdentity
    case passwordWithoutUsername

    public var errorDescription: String? {
        switch self {
        case .emptyHost:
            "Host cannot be empty."
        case let .invalidPort(port):
            "Port \(port) is out of range (1–65535)."
        case .emptyNamespace:
            "Network namespace cannot be empty."
        case .emptyIdentity:
            "Client identity cannot be empty."
        case .passwordWithoutUsername:
            "A broker password requires a username."
        }
    }
}

/// Observable Gnostic network configuration for the Network settings pane.
///
/// Non-secret fields persist to the injected
/// `UserDefaults`, while the broker password travels only through the injected
/// ``SecretStoring`` under ``passwordAccount``. That store is plain text; see
/// ``UserDefaultsSecretStore``.
@MainActor
@Observable
public final class NetworkSettings {
    /// Secret-store account used for the broker password.
    public nonisolated static let passwordAccount = "network.broker.password"

    private enum DefaultsKey {
        static let transport = "networkSettings.transport"
        static let host = "networkSettings.host"
        static let port = "networkSettings.port"
        static let namespace = "networkSettings.namespace"
        static let identity = "networkSettings.identity"
        static let username = "networkSettings.username"
        static let isEnabled = "networkSettings.isEnabled"
    }

    public var transport: NetworkTransportKind {
        didSet {
            if port == oldValue.port { port = transport.port }
        }
    }
    public var host: String
    public var port: Int
    public var namespace: String
    public var identity: String
    /// The broker username.
    public var username: String
    /// Whether the client connects on launch.
    public var isEnabled: Bool

    private let defaults: UserDefaults
    private let supportsZenoh: Bool

    private static func savedTransport(_ defaults: UserDefaults) -> NetworkTransportKind {
        if let raw = defaults.string(forKey: DefaultsKey.transport) {
            return NetworkTransportKind(rawValue: raw) ?? .mqtt
        }
        let legacy = [DefaultsKey.host, DefaultsKey.port, DefaultsKey.namespace, DefaultsKey.identity,
                      DefaultsKey.username, DefaultsKey.isEnabled].contains { defaults.object(forKey: $0) != nil }
        return legacy ? .mqtt : .preferred
    }

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, supportsZenoh: NetworkTransportKind.preferred == .zenoh)
    }

    init(defaults: UserDefaults, supportsZenoh: Bool) {
        self.defaults = defaults
        self.supportsZenoh = supportsZenoh
        let kind = Self.savedTransport(defaults)
        transport = kind
        host = defaults.string(forKey: DefaultsKey.host) ?? NetworkSettingsDefaults.host
        port = defaults.object(forKey: DefaultsKey.port) as? Int ?? kind.port
        namespace = defaults.string(forKey: DefaultsKey.namespace) ?? NetworkSettingsDefaults.namespace
        identity = defaults.string(forKey: DefaultsKey.identity) ?? NetworkSettingsDefaults.identity
        username = defaults.string(forKey: DefaultsKey.username) ?? ""
        isEnabled = defaults.object(forKey: DefaultsKey.isEnabled) as? Bool ?? false
        checkTransportSupport()
    }

    /// Settings can move from Apple Silicon to Intel. Never try a different
    /// protocol or send stored credentials until the user enables MQTT.
    private func checkTransportSupport() {
        guard transport == .zenoh && !supportsZenoh else { return }
        isEnabled = false
        transport = .mqtt
    }

    /// A `Sendable` snapshot of the non-secret fields.
    public var snapshot: NetworkSettingsSnapshot {
        NetworkSettingsSnapshot(
            transport: transport,
            host: host,
            port: port,
            namespace: namespace,
            identity: identity,
            username: username,
            isEnabled: isEnabled
        )
    }

    /// Persists all non-secret fields. Never writes the broker password.
    public func persist() {
        defaults.set(transport.rawValue, forKey: DefaultsKey.transport)
        defaults.set(host, forKey: DefaultsKey.host)
        defaults.set(port, forKey: DefaultsKey.port)
        defaults.set(namespace, forKey: DefaultsKey.namespace)
        defaults.set(identity, forKey: DefaultsKey.identity)
        defaults.set(username, forKey: DefaultsKey.username)
        defaults.set(isEnabled, forKey: DefaultsKey.isEnabled)
    }

    /// Reloads all non-secret fields from the injected `UserDefaults`.
    public func reload() {
        let kind = Self.savedTransport(defaults)
        transport = kind
        host = defaults.string(forKey: DefaultsKey.host) ?? NetworkSettingsDefaults.host
        port = defaults.object(forKey: DefaultsKey.port) as? Int ?? kind.port
        namespace = defaults.string(forKey: DefaultsKey.namespace) ?? NetworkSettingsDefaults.namespace
        identity = defaults.string(forKey: DefaultsKey.identity) ?? NetworkSettingsDefaults.identity
        username = defaults.string(forKey: DefaultsKey.username) ?? ""
        isEnabled = defaults.object(forKey: DefaultsKey.isEnabled) as? Bool ?? false
        checkTransportSupport()
    }

    /// Returns every validation problem with the current settings, in field order.
    ///
    /// An empty result means the settings are safe to hand to a transport.
    public func validate() -> [NetworkSettingsIssue] {
        var issues: [NetworkSettingsIssue] = []
        if host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.emptyHost)
        }
        if !(1 ... 65535).contains(port) {
            issues.append(.invalidPort(port))
        }
        if namespace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.emptyNamespace)
        }
        if identity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.emptyIdentity)
        }
        return issues
    }

    /// Returns every validation problem, including the secret-dependent
    /// password-without-username rule (MQTT forbids a password with no username).
    public func validate(password: String?) -> [NetworkSettingsIssue] {
        var issues = validate()
        let hasPassword = !(password ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUsername = !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if transport == .mqtt, hasPassword, !hasUsername {
            issues.append(.passwordWithoutUsername)
        }
        return issues
    }

    /// Reads the stored broker password, normalized to `nil` when blank.
    public func storedPassword(secrets: any SecretStoring) throws -> String? {
        let stored = try secrets.read(account: Self.passwordAccount) ?? ""
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Writes (or clears, when blank) the broker password in the secret store.
    public func applyPassword(_ password: String, secrets: any SecretStoring) throws {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try secrets.delete(account: Self.passwordAccount)
        } else {
            try secrets.write(trimmed, account: Self.passwordAccount)
        }
    }

    /// Builds the wire-facing broker configuration, folding in the secret password.
    public func brokerConfiguration(secrets: any SecretStoring) throws -> NetworkBrokerConfiguration {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return NetworkBrokerConfiguration(
            transport: transport,
            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
            port: port,
            namespace: namespace.trimmingCharacters(in: .whitespacesAndNewlines),
            identity: identity.trimmingCharacters(in: .whitespacesAndNewlines),
            username: trimmedUsername.isEmpty ? nil : trimmedUsername,
            password: transport == .mqtt ? try storedPassword(secrets: secrets) : nil,
            isEnabled: isEnabled
        )
    }

    /// The configuration that applies now, at launch and after every edit.
    ///
    /// The switch wins over every other setting: off is always off. Invalid settings with the
    /// switch on keep the configuration in effect, so that a half-typed host does not end a
    /// connection. At launch there is none, so the network stays off.
    ///
    /// - Parameter current: The configuration in effect, or `nil` at launch.
    public func configuration(
        replacing current: NetworkBrokerConfiguration? = nil, secrets: any SecretStoring
    ) -> NetworkBrokerConfiguration {
        let off = NetworkBrokerConfiguration(transport: transport, host: host, port: port, namespace: namespace, identity: identity, isEnabled: false)
        guard isEnabled else { return off }
        guard let configuration = try? brokerConfiguration(secrets: secrets),
              validate(password: configuration.password).isEmpty
        else { return current ?? off }
        return configuration
    }
}
