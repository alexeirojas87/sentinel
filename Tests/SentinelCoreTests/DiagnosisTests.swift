import XCTest
@testable import SentinelCore

final class DiagnosisTests: XCTestCase {
    func testParsesPSLineWithArguments() {
        let line = " 1234  77  86.1 04-04:05:44 /Users/x/.npm/_npx/abc/node_modules/@azure/mcp-darwin-arm64/dist/azmcp server start --namespace monitor --read-only"
        let sample = ProcessSampler.parseLine(line)
        XCTAssertNotNil(sample)
        XCTAssertEqual(sample?.pid, 1234)
        XCTAssertEqual(sample?.ppid, 77)
        XCTAssertEqual(sample?.cpu ?? 0, 86.1, accuracy: 0.001)
        let expectedElapsed: TimeInterval = 360_344
        XCTAssertEqual(sample?.elapsed, expectedElapsed)
        XCTAssertEqual(sample?.executableName, "azmcp")
    }

    func testProcessGraphResolvesOwningAppThroughAncestors() {
        let launchd = ProcessSample(pid: 1, ppid: 0, cpu: 0, elapsed: 500_000, command: "/sbin/launchd")
        let orca = ProcessSample(pid: 300, ppid: 1, cpu: 9, elapsed: 5_000, command: "/Applications/Orca.app/Contents/MacOS/Orca")
        let shell = ProcessSample(pid: 500, ppid: 300, cpu: 0, elapsed: 600, command: "/bin/zsh -l")
        let dotnet = ProcessSample(pid: 942, ppid: 500, cpu: 82, elapsed: 120, command: "/usr/local/share/dotnet/dotnet run --project Api")
        let graph = ProcessGraph([launchd, orca, shell, dotnet])

        XCTAssertEqual(graph.parent(of: dotnet)?.pid, 500)
        XCTAssertEqual(graph.owningApp(for: dotnet), "Orca")
        XCTAssertEqual(graph.ancestry(of: dotnet).map(\.pid), [500, 300, 1])
        let origin = graph.originLine(for: dotnet)
        XCTAssertTrue(origin.hasPrefix("Lo generó Orca:"), origin)
        XCTAssertTrue(origin.contains("dotnet (PID 942)"), origin)
        XCTAssertTrue(origin.contains("zsh (PID 500)"), origin)
        XCTAssertTrue(origin.contains("launchd (PID 1)"), origin)
    }

    func testProcessGraphWithoutAppFallsBackToOriginChain() {
        let launchd = ProcessSample(pid: 1, ppid: 0, cpu: 0, elapsed: 500_000, command: "/sbin/launchd")
        let daemon = ProcessSample(pid: 77, ppid: 1, cpu: 50, elapsed: 100, command: "/usr/libexec/diskimagesiod")
        let graph = ProcessGraph([launchd, daemon])
        XCTAssertNil(graph.owningApp(for: daemon))
        let origin = graph.originLine(for: daemon)
        XCTAssertTrue(origin.hasPrefix("Origen:"), origin)
        XCTAssertTrue(origin.contains("diskimagesiod (PID 77)"), origin)
    }

    func testDiagnosisIncludesOriginLinesWhenGraphProvided() {
        let orca = ProcessSample(pid: 300, ppid: 1, cpu: 1, elapsed: 5000, command: "/Applications/Orca.app/Contents/MacOS/Orca")
        let shell = ProcessSample(pid: 500, ppid: 300, cpu: 0, elapsed: 600, command: "/bin/zsh -l")
        let dotnet = ProcessSample(pid: 942, ppid: 500, cpu: 82, elapsed: 120, command: "/usr/local/share/dotnet/dotnet run")
        let graph = ProcessGraph([orca, shell, dotnet])

        let findings = DiagnosisEngine.diagnose(processes: [dotnet], mcpMatches: [], graph: graph)
        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.originLines.count, 1)
        XCTAssertTrue(findings.first?.originLines.first?.contains("Lo generó Orca") ?? false)
    }

    func testParsesElapsedFormats() {
        let short: TimeInterval = 2_598
        let hours: TimeInterval = 16_998
        let days: TimeInterval = 360_344
        XCTAssertEqual(ProcessSampler.parseElapsed("43:18"), short)
        XCTAssertEqual(ProcessSampler.parseElapsed("04:43:18"), hours)
        XCTAssertEqual(ProcessSampler.parseElapsed("04-04:05:44"), days)
        XCTAssertNil(ProcessSampler.parseElapsed("nope"))
    }

    func testAppBundleNameWithSpaces() {
        let sample = ProcessSample(
            pid: 5,
            cpu: 40,
            elapsed: 100,
            command: "/Applications/Microsoft Teams.app/Contents/Helpers/Teams Helper.app/Contents/MacOS/Helper"
        )
        XCTAssertEqual(sample.executableName, "Microsoft Teams")
    }

    func testDetectsRunawayMCPAndOffersKillAndConfigRemoval() {
        let azure = ProcessSample(
            pid: 41216,
            cpu: 99,
            elapsed: 4 * 86400,
            command: "/Users/x/.npm/_npx/5414/node_modules/@azure/mcp-darwin-arm64/dist/azmcp server start --namespace monitor --read-only"
        )
        let match = MCPServerMatch(
            configPath: "/Users/x/.codex/config.toml",
            serverName: "azure-monitor",
            packageToken: "@azure/mcp"
        )
        let findings = DiagnosisEngine.diagnose(processes: [azure], mcpMatches: [match])
        XCTAssertEqual(findings.count, 1)
        let finding = findings[0]
        XCTAssertEqual(finding.kind, .orphanedMCP)
        XCTAssertTrue(finding.actions.contains { $0.kind == .killProcess && $0.pid == 41216 })
        XCTAssertTrue(finding.actions.contains { $0.kind == .disableMCPServer && $0.serverName == "azure-monitor" })
    }

    func testIgnoresIdleMCPAndProtectedProcesses() {
        let idleMCP = ProcessSample(pid: 10, cpu: 0.2, elapsed: 100, command: "azmcp server start")
        let windowServer = ProcessSample(pid: 422, cpu: 80, elapsed: 100, command: "/System/Library/.../WindowServer")
        let findings = DiagnosisEngine.diagnose(processes: [idleMCP, windowServer], mcpMatches: [])
        XCTAssertTrue(findings.isEmpty)
    }

    func testDetectsMediaAnalysisAndVirtualMachine() {
        let media = ProcessSample(pid: 33088, cpu: 76, elapsed: 7200, command: "/System/.../MediaAnalysis.framework/mediaanalysisd")
        let vm = ProcessSample(pid: 2472, cpu: 40, elapsed: 3600, command: "/System/.../Virtualization.VirtualMachine")
        let findings = DiagnosisEngine.diagnose(processes: [media, vm], mcpMatches: [])
        XCTAssertEqual(findings.first?.kind, .photoAnalysis)
        XCTAssertTrue(findings.contains { $0.kind == .virtualMachine })
    }

    func testGroupsGenericBusyProcessesByExecutable() {
        let a = ProcessSample(pid: 100, cpu: 30, elapsed: 100, command: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome Helper")
        let b = ProcessSample(pid: 101, cpu: 25, elapsed: 100, command: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome Helper")
        let findings = DiagnosisEngine.diagnose(processes: [a, b], mcpMatches: [])
        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.kind, .busyProcess)
        XCTAssertEqual(findings.first?.impactCPU ?? 0, 55, accuracy: 0.001)
        XCTAssertEqual(findings.first?.actions.first?.kind, .killProcess)
    }

    func testElapsedFormatting() {
        let fourDaysFourHours: TimeInterval = 360_300
        let twoHours: TimeInterval = 7_260
        XCTAssertEqual(ProcessSampler.formatElapsed(fourDaysFourHours), "4d 4h 5m")
        XCTAssertEqual(ProcessSampler.formatElapsed(twoHours), "2h 1m")
    }

    func testSystemDaemonsAreProtectedAndSimulatorIsFlagged() {
        let disk = ProcessSample(pid: 75456, cpu: 60, elapsed: 10, command: "/usr/libexec/diskimagesiod")
        let sim = ProcessSample(
            pid: 75472,
            cpu: 42,
            elapsed: 10,
            command: "/Library/Developer/CoreSimulator/Volumes/iOS_23F77/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS.simruntime/Contents/Resources/RuntimeRoot/usr/libexec/launchd_sim"
        )
        let findings = DiagnosisEngine.diagnose(processes: [disk, sim], mcpMatches: [])
        XCTAssertFalse(findings.contains { $0.kind == .busyProcess })
        XCTAssertTrue(findings.contains { $0.kind == .simulator })
    }
}

final class MCPConfigTests: XCTestCase {
    private let sampleTOML = """
    model = "gpt"

    [mcp_servers.context7]
    url = "https://mcp.context7.com/mcp"

    [mcp_servers.azure-monitor]
    command = "npx"
    args = ["-y", "@azure/mcp@latest", "server", "start", "--namespace", "monitor", "--read-only"]

    [notice.model_migrations]
    "gpt-5.1" = "gpt-5.2"
    """

    func testParsesPackageMCPServersOnly() {
        let matches = MCPConfigScanner.parseServers(inTOML: sampleTOML, path: "/tmp/config.toml")
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.serverName, "azure-monitor")
        XCTAssertEqual(matches.first?.packageToken, "@azure/mcp")
    }

    func testRemovesOnlyTargetSection() {
        let updated = MCPConfigScanner.removeSection(fromTOML: sampleTOML, serverName: "azure-monitor")
        XCTAssertNotNil(updated)
        let text = updated ?? ""
        XCTAssertFalse(text.contains("azure-monitor"))
        XCTAssertTrue(text.contains("[mcp_servers.context7]"))
        XCTAssertTrue(text.contains("[notice.model_migrations]"))
        XCTAssertNil(MCPConfigScanner.removeSection(fromTOML: sampleTOML, serverName: "does-not-exist"))
    }
}
