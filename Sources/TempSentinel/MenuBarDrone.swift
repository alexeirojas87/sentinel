import AppKit
import SentinelCore

/// Animated drone docked in the macOS menu bar.
/// Left click toggles the floating drone; right click opens a small menu.
final class MenuBarDrone: NSObject {
    private let statusItem: NSStatusItem
    private var frames: [DroneState: [NSImage]] = [:]
    private var state: DroneState = .normal
    private var index = 0
    private var timer: Timer?
    private var animating = false
    private var temperatureText = "--°"

    var onTogglePanel: (() -> Void)?
    var onQuit: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        for droneState in [DroneState.normal, .carga, .calor, .analisis] {
            frames[droneState] = DroneAssets.barFrames(for: droneState)
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imageScaling = .scaleProportionallyUpOrDown
            button.imagePosition = .imageLeft
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.toolTip = "TempSentinel — clic para mostrar/ocultar el dron"
        }
        render()
    }

    /// Shows the current temperature next to the drone in the menu bar.
    func setTemperature(readingOK: Bool, peak: Double) {
        temperatureText = readingOK ? "\(Int(peak.rounded()))°" : "--°"
        render()
    }

    func setState(_ newState: DroneState) {
        guard newState != state else { return }
        state = newState
        index = 0
        render()
    }

    /// The drone animates in the bar while it is docked (floating panel hidden).
    func setAnimating(_ enabled: Bool) {
        animating = enabled
        if enabled {
            startTimer()
        } else {
            stopTimer()
            index = 0
            render()
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let interval = 1.0 / 12.0
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    @MainActor
    private func advance() {
        let list = frames[state] ?? []
        guard !list.isEmpty else { return }
        index = (index + 1) % list.count
        render()
    }

    private func render() {
        guard let button = statusItem.button else { return }
        let list = frames[state] ?? []
        if !list.isEmpty {
            let image = list[index % list.count]
            // Cropped tight to the drone and slightly taller than the bar so it reads clearly.
            let side = NSStatusBar.system.thickness + 2
            image.size = NSSize(width: side, height: side)
            button.image = image
        }
        button.title = " \(temperatureText)"
    }

    @objc private func clicked(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showMenu()
        } else {
            onTogglePanel?()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "Mostrar / ocultar dron", action: #selector(toggleFromMenu), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Salir de TempSentinel", action: #selector(quitFromMenu), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleFromMenu() {
        onTogglePanel?()
    }

    @objc private func quitFromMenu() {
        onQuit?()
    }
}
