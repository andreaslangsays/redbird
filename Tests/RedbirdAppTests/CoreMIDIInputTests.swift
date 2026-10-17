import XCTest
import CoreMIDI
import RedbirdCore
@testable import Redbird

@MainActor final class CoreMIDIInputTests: XCTestCase {
    func testActualUMPInputFromTemporaryVirtualSource() async throws {
        var client: MIDIClientRef = 0, source: MIDIEndpointRef = 0
        XCTAssertEqual(MIDIClientCreateWithBlock("Redbird MIDI test" as CFString, &client, nil), noErr)
        defer { if source != 0 { MIDIEndpointDispose(source) }; if client != 0 { MIDIClientDispose(client) } }
        XCTAssertEqual(MIDISourceCreateWithProtocol(client, "Redbird isolated MIDI test" as CFString, ._1_0, &source), noErr)
        let input = CoreMIDIInput()
        XCTAssertNil(input.error)
        let selected = try XCTUnwrap(input.sources().first { $0.endpoint == source })
        input.connect(selected)
        XCTAssertNil(input.error)
        let delivery = expectation(description: "Note, CC and zero-velocity off arrive through CoreMIDI")
        let expected: [MIDIMessage] = [.noteOn(channel: 3, note: 60, velocity: 100), .controlChange(channel: 3, controller: 74, value: 65), .noteOff(channel: 3, note: 60)]
        var received: [MIDIMessage] = []
        input.onMessages = { messages, overflow in
            XCTAssertFalse(overflow); received += messages
            if received.count >= 3 { delivery.fulfill() }
        }
        var list = MIDIEventList()
        let words: [UInt32] = [0x22923C64, 0x22B24A41, 0x22923C00]
        withUnsafeMutablePointer(to: &list) { pointer in
            let packet = MIDIEventListInit(pointer, ._1_0)
            words.withUnsafeBufferPointer { buffer in
                XCTAssertNotNil(MIDIEventListAdd(pointer, MemoryLayout<MIDIEventList>.size, packet, 0, buffer.count, buffer.baseAddress!))
            }
            XCTAssertEqual(MIDIReceivedEventList(source, pointer), noErr)
        }
        await fulfillment(of: [delivery], timeout: 3)
        XCTAssertEqual(received, expected)
        input.connect(nil)
    }
    func testIngressCoalescesBackgroundBatchesOnMainRunLoopAndRearms() {
        let ingress = MIDIIngress()
        var deliveries: [[ReceivedMIDI]] = []
        ingress.onDrain = { messages, overflow in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertFalse(overflow)
            deliveries.append(messages)
        }
        let queued = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInteractive).async {
            ingress.enqueue([.noteOn(channel: 1, note: 60, velocity: 100)], connection: 7, truncated: false)
            ingress.enqueue([.noteOff(channel: 1, note: 60)], connection: 7, truncated: false)
            queued.signal()
        }
        XCTAssertEqual(queued.wait(timeout: .now() + 3), .success)
        spinRunLoop { !deliveries.isEmpty }
        XCTAssertEqual(deliveries.count, 1)
        XCTAssertEqual(deliveries.first?.map(\.message), [.noteOn(channel: 1, note: 60, velocity: 100), .noteOff(channel: 1, note: 60)])
        XCTAssertEqual(deliveries.first?.map(\.connection), [7, 7])
        ingress.enqueue([.noteOn(channel: 1, note: 64, velocity: 90)], connection: 8, truncated: false)
        spinRunLoop { deliveries.count == 2 }
        XCTAssertEqual(deliveries.last?.map(\.connection), [8])
    }
    func testIngressRemainsBoundedAndRecoversAfterOverflow() {
        let ingress = MIDIIngress()
        var sizes: [Int] = [], overflows: [Bool] = []
        ingress.onDrain = { messages, overflow in sizes.append(messages.count); overflows.append(overflow) }
        ingress.enqueue(Array(repeating: .noteOn(channel: 1, note: 60, velocity: 100), count: 2049), connection: 1, truncated: false)
        spinRunLoop { sizes.count == 1 }
        XCTAssertEqual(sizes, [0]); XCTAssertEqual(overflows, [true])
        ingress.enqueue([.noteOff(channel: 1, note: 60)], connection: 1, truncated: false)
        spinRunLoop { sizes.count == 2 }
        XCTAssertEqual(sizes, [0, 1]); XCTAssertEqual(overflows, [true, false])
    }
    private func spinRunLoop(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(condition())
    }

}
