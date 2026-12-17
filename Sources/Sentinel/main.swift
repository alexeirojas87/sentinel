import AppKit
import Foundation
import SentinelCore

func runOnce() {
    let reader = SMCReader()
    if let reading = reader.read() {
        print(String(format: "Peak: %.1f°C  Avg: %.1f°C  (sensors: %d)", reading.peakCelsius, reading.averageCelsius, reading.sensorCount))
    } else {
        print("No pude leer sensores SMC.")
    }
    if let fans = FanReader.read() {
        print(fans.detailText)
    } else {
        print("Ventiladores: no disponibles")
    }
    let all = ProcessSampler.snapshot()
    print("\nTop CPU:")
    for p in all.prefix(8) {
        print(String(format: "  %5d  %5.1f%%  %-10@  %@", p.pid, p.cpu, ProcessSampler.formatElapsed(p.elapsed) as NSString, p.command.prefix(90) as NSString))
    }
    let matches = MCPConfigScanner.scan()
    let graph = ProcessGraph(all)
    let findings = DiagnosisEngine.diagnose(processes: Array(all.prefix(40)), mcpMatches: matches, graph: graph)
    print("\nDiagnóstico:")
    if findings.isEmpty {
        print("  (nada que destacar)")
    }
    for f in findings {
        print(String(format: "  [%.0f%%] %@ — %@", f.impactCPU, f.title, f.detail))
        for origin in f.originLines {
            print("      ↳ \(origin)")
        }
        for a in f.actions {
            print("      · \(a.title): \(a.detail)")
        }
    }
}

func dumpSensors() {
    let reader = SMCReader()
    let all = reader.dumpAll().sorted { $0.celsius > $1.celsius }
    for (key, celsius) in all {
        print(String(format: "  %@  %.2f°C", key, celsius))
    }
    print("total: \(all.count) sensores (\(reader.discoveredKeyCount) claves)")
}

let arguments = CommandLine.arguments
if arguments.contains("--once") {
    runOnce()
    exit(0)
}
if arguments.contains("--sensors") {
    dumpSensors()
    exit(0)
}
if arguments.contains("--disk") {
    let started = Date()
    let report = DiskAnalyzer.analyze(progress: { path in
        if !path.isEmpty { FileHandle.standardError.write("[scan] \(path)\n".data(using: .utf8)!) }
    })
    if let report {
        print("Volumen \(report.volume.mountPath): total \(DiskCleaner.formatBytes(report.volume.totalBytes)), usado \(DiskCleaner.formatBytes(report.volume.usedBytes)), libre \(DiskCleaner.formatBytes(report.volume.freeBytes))")
        print("Escaneado: \(DiskCleaner.formatBytes(report.scannedBytes)) en \(report.fileCount) archivos (\(String(format: "%.1f", report.duration))s)")
        print("\nTop carpetas en tu home:")
        for entry in report.topEntries.prefix(12) {
            print("  \(DiskCleaner.formatBytes(entry.bytes).padding(toLength: 10, withPad: " ", startingAt: 0))  \(entry.name)")
        }
        print("\nLimpieza sugerida (\(DiskCleaner.formatBytes(report.totalCleanableBytes))):")
        for s in report.cleanupSuggestions {
            print("  [\(s.safety.label)] \(s.title): \(DiskCleaner.formatBytes(s.bytes)) — \(s.path)")
        }
    } else {
        print("No pude analizar el disco.")
    }
    exit(0)
}
if arguments.contains("--check-resources") {
    for state in [DroneState.normal, .carga, .calor, .analisis] {
        let video = DroneAssets.videoURL(for: state)?.path ?? "MISSING"
        let poster = DroneAssets.poster(for: state) != nil ? "ok" : "MISSING"
        let barFrames = DroneAssets.barFrames(for: state).count
        print("\(state.rawValue): video=\(video) poster=\(poster) barFrames=\(barFrames)")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
