import Foundation

/// `YakamozNetwork` is Yakamoz's Gnostic consumer client.
///
/// The module embeds `GnosticClient` (and Axoloty, transitively) and holds everything that is
/// not a view: the session, the catalog, Turns, settings, the secret store, and logging.
///
/// The module presents strongly-typed, `Sendable` value types (`NetworkRuntime`,
/// `NetworkTimelineRef`, `NetworkWorkspaceRef`, and friends) and a
/// `GnosticClientTransport` protocol seam. `LiveGnosticClientTransport` is the only
/// file under `Sources/` that imports a Gnostic module; every other type — and the
/// app target — stays free of upstream client types.
public enum YakamozNetwork {
    /// Module format version, bumped when the public surface changes incompatibly.
    public static let version = 1
}
