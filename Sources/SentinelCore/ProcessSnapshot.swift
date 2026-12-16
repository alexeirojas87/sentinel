import Foundation

public struct ProcessSample: Equatable, Sendable {
    public let pid: Int32
    public let ppid: Int32
    public let cpu: Double
    public let elapsed: TimeInterval
    public let command: String

    public init(pid: Int32, ppid: Int32 = 0, cpu: Double, elapsed: TimeInterval, command: String) {
        self.pid = pid
        self.ppid = ppid
        self.cpu = cpu
        self.elapsed = elapsed
        self.command = command
    }

    public var executablePath: String {
        command.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? command
    }

    public var executableName: String {
        // Paths like `/Applications/Microsoft Teams.app/Contents/...` contain spaces;
        // prefer the bundle name so grouping and labels stay readable.
        if let appRange = command.range(of: ".app/") {
            return (String(command[..<appRange.lowerBound]) as NSString).lastPathComponent
        }
        return (executablePath as NSString).lastPathComponent
    }
}

public enum ProcessSampler {
    /// Full process table sorted by CPU descending.
    public static func snapshot() -> [ProcessSample] {
        parse(runPS()).sorted { $0.cpu > $1.cpu }
    }

    /// Top `limit` processes by CPU usage.
    public static func sample(limit: Int = 40) -> [ProcessSample] {
        Array(snapshot().prefix(limit))
    }

    public static func runPS() -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Ao", "pid,ppid,%cpu,etime,command"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    public static func parse(_ output: String) -> [ProcessSample] {
        var samples: [ProcessSample] = []
        samples.reserveCapacity(512)
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            if let sample = parseLine(String(rawLine)) {
                samples.append(sample)
            }
        }
        return samples
    }

    public static func parseLine(_ line: String) -> ProcessSample? {
        var rest = Substring(line)
        func nextToken() -> String? {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard !rest.isEmpty else { return nil }
            let token = rest.prefix(while: { $0 != " " && $0 != "\t" })
            rest = rest.dropFirst(token.count)
            return String(token)
        }
        guard let pidText = nextToken(), let pid = Int32(pidText),
              let ppidText = nextToken(), let ppid = Int32(ppidText),
              let cpuText = nextToken(), let cpu = Double(cpuText),
              let etimeText = nextToken(),
              let elapsed = parseElapsed(etimeText)
        else { return nil }
        let command = rest.drop(while: { $0 == " " || $0 == "\t" }).trimmingCharacters(in: .whitespaces)
        guard !command.isEmpty else { return nil }
        return ProcessSample(pid: pid, ppid: ppid, cpu: cpu, elapsed: elapsed, command: command)
    }

    /// Parses `ps` etime formats: `MM:SS`, `HH:MM:SS`, `D-HH:MM:SS`.
    public static func parseElapsed(_ text: String) -> TimeInterval? {
        var days = 0
        var rest = text
        if let dashIndex = text.firstIndex(of: "-") {
            let dayPart = String(text[..<dashIndex])
            guard let d = Int(dayPart) else { return nil }
            days = d
            rest = String(text[text.index(after: dashIndex)...])
        }
        let parts = rest.split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        let nums = parts.map { $0! }
        switch nums.count {
        case 2:
            return TimeInterval(days * 86400 + nums[0] * 60 + nums[1])
        case 3:
            return TimeInterval(days * 86400 + nums[0] * 3600 + nums[1] * 60 + nums[2])
        default:
            return nil
        }
    }

    /// Human-friendly uptime, e.g. `4d 4h 5m`.
    public static func formatElapsed(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}
