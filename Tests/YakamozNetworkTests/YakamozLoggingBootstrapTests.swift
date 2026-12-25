import Foundation
import Logging
import Testing
@testable import YakamozNetwork

@Suite("YakamozLoggingBootstrap")
struct YakamozLoggingBootstrapTests {
    @Test("A second bootstrap does nothing")
    func bootstrapTwice() {
        YakamozLogging.bootstrap()
        // swift-log stops the process when a second handler is installed.
        YakamozLogging.bootstrap()
    }
}
