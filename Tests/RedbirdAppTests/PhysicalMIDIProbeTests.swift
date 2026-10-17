import XCTest
import Combine
@testable import Redbird

@MainActor final class PhysicalMIDIProbeTests: XCTestCase {
    func testMiniLabReceptionWhenExplicitlyRequested() async throws {
        guard ProcessInfo.processInfo.environment["REDBIRD_PROBE_MINILAB"] == "1" else {
            throw XCTSkip("Manual physical MIDI diagnostic; set REDBIRD_PROBE_MINILAB=1")
        }
        let suite = "MIDIPhysicalProbe.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        store.profile.midi.enabled = true
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let manager = MIDIManager()
        defer { manager.panic(); engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        manager.attach(engine: engine, store: store)
        XCTAssertTrue(manager.connectedSourceName?.contains("MiniLab") == true, manager.error ?? "No MiniLab connected")
        print("Physical probe connected:", manager.connectedSourceName ?? "none")
        let received = expectation(description: "Physical controller reaches the app's MIDIManager")
        received.assertForOverFulfill = false
        let subscription = manager.$lastMessage.dropFirst().prefix(1).sink { message in
            print("Physical probe received:", message); received.fulfill()
        }
        defer { subscription.cancel() }
        await fulfillment(of: [received], timeout: 15)
    }
}
