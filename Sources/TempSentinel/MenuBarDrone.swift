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

    var onTogglePanel: (() -> Void)?
    var onQuit: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        for droneState in [DroneState.normal, .carga, .calor] {
            frames[droneState] = DroneAssets.barFrames(for: droneState)
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imageScaling = .scaleProportionallyUpOrDown
            button.imagePosition = .imageOnly
            button.toolTip = "TempSentinel — clic para mostrar/ocultar el dron"
        }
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
        let list = frames[state] ?? []
        guard !list.isEmpty, let button = statusItem.button else { return }
        let image = list[index % list.count]
        image.size = NSSize(width: 22, height: 22)
        button.image = image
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
