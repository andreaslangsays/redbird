import XCTest
@testable import Redbird

final class LowLatencyOutputBufferTests: XCTestCase {
    func testPrefers64AndConfirmsActualDeviceSize() {
        var actual: UInt32 = 512
        let result = LowLatencyOutputBuffer.configure(read: { actual }, request: { actual = $0; return true })
        XCTAssertEqual(result, 64)
        XCTAssertEqual(actual, 64)
    }
    func testRejected64FallsBackTo128() {
        var actual: UInt32 = 512
        let result = LowLatencyOutputBuffer.configure(read: { actual }, request: {
            guard $0 >= 128 else { return false }
            actual = $0; return true
        })
        XCTAssertEqual(result, 128)
        XCTAssertEqual(actual, 128)
    }
    func testDeviceWhichIgnoresRequestsIsNotReportedAsLowLatency() {
        let result = LowLatencyOutputBuffer.configure(read: { 512 }, request: { _ in true })
        XCTAssertEqual(result, 512)
    }
    func testRejectedRequestsPreserveWorkingDeviceSize() {
        var writes = 0
        let result = LowLatencyOutputBuffer.configure(read: { 512 }, request: { _ in writes += 1; return false })
        XCTAssertEqual(result, 512)
        XCTAssertEqual(writes, 3)
    }
    func testAlreadySmallBuffersAreNeverIncreased() {
        for current: UInt32 in [32, 64, 96] {
            var requested: [UInt32] = []
            let result = LowLatencyOutputBuffer.configure(read: { current }, request: { requested.append($0); return false })
            XCTAssertEqual(result, current)
            XCTAssertTrue(requested.allSatisfy { $0 < current })
        }
    }
    func test256IsAcceptedOnlyAfterSmallerRequestsFail() {
        var actual: UInt32 = 1024
        let result = LowLatencyOutputBuffer.configure(read: { actual }, request: {
            guard $0 == 256 else { return false }
            actual = $0; return true
        })
        XCTAssertEqual(result, 256)
    }
    func testUnreadableDeviceDoesNotInventAnActualSize() {
        XCTAssertNil(LowLatencyOutputBuffer.configure(read: { nil }, request: { _ in false }))
    }
}
