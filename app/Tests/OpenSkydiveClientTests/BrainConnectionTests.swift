import Foundation
import Testing
@testable import OpenSkydiveClient

/// An address the connection cannot use is reported, not attempted: Foundation
/// raises an Objective-C exception for it, which ends the whole app.
@MainActor @Suite struct BrainConnectionTests {
    func usable(_ typed: String) -> Bool { URL(string: typed).map(BrainConnection.canConnect(to:)) ?? false }

    @Test func onlyWsAndWssWithAHostAreAddressesItCanConnectTo() {
        for good in ["ws://127.0.0.1:8765/v1/session", "wss://brain.example.com/v1/session", "ws://[::1]:8765/v1/session",
                     "ws://127.0.0.1:65535/v1/session"] {
            #expect(usable(good), "\(good)")
        }
        // Capitals do not pass either: Foundation compares the scheme as typed.
        for bad in ["localhost:8765", "127.0.0.1:8765/v1/session", "http://127.0.0.1:8765/v1/session",
                    "WS://127.0.0.1:8765/v1/session", "ws:///v1/session", "ws://:8765/v1/session", "not a url", "",
                    "ws://127.0.0.1:99999/v1/session", "ws://127.0.0.1:0/v1/session"] {
            #expect(!usable(bad), "\(bad)")
        }
    }

    @Test(.timeLimit(.minutes(1))) func anAddressItCannotUseIsReportedAndNothingIsStarted() async {
        let connection = BrainConnection(url: URL(string: "localhost:8765")!)
        let why = await withCheckedContinuation { (done: CheckedContinuation<String, Never>) in
            connection.onClose = { done.resume(returning: $0) }
            connection.connect()
        }
        #expect(why == BrainConnection.badAddress)
        #expect(connection.task == nil && !connection.isOpen)
    }
}
