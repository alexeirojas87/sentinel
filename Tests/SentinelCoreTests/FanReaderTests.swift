import XCTest
@testable import SentinelCore

final class FanReaderTests: XCTestCase {
    func testCompactAndDetailText() {
        let status = FanStatus(fans: [
            FanReading(index: 0, rpm: 2930.69, minRPM: 2317, maxRPM: 7826),
            FanReading(index: 1, rpm: 3166.42, minRPM: 2317, maxRPM: 7826),
        ])
        XCTAssertEqual(status.fans.count, 2)
        XCTAssertEqual(status.averageRPM, 3048.555, accuracy: 0.01)
        XCTAssertEqual(status.compactText, "3.0k rpm")
        XCTAssertEqual(status.percent ?? 0, 38.95, accuracy: 0.1)
        XCTAssertTrue(status.detailText.contains("Fans (2): 2931 + 3166 rpm"))
        XCTAssertTrue(status.detailText.contains("%"))
        XCTAssertTrue(status.accessibilityText.contains("revoluciones"))
    }

    func testLowRPMAndMissingMax() {
        let slow = FanStatus(fans: [FanReading(index: 0, rpm: 800)])
        XCTAssertEqual(slow.compactText, "800 rpm")
        XCTAssertNil(slow.percent)
        XCTAssertNil(slow.fans.first?.percent)
        XCTAssertTrue(slow.detailText.contains("Fans (1): 800 rpm"))
    }

    func testFanPercentageIsClamped() {
        let fan = FanReading(index: 0, rpm: 9000, minRPM: 2000, maxRPM: 7800)
        XCTAssertEqual(fan.percent ?? 0, 100, accuracy: 0.001)
        let zeroMax = FanReading(index: 0, rpm: 1000, minRPM: 0, maxRPM: 0)
        XCTAssertNil(zeroMax.percent)
    }
}
