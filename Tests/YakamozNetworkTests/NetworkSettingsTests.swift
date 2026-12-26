import Foundation
import Testing
@testable import YakamozNetwork

@Suite("NetworkSettings")
@MainActor
struct NetworkSettingsTests {
    @Test("Fresh install shows the documented defaults")
    func defaults() {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        #expect(settings.host == "127.0.0.1")
        #expect(settings.transport == NetworkTransportKind.preferred)
        #expect(settings.port == NetworkTransportKind.preferred.port)
        #expect(settings.namespace == "gnostic")
        #expect(settings.identity == "yakamoz")
        #expect(settings.username == "")
        #expect(settings.isEnabled == false)
        #expect(settings.validate().isEmpty)
    }

    @Test func keepsExistingMQTTAndSwitchesOnlyStandardPorts() throws {
        let defaults = TestDefaults.make()
        defaults.set("existing", forKey: "networkSettings.host")
        let settings = NetworkSettings(defaults: defaults)
        #expect(settings.transport == .mqtt)
        #expect(settings.port == 1883)
        settings.transport = .zenoh
        #expect(settings.port == 7447)
        settings.transport = .mqtt
        #expect(settings.port == 1883)
        settings.port = 5000
        settings.transport = .zenoh
        #expect(settings.port == 5000)
        settings.persist()
        #expect(NetworkSettings(defaults: defaults, supportsZenoh: true).snapshot == settings.snapshot)
    }

    @Test func importedZenohSettingsRequireExplicitOptInOnMQTTOnlyBuilds() {
        let defaults = TestDefaults.make()
        let original = NetworkSettings(defaults: defaults)
        original.transport = .zenoh
        original.isEnabled = true
        original.persist()
        let intel = NetworkSettings(defaults: defaults, supportsZenoh: false)
        #expect(intel.transport == .mqtt)
        #expect(intel.port == 1883)
        #expect(!intel.isEnabled)
        original.port = 4555
        original.persist()
        intel.reload()
        #expect(intel.transport == .mqtt)
        #expect(intel.port == 4555)
        #expect(!intel.isEnabled)
        #expect(NetworkSettings(defaults: defaults, supportsZenoh: true).snapshot == original.snapshot)
    }

    @Test func zenohNeverUsesMQTTLogin() throws {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.transport = .zenoh
        let secrets = FakeSecretStore()
        try settings.applyPassword("secret", secrets: secrets)
        #expect(settings.validate(password: "secret").isEmpty)
        settings.username = "user"
        let zenoh = try settings.brokerConfiguration(secrets: secrets)
        #expect(zenoh.username == nil && zenoh.password == nil)
        settings.transport = .mqtt
        settings.port = zenoh.port
        let mqtt = try settings.brokerConfiguration(secrets: secrets)
        #expect(mqtt.password == "secret")
        #expect(!zenoh.isSameNetwork(as: mqtt))
    }

    @Test("Non-secret fields persist and reload")
    func persistenceRoundTrip() {
        let defaults = TestDefaults.make()
        let settings = NetworkSettings(defaults: defaults)
        settings.host = "broker.example"
        settings.port = 8883
        settings.namespace = "team"
        settings.identity = "yakamoz-dev"
        settings.username = "operator"
        settings.isEnabled = true
        settings.persist()

        let reloaded = NetworkSettings(defaults: defaults)
        #expect(reloaded.snapshot == settings.snapshot)
        #expect(reloaded.isEnabled == true)
    }

    @Test("validate reports each field problem")
    func validationReportsEveryProblem() {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.host = "   "
        settings.port = 0
        settings.namespace = ""
        settings.identity = ""

        let issues = settings.validate()
        #expect(issues.contains(.emptyHost))
        #expect(issues.contains(.invalidPort(0)))
        #expect(issues.contains(.emptyNamespace))
        #expect(issues.contains(.emptyIdentity))
    }

    @Test("A password without a username is rejected")
    func passwordRequiresUsername() {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.transport = .mqtt
        #expect(settings.validate(password: "pw").contains(.passwordWithoutUsername))

        settings.username = "operator"
        #expect(!settings.validate(password: "pw").contains(.passwordWithoutUsername))
        #expect(!settings.validate(password: nil).contains(.passwordWithoutUsername))
    }

    @Test("Port must be within 1...65535")
    func portBounds() {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.port = 65536
        #expect(settings.validate().contains(.invalidPort(65536)))
        settings.port = 1
        #expect(settings.validate().isEmpty)
    }

    @Test("Password is written only through the secret store")
    func passwordIsSecret() throws {
        let defaults = TestDefaults.make()
        let secrets = FakeSecretStore()
        let settings = NetworkSettings(defaults: defaults)

        try settings.applyPassword("  s3cret  ", secrets: secrets)

        #expect(try secrets.read(account: NetworkSettings.passwordAccount) == "s3cret")
        let persistedStrings = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        #expect(!persistedStrings.contains("s3cret"))
    }

    @Test("A blank password clears the stored secret")
    func blankPasswordClears() throws {
        let secrets = FakeSecretStore()
        let settings = NetworkSettings(defaults: TestDefaults.make())

        try settings.applyPassword("s3cret", secrets: secrets)
        try settings.applyPassword("   ", secrets: secrets)

        #expect(try secrets.read(account: NetworkSettings.passwordAccount) == nil)
        #expect(try settings.storedPassword(secrets: secrets) == nil)
    }

    @Test("Broker configuration folds in credentials and normalizes blanks")
    func brokerConfiguration() throws {
        let secrets = FakeSecretStore()
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.transport = .mqtt
        settings.host = " broker.local "
        settings.username = " operator "
        settings.namespace = "team"
        settings.isEnabled = true
        try settings.applyPassword("pw", secrets: secrets)

        let configuration = try settings.brokerConfiguration(secrets: secrets)
        #expect(configuration.host == "broker.local")
        #expect(configuration.username == "operator")
        #expect(configuration.password == "pw")
        #expect(configuration.namespace == "team")
        #expect(configuration.isEnabled)
    }

    @Test("Blank credentials normalize to nil")
    func blankCredentialsNormalize() throws {
        let secrets = FakeSecretStore()
        let settings = NetworkSettings(defaults: TestDefaults.make())

        let configuration = try settings.brokerConfiguration(secrets: secrets)
        #expect(configuration.username == nil)
        #expect(configuration.password == nil)
    }

    // MARK: - The configuration that applies now

    private func onlineSession(
        _ settings: NetworkSettings, _ secrets: FakeSecretStore, _ transport: FakeGnosticTransport
    ) async -> NetworkClientSession {
        settings.isEnabled = true
        let session = NetworkClientSession(configuration: settings.configuration(secrets: secrets), transport: transport)
        await session.start()
        #expect(session.state == .online)
        return session
    }

    @Test func `turning the network off disconnects although a setting is invalid`() async {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        let secrets = FakeSecretStore()
        let transport = FakeGnosticTransport()
        let session = await onlineSession(settings, secrets, transport)

        settings.host = ""
        settings.isEnabled = false
        await session.update(from: settings, secrets: secrets)

        #expect(session.state == .disabled)
        #expect(await transport.disconnectCount == 1)

        settings.isEnabled = true
        await session.update(from: settings, secrets: secrets)
        #expect(session.state == .disabled)
        #expect(await transport.connectCount == 1)
    }

    @Test func `an invalid edit keeps the connection and its settings`() async {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        let secrets = FakeSecretStore()
        let transport = FakeGnosticTransport()
        let session = await onlineSession(settings, secrets, transport)

        settings.host = ""
        await session.update(from: settings, secrets: secrets)

        #expect(session.state == .online)
        #expect(!session.needsReconnect)
        #expect(session.configuration.host == "127.0.0.1")
        #expect(await transport.disconnectCount == 0)
    }

    @Test(arguments: [NetworkSettingsIssue.emptyHost, .invalidPort(0), .passwordWithoutUsername])
    func `invalid settings never connect at launch`(issue: NetworkSettingsIssue) async throws {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        settings.transport = .mqtt
        let secrets = FakeSecretStore()
        let transport = FakeGnosticTransport()
        settings.isEnabled = true
        switch issue {
        case .emptyHost: settings.host = " "
        case .invalidPort: settings.port = 0
        default: try settings.applyPassword("pw", secrets: secrets)
        }

        let session = NetworkClientSession(configuration: settings.configuration(secrets: secrets), transport: transport)
        await session.start()

        #expect(session.state == .disabled)
        #expect(await transport.connectCount == 0)
    }

    @Test func `an invalid edit drops the half-typed one before it`() async {
        let settings = NetworkSettings(defaults: TestDefaults.make())
        let secrets = FakeSecretStore()
        let transport = FakeGnosticTransport()
        let session = await onlineSession(settings, secrets, transport)

        settings.host = "1"
        await session.update(from: settings, secrets: secrets)
        #expect(session.needsReconnect)
        settings.host = ""
        await session.update(from: settings, secrets: secrets)
        #expect(!session.needsReconnect)

        await session.reconnect()
        #expect(await transport.lastConfiguration?.host == "127.0.0.1")
    }
}
