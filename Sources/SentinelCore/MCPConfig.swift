import Foundation

public struct MCPServerMatch: Equatable, Sendable {
    public let configPath: String
    public let serverName: String
    public let packageToken: String

    public init(configPath: String, serverName: String, packageToken: String) {
        self.configPath = configPath
        self.serverName = serverName
        self.packageToken = packageToken
    }
}

/// Finds MCP server definitions in Codex/Orca TOML configs and can remove a block safely.
public enum MCPConfigScanner {
    public static func defaultConfigPaths() -> [String] {
        let home = NSHomeDirectory()
        var paths: [String] = []
        let codex = "\(home)/.codex/config.toml"
        if FileManager.default.fileExists(atPath: codex) { paths.append(codex) }
        let orca = "\(home)/Library/Application Support/Orca"
        if let subs = try? FileManager.default.contentsOfDirectory(atPath: orca) {
            for sub in subs.sorted() where sub.hasPrefix("codex-") {
                let path = "\(orca)/\(sub)/home/config.toml"
                if FileManager.default.fileExists(atPath: path) && !paths.contains(path) {
                    paths.append(path)
                }
            }
        }
        return paths
    }

    public static func cloudPackageToken(in text: String) -> String? {
        let pattern = "@[A-Za-z0-9_.-]+/mcp"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    /// Parses every `[mcp_servers.NAME]` section and returns those that look like a package-based MCP server.
    public static func parseServers(inTOML text: String, path: String) -> [MCPServerMatch] {
        let lines = text.components(separatedBy: "\n")
        var matches: [MCPServerMatch] = []
        var index = 0
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[mcp_servers."), trimmed.hasSuffix("]") {
                let name = String(trimmed.dropFirst("[mcp_servers.".count).dropLast())
                var blockLines: [String] = []
                var cursor = index + 1
                while cursor < lines.count {
                    let t = lines[cursor].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("[") { break }
                    blockLines.append(lines[cursor])
                    cursor += 1
                }
                let block = blockLines.joined(separator: "\n")
                if let token = cloudPackageToken(in: block) {
                    matches.append(MCPServerMatch(configPath: path, serverName: name, packageToken: token))
                }
                index = cursor
            } else {
                index += 1
            }
        }
        return matches
    }

    public static func scan(configPaths: [String]? = nil) -> [MCPServerMatch] {
        let paths = configPaths ?? defaultConfigPaths()
        var result: [MCPServerMatch] = []
        for path in paths {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            result.append(contentsOf: parseServers(inTOML: text, path: path))
        }
        return result
    }

    /// Removes the `[mcp_servers.<serverName>]` section (header + body + one trailing blank line).
    /// Returns nil when the section is not present.
    public static func removeSection(fromTOML text: String, serverName: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        let header = "[mcp_servers.\(serverName)]"
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == header }) else {
            return nil
        }
        var end = start + 1
        while end < lines.count {
            let t = lines[end].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") { break }
            end += 1
        }
        var remaining = lines
        var removeEnd = end
        if removeEnd < remaining.count, remaining[removeEnd].trimmingCharacters(in: .whitespaces).isEmpty {
            removeEnd += 1
        }
        remaining.removeSubrange(start..<removeEnd)
        return remaining.joined(separator: "\n")
    }
}
