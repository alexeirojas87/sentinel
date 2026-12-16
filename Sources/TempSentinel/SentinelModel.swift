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
    @Published var threshold: Double {
        didSet { UserDefaults.standard.set(threshold, forKey: "threshold") }
    }

    let hysteresis: Double = 4
    private let reader = SMCReader()
    private var timer: Timer?
    private var ticksSinceDiagnosis = 0
    private var autoExpanded = false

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
        if (alarmActive || expanded) && ticksSinceDiagnosis >= 2 {
            ticksSinceDiagnosis = 0
            refreshDiagnosis()
        }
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
        findingsLoading = findings.isEmpty
        let processes = ProcessSampler.sample(limit: 40)
        let matches = MCPConfigScanner.scan()
        let diagnosed = DiagnosisEngine.diagnose(processes: processes, mcpMatches: matches)
        findings = diagnosed
        findingsLoading = false
        ticksSinceDiagnosis = 0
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
