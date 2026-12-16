import XCTest
@testable import SentinelCore

final class DiskAnalyzerTests: XCTestCase {
    private func makeFile(_ home: URL, _ relative: String, bytes: Int) throws {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: url)
    }

    func testAnalyzesFixtureHomeAndBuildsCleanupSuggestions() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("tempsentinel-disk-\(UUID().uuidString)")
        let home = base.appendingPathComponent("home")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        try makeFile(home, "Library/Caches/app/cache.bin", bytes: 300_000)
        try makeFile(home, "Library/Developer/Xcode/DerivedData/x/a.o", bytes: 200_000)
        try makeFile(home, "Documents/note.txt", bytes: 10_000)
        try makeFile(home, ".npm/_cacache/c.bin", bytes: 150_000)
        try makeFile(home, ".Trash/old.bin", bytes: 50_000)

        let report = try XCTUnwrap(DiskAnalyzer.analyze(homePath: home.path))
        XCTAssertGreaterThan(report.volume.totalBytes, 0)
        XCTAssertEqual(report.topEntries.first?.name, "Library")
        let names = Set(report.topEntries.map(\.name))
        XCTAssertTrue(names.contains("Documents"))
        XCTAssertTrue(names.contains(".npm"))
        XCTAssertTrue(names.contains(".Trash"))
        XCTAssertGreaterThanOrEqual(report.scannedBytes, 700_000)
        XCTAssertGreaterThan(report.fileCount, 0)

        let ids = report.cleanupSuggestions.map(\.id)
        XCTAssertTrue(ids.contains("caches"))
        XCTAssertTrue(ids.contains("xcode-deriveddata"))
        XCTAssertTrue(ids.contains("npm-cache"))
        XCTAssertTrue(ids.contains("trash"))
        XCTAssertFalse(ids.contains("pub-cache"))
        XCTAssertEqual(report.cleanupSuggestions.first?.id, "caches")
        let caches = report.cleanupSuggestions.first { $0.id == "caches" }
        XCTAssertGreaterThanOrEqual(caches?.bytes ?? 0, 280_000)
        XCTAssertEqual(caches?.safety, .safe)
        XCTAssertEqual(
            report.totalCleanableBytes,
            report.cleanupSuggestions.reduce(0) { $0 + $1.bytes }
        )
    }

    func testCleanerRemovesDestructiveTargetAndReportsMissingPath() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("tempsentinel-clean-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        try Data(repeating: 1, count: 1_000).write(to: dir.appendingPathComponent("x.bin"))
        let suggestion = CleanupSuggestion(
            id: "trash",
            title: "Papelera",
            path: dir.path,
            bytes: 1_000,
            detail: "test",
            safety: .destructive
        )
        let result = DiskCleaner.clean(suggestion)
        XCTAssertTrue(result.success)
        XCTAssertFalse(fm.fileExists(atPath: dir.path))
        XCTAssertFalse(DiskCleaner.clean(suggestion).success)
    }

    func testFormatBytes() {
        XCTAssertFalse(DiskCleaner.formatBytes(1_500_000).isEmpty)
    }

    func testAnalysisStateMetadata() {
        XCTAssertEqual(DroneState.analisis.resourceName, "analisis")
        XCTAssertFalse(DroneState.analisis.statusText.isEmpty)
    }
}
