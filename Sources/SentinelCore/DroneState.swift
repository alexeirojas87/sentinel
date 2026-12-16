import Foundation

public enum DroneState: String, Equatable, Sendable {
    case normal
    case carga
    case calor
    case analisis

    public var resourceName: String {
        switch self {
        case .normal: return "normal"
        case .carga: return "carga"
        case .calor: return "calor"
        case .analisis: return "analisis"
        }
    }

    /// Short, accessible status text (Spanish) for the floating agent.
    public var statusText: String {
        switch self {
        case .normal: return "En calma"
        case .carga: return "Carga elevada"
        case .calor: return "Alerta de calor"
        case .analisis: return "Analizando disco"
        }
    }
}

/// Chooses the drone state from the thermal alarm (highest priority) and
/// sustained CPU load (second priority), with hysteresis so brief spikes never
/// make the visual flip-flop.
public struct DroneStateMachine: Equatable, Sendable {
    public var highLoadThreshold: Double
    public var lowLoadThreshold: Double
    public var highSamplesRequired: Int
    public var lowSamplesRequired: Int

    private var highStreak = 0
    private var lowStreak = 0
    public private(set) var loadElevated = false

    public init(
        highLoadThreshold: Double = 50,
        lowLoadThreshold: Double = 25,
        highSamplesRequired: Int = 3,
        lowSamplesRequired: Int = 3
    ) {
        self.highLoadThreshold = highLoadThreshold
        self.lowLoadThreshold = lowLoadThreshold
        self.highSamplesRequired = highSamplesRequired
        self.lowSamplesRequired = lowSamplesRequired
    }

    /// Feed one CPU load sample (highest single-process CPU%, sampled every 2s).
    public mutating func update(loadCPU: Double) {
        if loadCPU >= highLoadThreshold {
            highStreak += 1
            lowStreak = 0
            if highStreak >= highSamplesRequired {
                loadElevated = true
            }
        } else if loadCPU <= lowLoadThreshold {
            lowStreak += 1
            highStreak = 0
            if lowStreak >= lowSamplesRequired {
                loadElevated = false
            }
        } else {
            // Hysteresis band: keep current state, discard partial streaks.
            highStreak = 0
            lowStreak = 0
        }
    }

    public func state(alarmActive: Bool) -> DroneState {
        if alarmActive { return .calor }
        return loadElevated ? .carga : .normal
    }
}
