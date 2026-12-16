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

    // Disk analysis state
    @Published var diskScanning = false
    @Published var diskReport: DiskAnalysis?
    @Published var diskProgress = ""
    @Published var showDiskPanel = false

    let hysteresis: Double = 4
    private let reader = SMCReader()
    private var timer: Timer?
    private var ticksSinceDiagnosis = 0
    private var autoExpanded = false
    private var droneMachine = DroneStateMachine()
    private var machineDroneState: DroneState = .normal
    private var diskGeneration = 0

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
        // Compute everything for this tick before publishing, so the numeric
        // temperature and the animation state always change in the same render.
        refreshTemperature()
        updateAlarmState()
        ticksSinceDiagnosis += 1

        // Sample the process table every tick: the top consumer feeds the
        // sustained-load state of the drone, and the full tree (not just the
        // top list) lets the diagnosis explain who launched each process.
        let allProcesses = ProcessSampler.snapshot()
        let peakProcessCPU = allProcesses.first?.cpu ?? 0
        droneMachine.update(loadCPU: peakProcessCPU)
        machineDroneState = droneMachine.state(alarmActive: alarmActive)
        syncDroneState()

        if (alarmActive || expanded) && ticksSinceDiagnosis >= 2 && !diskScanning {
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
            if !showDiskPanel { refreshDiagnosis() }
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
        machineDroneState = droneMachine.state(alarmActive: alarmActive)
        syncDroneState()
        applyDiagnosis(allProcesses: allProcesses)
    }

    /// The visual state follows the temperature/load machine, except while a
    /// disk analysis is running: then the drone stays on the glasses clip until
    /// the report arrives.
    private func syncDroneState() {
        let target: DroneState = diskScanning ? .analisis : machineDroneState
        if droneState != target {
            droneState = target
        }
    }

    // MARK: - Disk analysis

    func startDiskAnalysis() {
        guard !diskScanning else { return }
        diskGeneration += 1
        let generation = diskGeneration
        showDiskPanel = true
        expanded = true
        autoExpanded = false
        diskReport = nil
        diskScanning = true
        diskProgress = "Preparando análisis…"
        actionsLog.removeAll()
        syncDroneState()

        Task.detached(priority: .userInitiated) { [weak self] in
            let report = DiskAnalyzer.analyze(homePath: NSHomeDirectory()) { path in
                Task { @MainActor [weak self] in
                    guard let self, self.diskGeneration == generation, self.diskScanning else { return }
                    self.diskProgress = path
                }
            }
            await MainActor.run { [weak self] in
                guard let self, self.diskGeneration == generation else { return }
                self.diskScanning = false
                self.diskProgress = ""
                if let report {
                    self.diskReport = report
                } else {
                    self.actionsLog.append("No pude analizar el disco.")
                }
                self.syncDroneState()
                if self.showDiskPanel && !self.expanded {
                    self.expanded = true
                }
            }
        }
    }

    func closeDiskPanel() {
        showDiskPanel = false
    }

    func cleanDisk(_ suggestion: CleanupSuggestion) {
        guard !busy, !diskScanning else { return }
        busy = true
        let target = suggestion
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                DiskCleaner.clean(target)
            }.value
            guard let self else { return }
            self.actionsLog.append(result.message)
            if self.actionsLog.count > 6 {
                self.actionsLog.removeFirst(self.actionsLog.count - 6)
            }
            if let report = self.diskReport {
                let remaining = report.cleanupSuggestions.filter { $0.id != target.id }
                self.diskReport = DiskAnalysis(
                    volume: report.volume,
                    homePath: report.homePath,
                    topEntries: report.topEntries,
                    cleanupSuggestions: remaining,
                    scannedBytes: max(0, report.scannedBytes - target.bytes),
                    fileCount: report.fileCount,
                    duration: report.duration,
                    finishedAt: report.finishedAt
                )
            }
            self.busy = false
        }
    }

    // MARK: - Process remediation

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
