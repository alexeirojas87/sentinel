import AppKit
import Combine
import SentinelCore
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 212, height: 236),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: SentinelModel!
    private var panel: FloatingPanel!
    private var hosting: NSHostingView<AgentRootView>!
    private var menuBarDrone: MenuBarDrone!
    private var cancellables = Set<AnyCancellable>()
    private var notificationObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        model = SentinelModel()
        hosting = NSHostingView(rootView: AgentRootView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = true
        // SwiftUI must not resize the window behind our back: it resizes
        // anchored at the top-left, which shifts the right-aligned drone
        // sideways whenever the diagnosis card opens or closes.
        hosting.sizingOptions = []

        panel = FloatingPanel()
        panel.contentView = hosting
        placeInitially()

        panel.orderFrontRegardless()

        model.$expanded
            .receive(on: RunLoop.main)
            .sink { [weak self] expanded in self?.resize(expanded: expanded) }
            .store(in: &cancellables)

        menuBarDrone = MenuBarDrone()
        menuBarDrone.onTogglePanel = { [weak self] in self?.togglePanel() }
        menuBarDrone.onQuit = { NSApp.terminate(nil) }
        menuBarDrone.setAnimating(false)

        model.$droneState
            .receive(on: RunLoop.main)
            .sink { [weak self] state in self?.menuBarDrone.setState(state) }
            .store(in: &cancellables)

        model.$peakTemp
            .combineLatest(model.$readingOK)
            .receive(on: RunLoop.main)
            .sink { [weak self] peak, ok in self?.menuBarDrone.setTemperature(readingOK: ok, peak: peak) }
            .store(in: &cancellables)

        model.$fanStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] status in self?.menuBarDrone.setFanText(status?.compactText) }
            .store(in: &cancellables)

        let center = NotificationCenter.default
        notificationObservers.append(center.addObserver(forName: .droneDockRequested, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.dock() }
        })

        model.start()
    }

    private func placeInitially() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 212, height: 236)
        let origin = NSPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 16)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func resize(expanded: Bool) {
        let newSize = NSSize(width: expanded ? 380 : 212, height: expanded ? 660 : 236)
        let old = panel.frame
        var origin = NSPoint(x: old.maxX - newSize.width, y: old.maxY - newSize.height)
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? old
        origin.x = max(screen.minX, min(origin.x, screen.maxX - newSize.width))
        origin.y = max(screen.minY, min(origin.y, screen.maxY - newSize.height))
        panel.setFrame(NSRect(origin: origin, size: newSize), display: true, animate: false)
        hosting.frame = NSRect(origin: .zero, size: newSize)
        if ProcessInfo.processInfo.environment["SENTINEL_DEBUG"] == "1" {
            let msg = "[panel] resize expanded=\(expanded) old=\(old) new=\(panel.frame)\n"
            if let data = msg.data(using: .utf8) { FileHandle.standardError.write(data) }
        }
    }

    @MainActor
    private func togglePanel() {
        if panel.isVisible {
            dock()
        } else {
            undock()
        }
    }

    @MainActor
    private func dock() {
        panel.orderOut(nil)
        menuBarDrone.setAnimating(true)
    }

    @MainActor
    private func undock() {
        panel.orderFrontRegardless()
        menuBarDrone.setAnimating(false)
    }
}
