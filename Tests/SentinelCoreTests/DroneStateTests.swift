import XCTest
@testable import SentinelCore

final class DroneStateTests: XCTestCase {
    func testThermalAlarmOverridesLoad() {
        var machine = DroneStateMachine()
        for _ in 0..<5 { machine.update(loadCPU: 90) }
        XCTAssertEqual(machine.state(alarmActive: false), .carga)
        XCTAssertEqual(machine.state(alarmActive: true), .calor)
    }

    func testBriefSpikeDoesNotSwitchToLoad() {
        var machine = DroneStateMachine()
        machine.update(loadCPU: 90)
        machine.update(loadCPU: 90)
        XCTAssertEqual(machine.state(alarmActive: false), .normal)
        machine.update(loadCPU: 5)
        machine.update(loadCPU: 90)
        machine.update(loadCPU: 90)
        // Never three consecutive high samples.
        XCTAssertEqual(machine.state(alarmActive: false), .normal)
    }

    func testSustainedLoadRaisesAndHysteresisKeepsIt() {
        var machine = DroneStateMachine()
        for _ in 0..<3 { machine.update(loadCPU: 60) }
        XCTAssertEqual(machine.state(alarmActive: false), .carga)
        // Hysteresis band: stays in carga.
        machine.update(loadCPU: 35)
        XCTAssertEqual(machine.state(alarmActive: false), .carga)
        // Three low samples are required to drop back.
        machine.update(loadCPU: 10)
        machine.update(loadCPU: 10)
        XCTAssertEqual(machine.state(alarmActive: false), .carga)
        machine.update(loadCPU: 10)
        XCTAssertEqual(machine.state(alarmActive: false), .normal)
    }

    func testStatesExposeResourcesAndStatusText() {
        XCTAssertEqual(DroneState.normal.resourceName, "normal")
        XCTAssertEqual(DroneState.carga.resourceName, "carga")
        XCTAssertEqual(DroneState.calor.resourceName, "calor")
        XCTAssertFalse(DroneState.calor.statusText.isEmpty)
    }
}
