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
            contentRect: NSRect(x: 0, y: 0, width: 150, height: 190),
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
    private var statusItem: NSStatusItem!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        model = SentinelModel()
        hosting = NSHostingView(rootView: AgentRootView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = true

        panel = FloatingPanel()
        panel.contentView = hosting
        placeInitially()

        panel.orderFrontRegardless()

        model.$expanded
            .receive(on: RunLoop.main)
            .sink { [weak self] expanded in self?.resize(expanded: expanded) }
            .store(in: &cancellables)

        setupStatusItem()
        model.start()
    }

    private func placeInitially() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 150, height: 190)
        let origin = NSPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 16)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func resize(expanded: Bool) {
        let newSize = NSSize(width: expanded ? 380 : 150, height: expanded ? 620 : 190)
        let old = panel.frame
        var origin = NSPoint(x: old.maxX - newSize.width, y: old.maxY - newSize.height)
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? old
        origin.x = max(screen.minX, min(origin.x, screen.maxX - newSize.width))
        origin.y = max(screen.minY, min(origin.y, screen.maxY - newSize.height))
        panel.setFrame(NSRect(origin: origin, size: newSize), display: true, animate: false)
        hosting.frame = NSRect(origin: .zero, size: newSize)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.title = "🌡"
        }
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "Mostrar / ocultar agente", action: #selector(togglePanel), keyEquivalent: "t")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Salir de TempSentinel", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
