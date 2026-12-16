import Foundation

public struct RemediationAction: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case killProcess
        case disableMCPServer
        case wait
    }

    public let kind: Kind
    public let title: String
    public let detail: String
    public let pid: Int32?
    public let serverName: String?
    public let configPaths: [String]

    public init(
        kind: Kind,
        title: String,
        detail: String,
        pid: Int32? = nil,
        serverName: String? = nil,
        configPaths: [String] = []
    ) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.pid = pid
        self.serverName = serverName
        self.configPaths = configPaths
    }
}

public enum FindingKind: String, Equatable, Sendable {
    case orphanedMCP
    case photoAnalysis
    case virtualMachine
    case simulator
    case busyProcess
}

public struct Finding: Equatable, Sendable {
    public let kind: FindingKind
    public let title: String
    public let detail: String
    public let impactCPU: Double
    public let processes: [ProcessSample]
    public let actions: [RemediationAction]
    /// "Who launched this" lines, one per process, resolved from the process tree.
    public let originLines: [String]

    public init(
        kind: FindingKind,
        title: String,
        detail: String,
        impactCPU: Double,
        processes: [ProcessSample],
        actions: [RemediationAction],
        originLines: [String] = []
    ) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.impactCPU = impactCPU
        self.processes = processes
        self.actions = actions
        self.originLines = originLines
    }
}

/// Pure, testable rules that explain what is heating the CPU and how to fix it.
public enum DiagnosisEngine {
    /// Processes we never offer to kill.
    public static let protectedExecutables: Set<String> = [
        "WindowServer", "kernel_task", "launchd", "loginwindow", "Dock", "Finder",
        "SystemUIServer", "ControlCenter", "WindowManager", "coreaudiod",
        "TempSentinel", "opencode", "Terminal", "iTerm2",
        "diskimagesiod", "syspolicyd", "mds_stores", "mdworker", "mdworker_shared",
        "runningboardd", "powerd", "logd", "configd",
    ]

    public static func isProtected(_ sample: ProcessSample) -> Bool {
        if protectedExecutables.contains(sample.executableName) || sample.pid <= 1 { return true }
        // Never offer to kill Apple system daemons that live under protected prefixes.
        let path = sample.executablePath
        return path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") || path.hasPrefix("/usr/sbin/")
    }

    public static func isSimulator(_ sample: ProcessSample) -> Bool {
        sample.command.contains("CoreSimulator") || sample.command.contains("Simulator.app")
            || sample.executableName == "launchd_sim"
    }

    public static func isMCPProcess(_ sample: ProcessSample) -> Bool {
        let command = sample.command.lowercased()
        if command.contains("/node_modules/@azure/mcp") || command.contains("azmcp server") { return true }
        if command.contains("/mcp-darwin-") || command.contains("@modelcontextprotocol/server") { return true }
        let looksLikeNpxMCP = (command.contains("server start") || command.contains(" server ")) && command.contains("/mcp")
        return looksLikeNpxMCP
    }

    public static func isPhotoAnalysis(_ sample: ProcessSample) -> Bool {
        sample.executableName == "mediaanalysisd" || sample.executableName == "photoanalysisd"
    }

    public static func isVirtualMachine(_ sample: ProcessSample) -> Bool {
        let command = sample.command
        return sample.executableName == "com.apple.Virtualization.VirtualMachine"
            || command.contains("Virtualization.VirtualMachine")
            || sample.executableName.lowercased().contains("qemu")
            || sample.executableName == "UTM"
    }

    public static func diagnose(
        processes: [ProcessSample],
        mcpMatches: [MCPServerMatch],
        cpuThreshold: Double = 20,
        mcpCpuThreshold: Double = 10,
        graph: ProcessGraph? = nil
    ) -> [Finding] {
        var findings: [Finding] = []
        var handledPIDs = Set<Int32>()
        func origins(for samples: [ProcessSample], limit: Int = 3) -> [String] {
            guard let graph else { return [] }
            return samples.prefix(limit).map { graph.originLine(for: $0) }
        }

        // 1. MCP servers: leaked or busy-looping ones are the classic culprit.
        for sample in processes where sample.cpu >= mcpCpuThreshold && isMCPProcess(sample) {
            handledPIDs.insert(sample.pid)
            let matching = mcpMatches.filter { sample.command.contains($0.packageToken) }
            let package = matching.first?.packageToken ?? "MCP server"
            let name = matching.first.map { " (\($0.serverName))" } ?? ""
            var actions: [RemediationAction] = [
                RemediationAction(
                    kind: .killProcess,
                    title: "Matar el proceso",
                    detail: "Envía SIGTERM a \(sample.executableName) (PID \(sample.pid)); si no sale, SIGKILL.",
                    pid: sample.pid
                ),
            ]
            for match in matching {
                actions.append(RemediationAction(
                    kind: .disableMCPServer,
                    title: "Quitar \(match.serverName) de la config",
                    detail: "Borra el bloque [mcp_servers.\(match.serverName)] en \(match.configPath) (con backup .bak).",
                    serverName: match.serverName,
                    configPaths: [match.configPath]
                ))
            }
            actions.append(RemediationAction(
                kind: .wait,
                title: "Ignorar",
                detail: "Dejarlo corriendo.",
                pid: sample.pid
            ))
            let uptime = ProcessSampler.formatElapsed(sample.elapsed)
            findings.append(Finding(
                kind: .orphanedMCP,
                title: "Servidor MCP colgado\(name)",
                detail: "\(sample.executableName) (PID \(sample.pid)) está al \(String(format: "%.0f", sample.cpu))% de CPU desde hace \(uptime) usando \(package). Un servidor MCP no debería consumir CPU en reposo: probablemente quedó huérfano de una sesión cerrada.",
                impactCPU: sample.cpu,
                processes: [sample],
                actions: actions,
                originLines: origins(for: [sample])
            ))
        }

        // 2. Photos / Spotlight media analysis.
        for sample in processes where sample.cpu >= cpuThreshold && isPhotoAnalysis(sample) && !handledPIDs.contains(sample.pid) {
            handledPIDs.insert(sample.pid)
            findings.append(Finding(
                kind: .photoAnalysis,
                title: "Análisis de Photos en curso",
                detail: "\(sample.executableName) (PID \(sample.pid)) está analizando tu fototeca al \(String(format: "%.0f", sample.cpu))%. Es normal después de importar fotos o de una actualización; suele terminar solo.",
                impactCPU: sample.cpu,
                processes: [sample],
                actions: [
                    RemediationAction(kind: .wait, title: "Dejar que termine", detail: "Suele bajar cuando termina de indexar.", pid: sample.pid),
                    RemediationAction(
                        kind: .killProcess,
                        title: "Matar el proceso",
                        detail: "Puede reiniciarse después; Photos volverá a analizar más tarde.",
                        pid: sample.pid
                    ),
                ],
                originLines: origins(for: [sample])
            ))
        }

        // 3. Virtual machines.
        for sample in processes where sample.cpu >= cpuThreshold && isVirtualMachine(sample) && !handledPIDs.contains(sample.pid) {
            handledPIDs.insert(sample.pid)
            findings.append(Finding(
                kind: .virtualMachine,
                title: "Máquina virtual consumiendo CPU",
                detail: "\(sample.executableName) (PID \(sample.pid)) usa \(String(format: "%.0f", sample.cpu))%. Cerrar la VM libera CPU y también memoria (swap).",
                impactCPU: sample.cpu,
                processes: [sample],
                actions: [
                    RemediationAction(kind: .wait, title: "Dejar que termine", detail: "Ignorar por ahora.", pid: sample.pid),
                    RemediationAction(kind: .killProcess, title: "Cerrar el proceso de la VM", detail: "Corta la VM de golpe; guardá lo que estés haciendo adentro.", pid: sample.pid),
                ],
                originLines: origins(for: [sample])
            ))
        }

        // 4. iOS Simulator / CoreSimulator processes.
        for sample in processes where sample.cpu >= cpuThreshold && isSimulator(sample) && !handledPIDs.contains(sample.pid) {
            handledPIDs.insert(sample.pid)
            findings.append(Finding(
                kind: .simulator,
                title: "Simulador de iOS corriendo",
                detail: "El simulador (PID \(sample.pid)) usa \(String(format: "%.0f", sample.cpu))% de CPU. Un simulador booteado consume CPU de forma sostenida; cerralo desde Xcode o el menú si no lo estás usando.",
                impactCPU: sample.cpu,
                processes: [sample],
                actions: [
                    RemediationAction(
                        kind: .killProcess,
                        title: "Cerrar el simulador",
                        detail: "Envía SIGTERM al proceso del simulador; los apps abiertas adentro pierden estado.",
                        pid: sample.pid
                    ),
                    RemediationAction(kind: .wait, title: "Ignorar", detail: "Dejarlo corriendo.", pid: sample.pid),
                ],
                originLines: origins(for: [sample])
            ))
        }

        // 5. Generic busy processes, grouped by executable name.
        var groups: [String: [ProcessSample]] = [:]
        for sample in processes where sample.cpu >= cpuThreshold && !handledPIDs.contains(sample.pid) && !isProtected(sample) {
            groups[sample.executableName, default: []].append(sample)
        }
        for (name, samples) in groups {
            let total = samples.reduce(0) { $0 + $1.cpu }
            let sorted = samples.sorted { $0.cpu > $1.cpu }
            let top = sorted.prefix(3).map { "PID \($0.pid) \(String(format: "%.0f", $0.cpu))%" }.joined(separator: ", ")
            var actions: [RemediationAction] = []
            if let biggest = sorted.first {
                actions.append(RemediationAction(
                    kind: .killProcess,
                    title: "Matar \(biggest.executableName) (PID \(biggest.pid))",
                    detail: "Envía SIGTERM; si no sale en 1.5s, SIGKILL. Perdés lo no guardado de ese proceso.",
                    pid: biggest.pid
                ))
            }
            actions.append(RemediationAction(kind: .wait, title: "Ignorar", detail: "Dejarlo corriendo."))
            findings.append(Finding(
                kind: .busyProcess,
                title: "\(name) consumiendo CPU",
                detail: "\(sorted.count == 1 ? "Este proceso usa" : "Estos \(sorted.count) procesos usan") \(String(format: "%.0f", total))% de CPU (\(top)).",
                impactCPU: total,
                processes: sorted,
                actions: actions,
                originLines: origins(for: sorted)
            ))
        }

        return findings.sorted { $0.impactCPU > $1.impactCPU }
    }
}
