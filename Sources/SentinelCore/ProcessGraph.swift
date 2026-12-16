import Foundation

/// Snapshot of the process table that can answer "who started this process?":
/// resolves the parent chain and finds the owning .app bundle, if any.
public struct ProcessGraph: Sendable {
    public let processes: [ProcessSample]
    private let byPID: [Int32: ProcessSample]

    public init(_ processes: [ProcessSample]) {
        self.processes = processes
        var map: [Int32: ProcessSample] = [:]
        map.reserveCapacity(processes.count)
        for process in processes where map[process.pid] == nil {
            map[process.pid] = process
        }
        self.byPID = map
    }

    public func parent(of process: ProcessSample) -> ProcessSample? {
        guard process.ppid > 0, process.ppid != process.pid else { return nil }
        return byPID[process.ppid]
    }

    /// Ancestors of `process`, nearest parent first. Stops at launchd (PID 1),
    /// on cycles, or after `maxDepth` hops.
    public func ancestry(of process: ProcessSample, maxDepth: Int = 10) -> [ProcessSample] {
        var result: [ProcessSample] = []
        var seen: Set<Int32> = [process.pid]
        var cursor = parent(of: process)
        var depth = 0
        while let current = cursor, depth < maxDepth, !seen.contains(current.pid) {
            result.append(current)
            seen.insert(current.pid)
            if current.pid == 1 { break }
            cursor = parent(of: current)
            depth += 1
        }
        return result
    }

    /// Extracts `Foo` from any command path containing `/Foo.app/` or ending in `/Foo.app`.
    public static func appBundleName(fromCommand command: String) -> String? {
        if let range = command.range(of: ".app/") {
            return (String(command[..<range.lowerBound]) as NSString).lastPathComponent
        }
        if command.hasSuffix(".app") {
            return (command as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        }
        return nil
    }

    /// Nearest `.app` bundle among the process itself and its ancestors
    /// (for example the editor/terminal/app that launched a helper binary).
    public func owningApp(for process: ProcessSample) -> String? {
        if let own = Self.appBundleName(fromCommand: process.command) { return own }
        for ancestor in ancestry(of: process) {
            if let app = Self.appBundleName(fromCommand: ancestor.command) {
                return app
            }
        }
        return nil
    }

    /// Human readable chain from the process up to launchd, e.g.
    /// `dotnet (PID 942) ← zsh (PID 500) ← Orca (PID 39524) ← launchd (PID 1)`.
    public func chain(from process: ProcessSample, maxDepth: Int = 8) -> [String] {
        var parts: [String] = ["\(process.executableName) (PID \(process.pid))"]
        for ancestor in ancestry(of: process, maxDepth: maxDepth) {
            parts.append("\(ancestor.executableName) (PID \(ancestor.pid))")
        }
        return parts
    }

    /// A one-line explanation of where a process comes from, for the diagnosis card.
    public func originLine(for process: ProcessSample) -> String {
        let parts = chain(from: process)
        let joined = parts.joined(separator: " ← ")
        if let app = owningApp(for: process) {
            if app == process.executableName {
                return "App: \(joined)"
            }
            return "Lo generó \(app): \(joined)"
        }
        return "Origen: \(joined)"
    }
}
