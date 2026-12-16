import CSMC
import Foundation

public struct TemperatureReading: Equatable, Sendable {
    public let peakCelsius: Double
    public let averageCelsius: Double
    public let sensorCount: Int
    public let timestamp: Date

    public init(peakCelsius: Double, averageCelsius: Double, sensorCount: Int, timestamp: Date = Date()) {
        self.peakCelsius = peakCelsius
        self.averageCelsius = averageCelsius
        self.sensorCount = sensorCount
        self.timestamp = timestamp
    }
}

/// Reads CPU/SoC temperature sensors through the AppleSMC IOKit service.
/// Works without root privileges on Apple Silicon.
public final class SMCReader {
    private var keys: [[CChar]] = []
    private let minSane = 1.0
    private let maxSane = 125.0

    public init() {
        keys = Self.discoverKeys()
    }

    public var discoveredKeyCount: Int { keys.count }

    private static func discoverKeys() -> [[CChar]] {
        let maxKeys = 512
        var buffer = [CChar](repeating: 0, count: maxKeys * 4)
        let count = Int(smc_scan_temperature_keys(&buffer, Int32(maxKeys)))
        guard count > 0 else { return [] }
        var result: [[CChar]] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            var key = [CChar](repeating: 0, count: 5)
            for offset in 0..<4 {
                key[offset] = buffer[index * 4 + offset]
            }
            result.append(key)
        }
        return result
    }

    private func read(key: [CChar]) -> Double? {
        var mutableKey = key
        var value: Double = 0
        let ok = smc_read_key_float(&mutableKey, &value)
        guard ok == 1, value >= minSane, value <= maxSane else { return nil }
        return value
    }

    /// Returns the hottest sane sensor value, plus the average across all read sensors.
    public func read() -> TemperatureReading? {
        guard !keys.isEmpty else { return nil }
        var values: [Double] = []
        values.reserveCapacity(keys.count)
        for key in keys {
            if let value = read(key: key) {
                values.append(value)
            }
        }
        guard !values.isEmpty else { return nil }
        let peak = values.max() ?? 0
        let average = values.reduce(0, +) / Double(values.count)
        return TemperatureReading(
            peakCelsius: peak,
            averageCelsius: average,
            sensorCount: values.count
        )
    }

    /// Returns every (key, celsius) pair for diagnostics / CLI dump.
    public func dumpAll() -> [(key: String, celsius: Double)] {
        keys.compactMap { key in
            guard let value = read(key: key) else { return nil }
            let name = String(bytes: key.prefix(4).map { UInt8(bitPattern: $0) }, encoding: .ascii) ?? "????"
            return (name, value)
        }
    }
}
