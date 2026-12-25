import ErrorKit
import Logging

/// The loggers of Yakamoz. `YakamozLogHandler` splits a label into subsystem and category, so
/// Console.app can filter by them.
public enum Log {
    /// Logger for the Gnostic network client (connection, discovery, catalog).
    public static var network: Logger {
        Logger(label: "me.atkn.Yakamoz.network")
    }

    /// The text to show a user for an error.
    public static func userFriendlyErrorMessage(for error: Error) -> String {
        ErrorKit.userFriendlyMessage(for: error)
    }
}
