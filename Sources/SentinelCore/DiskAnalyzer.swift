import CSMC
import Foundation

public struct DiskVolumeInfo: Equatable, Sendable {
    public let mountPath: String
    public let totalBytes: Int64
    /// Space available for new user files (APFS `f_bavail`).
    public let freeBytes: Int64
    public var usedBytes: Int64 { max(0, totalBytes - freeBytes) }

    public init(mountPath: String, totalBytes: Int64, freeBytes: Int64) {
        self.mountPath = mountPath
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
    }
}

public struct DiskEntry: Equatable, Sendable {
    public let path: String
    public let name: String
    public let bytes: Int64
    public let isDirectory: Bool

    public init(path: String, name: String, bytes: Int64, isDirectory: Bool) {
        self.path = path
        self.name = name
        self.bytes = bytes
        self.isDirectory = isDirectory
    }
}

public enum DiskSafety: String, Equatable, Sendable {
    case safe
    case caution
    case destructive

    public var label: String {
        switch self {
        case .safe: return "Seguro"
        case .caution: return "Cuidado"
        case .destructive: return "Permanente"
        }
    }
}

public struct CleanupSuggestion: Equatable, Sendable {
    public let id: String
    public let title: String
    public let path: String
    public let bytes: Int64
    public let detail: String
    public let safety: DiskSafety

    public init(id: String, title: String, path: String, bytes: Int64, detail: String, safety: DiskSafety) {
        self.id = id
        self.title = title
        self.path = path
        self.bytes = bytes
        self.detail = detail
        self.safety = safety
    }
}

public struct DiskAnalysis: Equatable, Sendable {
    public let volume: DiskVolumeInfo
    public let homePath: String
    public let topEntries: [DiskEntry]
    public let cleanupSuggestions: [CleanupSuggestion]
    public let scannedBytes: Int64
    public let fileCount: Int
    public let duration: TimeInterval
    public let finishedAt: Date

    public init(
        volume: DiskVolumeInfo,
        homePath: String,
        topEntries: [DiskEntry],
        cleanupSuggestions: [CleanupSuggestion],
        scannedBytes: Int64,
        fileCount: Int,
        duration: TimeInterval,
        finishedAt: Date = Date()
    ) {
        self.volume = volume
        self.homePath = homePath
        self.topEntries = topEntries
        self.cleanupSuggestions = cleanupSuggestions
        self.scannedBytes = scannedBytes
        self.fileCount = fileCount
        self.duration = duration
        self.finishedAt = finishedAt
    }

    public var totalCleanableBytes: Int64 {
        cleanupSuggestions.reduce(0) { $0 + $1.bytes }
    }
}

public enum DiskAnalyzer {
    public struct Rule {
        public let id: String
        public let title: String
        public let path: String
        public let detail: String
        public let safety: DiskSafety
    }

    public static func cleanupRules(homePath: String = NSHomeDirectory()) -> [Rule] {
        [
            Rule(id: "caches", title: "Cachés de aplicaciones", path: "\(homePath)/Library/Caches",
                 detail: "Cachés de apps y del sistema. Se regeneran solas; cerrá apps pesadas antes de limpiar.",
                 safety: .safe),
            Rule(id: "xcode-deriveddata", title: "Xcode DerivedData", path: "\(homePath)/Library/Developer/Xcode/DerivedData",
                 detail: "Compilaciones temporales de Xcode. Se regeneran al compilar.",
                 safety: .safe),
            Rule(id: "coresimulator", title: "Simuladores iOS (CoreSimulator)", path: "\(homePath)/Library/Developer/CoreSimulator",
                 detail: "Datos y dispositivos de simuladores. Si los borrás hay que recrearlos.",
                 safety: .caution),
            Rule(id: "ios-devicesupport", title: "Xcode iOS DeviceSupport", path: "\(homePath)/Library/Developer/Xcode/iOS DeviceSupport",
                 detail: "Símbolos de depuración de versiones viejas de iOS.",
                 safety: .safe),
            Rule(id: "iphone-backups", title: "Backups locales de iPhone/iPad", path: "\(homePath)/Library/Application Support/MobileSync/Backup",
                 detail: "Copias de seguridad locales en esta Mac. Si las borrás no vas a poder restaurar de acá.",
                 safety: .caution),
            Rule(id: "trash", title: "Papelera", path: "\(homePath)/.Trash",
                 detail: "Vaciar la papelera es permanente: no se puede deshacer.",
                 safety: .destructive),
            Rule(id: "npm-cache", title: "Caché de npm", path: "\(homePath)/.npm/_cacache",
                 detail: "Paquetes descargados por npm; se vuelven a descargar.",
                 safety: .safe),
            Rule(id: "gradle", title: "Caché de Gradle", path: "\(homePath)/.gradle/caches",
                 detail: "Dependencias y compilaciones de Gradle (Android).",
                 safety: .safe),
            Rule(id: "cargo-registry", title: "Registry de Cargo", path: "\(homePath)/.cargo/registry",
                 detail: "Crates descargados por Cargo (Rust).",
                 safety: .safe),
            Rule(id: "pub-cache", title: "Caché de pub (Flutter/Dart)", path: "\(homePath)/.pub-cache",
                 detail: "Paquetes de Dart/Flutter; se vuelven a descargar.",
                 safety: .safe),
            Rule(id: "go-mod", title: "Módulos de Go", path: "\(homePath)/go/pkg/mod",
                 detail: "Módulos descargados por Go.",
                 safety: .safe),
            Rule(id: "user-cache", title: "Caché de usuario (~/.cache)", path: "\(homePath)/.cache",
                 detail: "Cachés de herramientas de desarrollo.",
                 safety: .safe),
        ]
    }

    public static func volumeInfo(path: String) -> DiskVolumeInfo? {
        var stats = statfs()
        guard statfs(path, &stats) == 0 else { return nil }
        let blockSize = Int64(stats.f_bsize)
        let total = Int64(stats.f_blocks) * blockSize
        let free = Int64(stats.f_bavail) * blockSize
        return DiskVolumeInfo(mountPath: path, totalBytes: total, freeBytes: free)
    }

    /// Recursive allocated size of a file or directory (du semantics, no symlink
    /// following, unreadable entries skipped). Implemented in C for speed.
    public static func directorySize(atPath path: String) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
        if isDir.boolValue {
            return Int64(cscan_path_alloc(path, nil, nil))
        }
        return Int64(cscan_path_alloc(path, nil, nil))
    }

    /// Parallel scan of the home folder: size of each top-level entry and of the
    /// curated cleanup-rule roots, plus the biggest folders. Runs on the calling
    /// thread (blocks until done): call from a background task.
    public static func analyze(
        homePath: String = NSHomeDirectory(),
        progress: ((String) -> Void)? = nil
    ) -> DiskAnalysis? {
        let started = Date()
        guard let volume = volumeInfo(path: homePath) else { return nil }
        let home = homePath.hasSuffix("/") ? String(homePath.dropLast()) : homePath
        let rules = cleanupRules(homePath: home)

        let junk: Set<String> = [".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems", "Network Trash Folder"]
        let children = ((try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [])
            .filter { !junk.contains($0) }
            .sorted()

        var topSizes = [Int64](repeating: 0, count: children.count)
        var files = [UInt64](repeating: 0, count: children.count)
        let lock = NSLock()
        var lastProgress = Date.distantPast

        DispatchQueue.concurrentPerform(iterations: children.count) { index in
            let path = "\(home)/\(children[index])"
            var fileCount: UInt64 = 0
            let bytes = cscan_path_alloc(path, &fileCount, nil)
            topSizes[index] = Int64(bytes)
            files[index] = fileCount
            lock.lock()
            if let progress, Date().timeIntervalSince(lastProgress) > 0.25 {
                lastProgress = Date()
                progress("Analizando \(children[index])…")
            }
            lock.unlock()
        }

        var ruleSizes = [Int64](repeating: 0, count: rules.count)
        DispatchQueue.concurrentPerform(iterations: rules.count) { index in
            let path = rules[index].path
            guard FileManager.default.fileExists(atPath: path) else { return }
            ruleSizes[index] = Int64(cscan_path_alloc(path, nil, nil))
        }

        progress?("Calculando resultados…")

        var topEntries: [DiskEntry] = zip(children, topSizes).map { name, bytes in
            DiskEntry(path: "\(home)/\(name)", name: name, bytes: bytes, isDirectory: true)
        }
        topEntries.sort { $0.bytes > $1.bytes }

        let suggestions: [CleanupSuggestion] = zip(rules, ruleSizes).compactMap { rule, bytes in
            guard bytes > 0 else { return nil }
            return CleanupSuggestion(
                id: rule.id,
                title: rule.title,
                path: rule.path,
                bytes: bytes,
                detail: rule.detail,
                safety: rule.safety
            )
        }.sorted { $0.bytes > $1.bytes }

        let totalFiles = files.reduce(0) { $0 + Int($1) }
        let totalBytes = topSizes.reduce(0, +)

        return DiskAnalysis(
            volume: volume,
            homePath: home,
            topEntries: topEntries,
            cleanupSuggestions: suggestions,
            scannedBytes: totalBytes,
            fileCount: totalFiles,
            duration: Date().timeIntervalSince(started)
        )
    }
}

public enum DiskCleaner {
    /// Cleans a suggestion: moves children to the Trash (recoverable). The only exception is
    /// the Trash itself, which is emptied permanently (marked `.destructive`).
    public static func clean(_ suggestion: CleanupSuggestion) -> FixResult {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: suggestion.path)
        guard fm.fileExists(atPath: suggestion.path) else {
            return FixResult(success: false, message: "\(suggestion.title): ya no existe en \(suggestion.path).")
        }
        if suggestion.safety == .destructive {
            do {
                try fm.removeItem(at: url)
                return FixResult(success: true, message: "\(suggestion.title) vaciada: \(formatBytes(suggestion.bytes)) liberados.")
            } catch {
                return FixResult(success: false, message: "No pude vaciar \(suggestion.title): \(error.localizedDescription)")
            }
        }
        var isDir: ObjCBool = false
        fm.fileExists(atPath: suggestion.path, isDirectory: &isDir)
        var moved = 0
        var failed = 0
        var freed: Int64 = 0
        if isDir.boolValue {
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            for child in children {
                let childSize = DiskAnalyzer.directorySize(atPath: child.path)
                do {
                    try fm.trashItem(at: child, resultingItemURL: nil)
                    moved += 1
                    freed += childSize
                } catch {
                    failed += 1
                }
            }
        } else {
            do {
                let size = DiskAnalyzer.directorySize(atPath: suggestion.path)
                try fm.trashItem(at: url, resultingItemURL: nil)
                moved += 1
                freed += size
            } catch {
                failed += 1
            }
        }
        if moved == 0 && failed > 0 {
            return FixResult(success: false, message: "No pude limpiar \(suggestion.title) (permisos denegados o en uso).")
        }
        let suffix = failed > 0 ? " · \(failed) sin permiso" : ""
        return FixResult(success: true, message: "\(suggestion.title): \(moved) elemento(s) a la papelera, \(formatBytes(freed))\(suffix).")
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return formatter.string(fromByteCount: bytes)
    }
}
