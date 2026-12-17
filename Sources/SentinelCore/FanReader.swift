import CSMC
import Foundation

public struct FanReading: Equatable, Sendable {
    public let index: Int
    public let rpm: Double
    public let minRPM: Double?
    public let maxRPM: Double?

    public init(index: Int, rpm: Double, minRPM: Double? = nil, maxRPM: Double? = nil) {
        self.index = index
        self.rpm = rpm
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }

    /// Percentage of the fan's max RPM, when known.
    public var percent: Double? {
        guard let maxRPM, maxRPM > 0 else { return nil }
        return min(100, max(0, rpm / maxRPM * 100))
    }
}

public struct FanStatus: Equatable, Sendable {
    public let fans: [FanReading]

    public init(fans: [FanReading]) {
        self.fans = fans
    }

    public var averageRPM: Double {
        fans.isEmpty ? 0 : fans.reduce(0) { $0 + $1.rpm } / Double(fans.count)
    }

    public var percent: Double? {
        let values = fans.compactMap(\.percent)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Compact label for the chip next to the drone: "3.0k rpm".
    public var compactText: String {
        let rpm = averageRPM
        if rpm >= 1000 {
            return String(format: "%.1fk rpm", rpm / 1000)
        }
        return String(format: "%.0f rpm", rpm)
    }

    /// Detailed label for cards: "Fans (2): 2930 + 3166 rpm · 39%".
    public var detailText: String {
        let perFan = fans.map { String(format: "%.0f", $0.rpm) }.joined(separator: " + ")
        let pct = percent.map { String(format: " · %.0f%%", $0) } ?? ""
        return "Fans (\(fans.count)): \(perFan) rpm\(pct)"
    }

    /// Accessible long description.
    public var accessibilityText: String {
        let perFan = fans.map { String(format: "%.0f", $0.rpm) }.joined(separator: " y ")
        return "Ventiladores: \(perFan) revoluciones por minuto"
    }
}

/// Reads fan speed (RPM) from AppleSMC: `FNum` count and `F{i}Ac` current speed
/// (optionally `F{i}Mn`/`F{i}Mx` limits). Works unprivileged on Apple Silicon;
/// returns nil on Macs without fans.
public enum FanReader {
    public static func read() -> FanStatus? {
        var count: UInt8 = 0
        guard smc_read_key_u8("FNum", &count) == 1, count > 0 else { return nil }
        var fans: [FanReading] = []
        for index in 0..<min(Int(count), 8) {
            var rpm: Double = 0
            guard smc_read_key_float("F\(index)Ac", &rpm) == 1, rpm >= 0, rpm < 20_000 else { continue }
            var minRPM: Double = 0
            var maxRPM: Double = 0
            let hasMin = smc_read_key_float("F\(index)Mn", &minRPM) == 1
            let hasMax = smc_read_key_float("F\(index)Mx", &maxRPM) == 1
            fans.append(FanReading(
                index: index,
                rpm: rpm,
                minRPM: hasMin ? minRPM : nil,
                maxRPM: hasMax ? maxRPM : nil
            ))
        }
        guard !fans.isEmpty else { return nil }
        return FanStatus(fans: fans)
    }
}
