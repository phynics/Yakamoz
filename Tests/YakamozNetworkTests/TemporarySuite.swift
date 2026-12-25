import Foundation

/// A `UserDefaults` suite name that is an absolute path. The suite then lives in the temporary
/// folder and leaves no file in `~/Library/Preferences`.
func temporarySuiteName() -> String {
    FileManager.default.temporaryDirectory.appendingPathComponent("YakamozNetworkTests-\(UUID().uuidString)").path
}
