import AppKit
import Combine
import Foundation
import SentinelCore

@MainActor
final class SentinelModel: ObservableObject {
    @Published var peakTemp: Double = 0
    @Published var averageTemp: Double = 0
    @Published var readingOK = false
    @Published var alarmActive = false
    @Published var expanded = false
    @Published var findings: [Finding] = []
    @Published var findingsLoading = false
    @Published var actionsLog: [String] = []
    @Published var busy = false
    @Published var droneState: DroneState = .normal
    @Published var threshold: Double {
        didSet { UserDefaults.standard.set(threshold, forKey: "threshold") }
    }

    let hysteresis: Double = 4
    private let reader = SMCReader()
    private var timer: Timer?
    private var ticksSinceDiagnosis = 0
    private var autoExpanded = false
    private var droneMachine = DroneStateMachine()
    private var droneStateChangedAt = Date.distantPast
    private let droneMinDwell: TimeInterval = 4.0

    init() {
        let saved = UserDefaults.standard.double(forKey: "threshold")
        threshold = saved >= 50 && saved <= 110 ? saved : 80
    }

    func start() {
        refreshTemperature()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickOnce() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if alarmActive || expanded {
            refreshDiagnosis()
        }
    }

    func tickOnce() {
        refreshTemperature()
        updateAlarmState()
        ticksSinceDiagnosis += 1

        // Sample the process table every tick: the top consumer feeds the
        // sustained-load state of the drone, and the full tree (not just the
        // top list) lets the diagnosis explain who launched each process.
        let allProcesses = ProcessSampler.snapshot()
        let peakProcessCPU = allProcesses.first?.cpu ?? 0
        droneMachine.update(loadCPU: peakProcessCPU)
        applyDroneState(droneMachine.state(alarmActive: alarmActive))

        if (alarmActive || expanded) && ticksSinceDiagnosis >= 2 {
            ticksSinceDiagnosis = 0
            applyDiagnosis(allProcesses: allProcesses)
        }
    }

    private func applyDiagnosis(allProcesses: [ProcessSample]) {
        findingsLoading = findings.isEmpty
        let top = Array(allProcesses.prefix(40))
        let graph = ProcessGraph(allProcesses)
        let matches = MCPConfigScanner.scan()
        findings = DiagnosisEngine.diagnose(processes: top, mcpMatches: matches, graph: graph)
        findingsLoading = false
        ticksSinceDiagnosis = 0
    }

    private func refreshTemperature() {
        if let reading = reader.read() {
            readingOK = true
            peakTemp = reading.peakCelsius
            averageTemp = reading.averageCelsius
        } else {
            readingOK = false
        }
    }

    private func updateAlarmState() {
        if peakTemp >= threshold {
            if !alarmActive {
                alarmActive = true
                expanded = true
                autoExpanded = true
                refreshDiagnosis()
            } else if expanded == false {
                expanded = true
                autoExpanded = true
            }
        } else if alarmActive && peakTemp <= threshold - hysteresis {
            alarmActive = false
            if autoExpanded {
                expanded = false
                autoExpanded = false
            }
        }
    }

    func toggleExpanded() {
        expanded.toggle()
        if expanded {
            autoExpanded = false
            refreshDiagnosis()
        } else {
            autoExpanded = false
        }
    }

    func collapse() {
        expanded = false
        autoExpanded = false
    }

    func adjustThreshold(_ delta: Double) {
        let next = min(110, max(50, threshold + delta))
        threshold = next
    }

    func refreshDiagnosis() {
        let allProcesses = ProcessSampler.snapshot()
        let peakProcessCPU = allProcesses.first?.cpu ?? 0
        droneMachine.update(loadCPU: peakProcessCPU)
        applyDroneState(droneMachine.state(alarmActive: alarmActive))
        applyDiagnosis(allProcesses: allProcesses)
    }

    /// Entering the hot state is immediate; every other visual change waits
    /// until the current clip has been on screen for `droneMinDwell`, so a
    /// temperature hovering around the threshold does not make the drone
    /// flip-flop between clips.
    private func applyDroneState(_ desired: DroneState) {
        guard desired != droneState else { return }
        let now = Date()
        let elapsed = now.timeIntervalSince(droneStateChangedAt)
        if desired == .calor || elapsed >= droneMinDwell {
            droneState = desired
            droneStateChangedAt = now
        }
    }

    func perform(_ action: RemediationAction) {
        guard !busy else { return }
        if action.kind == .wait { return }
        busy = true
        let pid = action.pid
        let serverName = action.serverName ?? ""
        let paths = action.configPaths
        let kind = action.kind

        Task { [weak self] in
            let results: [FixResult] = await Task.detached(priority: .userInitiated) {
                switch kind {
                case .killProcess:
                    guard let pid else { return [] }
                    return [FixExecutor.killProcess(pid: pid)]
                case .disableMCPServer:
                    return FixExecutor.disableMCPServer(serverName: serverName, configPaths: paths)
                case .wait:
                    return []
                }
            }.value
            guard let self else { return }
            self.actionsLog.append(contentsOf: results.map { $0.message })
            if self.actionsLog.count > 6 {
                self.actionsLog.removeFirst(self.actionsLog.count - 6)
            }
            self.busy = false
            self.refreshDiagnosis()
        }
    }
}
