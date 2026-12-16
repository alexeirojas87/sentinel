import Foundation

public struct FixResult: Equatable, Sendable {
    public let success: Bool
    public let message: String

    public init(success: Bool, message: String) {
        self.success = success
        self.message = message
    }
}

/// Executes the remediation actions the diagnosis engine proposes.
public enum FixExecutor {
    /// Sends SIGTERM, waits `graceSeconds`, then SIGKILL if the process is still alive.
    public static func killProcess(pid: Int32, graceSeconds: Double = 1.5) -> FixResult {
        guard pid > 1 else {
            return FixResult(success: false, message: "Me niego a matar el PID \(pid).")
        }
        guard pid != getpid() else {
            return FixResult(success: false, message: "Ese PID es este mismo agente.")
        }
        guard let sample = ProcessSampler.sample(limit: 200).first(where: { $0.pid == pid }) else {
            return FixResult(success: true, message: "El proceso PID \(pid) ya no está corriendo.")
        }
        guard !DiagnosisEngine.protectedExecutables.contains(sample.executableName) else {
            return FixResult(success: false, message: "\(sample.executableName) está protegido; no lo mato.")
        }
        if kill(pid, SIGTERM) != 0 {
            let err = String(cString: strerror(errno))
            return FixResult(success: false, message: "No pude enviar SIGTERM a PID \(pid): \(err).")
        }
        let deadline = Date().addingTimeInterval(graceSeconds)
        while Date() < deadline {
            if kill(pid, 0) != 0 { break }
            usleep(100_000)
        }
        if kill(pid, 0) == 0 {
            if kill(pid, SIGKILL) != 0 {
                let err = String(cString: strerror(errno))
                return FixResult(success: false, message: "No pude forzar SIGKILL a PID \(pid): \(err).")
            }
            return FixResult(success: true, message: "Proceso \(sample.executableName) (PID \(pid)) terminado con SIGKILL.")
        }
        return FixResult(success: true, message: "Proceso \(sample.executableName) (PID \(pid)) terminado con SIGTERM.")
    }

    /// Removes the MCP server block from each config path, leaving a timestamped backup next to it.
    public static func disableMCPServer(serverName: String, configPaths: [String]) -> [FixResult] {
        var results: [FixResult] = []
        let stamp = Int(Date().timeIntervalSince1970)
        for path in configPaths {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                results.append(FixResult(success: false, message: "No pude leer \(path)."))
                continue
            }
            guard let updated = MCPConfigScanner.removeSection(fromTOML: text, serverName: serverName) else {
                results.append(FixResult(success: false, message: "No encontré [mcp_servers.\(serverName)] en \(path)."))
                continue
            }
            let backupPath = "\(path).bak-tempsentinel-\(stamp)"
            do {
                try text.write(toFile: backupPath, atomically: true, encoding: .utf8)
                try updated.write(toFile: path, atomically: true, encoding: .utf8)
                results.append(FixResult(success: true, message: "Quité \(serverName) de \((path as NSString).lastPathComponent) (backup: \((backupPath as NSString).lastPathComponent))."))
            } catch {
                results.append(FixResult(success: false, message: "Error escribiendo \(path): \(error.localizedDescription)"))
            }
        }
        if results.isEmpty {
            results.append(FixResult(success: false, message: "No había rutas de configuración para tocar."))
        }
        return results
    }
}
