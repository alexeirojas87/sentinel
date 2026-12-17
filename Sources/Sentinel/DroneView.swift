import AppKit
import AVFoundation
import SentinelCore
import SwiftUI

/// Floating agent visual: plays the looping ProRes 4444 clip (transparent
/// background) for the active state. Honors Reduce Motion (static poster
/// frame) and pauses playback when the hosting window is hidden/occluded.
struct DroneView: View {
    let state: DroneState
    let tempText: String
    let fanText: String?
    let alarm: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if reduceMotion {
                    posterImage
                } else {
                    DronePlayerView(state: state)
                }
            }
            .frame(width: 190, height: 190)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dron centinela: \(state.statusText), \(chipText)")
            .onTapGesture {
                NotificationCenter.default.post(name: .droneTapped, object: nil)
            }
            .contextMenu {
                Button("Analizar el disco…") {
                    NotificationCenter.default.post(name: .diskAnalysisRequested, object: nil)
                }
                Divider()
                Button("Ocultar en la barra de menús") {
                    NotificationCenter.default.post(name: .droneDockRequested, object: nil)
                }
                Divider()
                Button("Salir de Sentinel") {
                    NSApp.terminate(nil)
                }
            }

            Text(chipText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .foregroundStyle(chipColor)
        }
    }

    private var chipText: String {
        var parts = [tempText]
        if let fanText { parts.append(fanText) }
        parts.append(state.statusText)
        return parts.joined(separator: " · ")
    }

    private var chipColor: Color {
        switch state {
        case .normal: return .primary
        case .carga: return .orange
        case .calor: return .red
        case .analisis: return Color(red: 0.28, green: 0.85, blue: 0.62)
        }
    }

    private var posterImage: some View {
        Group {
            if let image = DroneAssets.poster(for: state) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
    }
}

extension Notification.Name {
    static let droneTapped = Notification.Name("Sentinel.droneTapped")
    static let droneDockRequested = Notification.Name("Sentinel.droneDockRequested")
    static let diskAnalysisRequested = Notification.Name("Sentinel.diskAnalysisRequested")
}

enum DroneAssets {
    static func videoURL(for state: DroneState) -> URL? {
        Bundle.module.url(forResource: state.resourceName, withExtension: "mov")
    }

    static func poster(for state: DroneState) -> NSImage? {
        guard let url = Bundle.module.url(forResource: "poster-\(state.resourceName)", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    /// 72px alpha frames (12 fps) used for the animated menu bar drone.
    static func barFrames(for state: DroneState) -> [NSImage] {
        var images: [NSImage] = []
        for index in 0..<60 {
            let name = "bar-\(state.rawValue)-\(String(format: "%02d", index))"
            guard let url = Bundle.module.url(forResource: name, withExtension: "png"),
                  let image = NSImage(contentsOf: url) else { break }
            images.append(image)
        }
        return images
    }
}

struct DronePlayerView: NSViewRepresentable {
    let state: DroneState

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        context.coordinator.attach(container: view)
        return view
    }

    func updateNSView(_ nsView: PlayerContainerView, context: Context) {
        context.coordinator.setState(state)
    }

    static func dismantleNSView(_ nsView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class Coordinator {
        private weak var container: PlayerContainerView?
        private var players: [DroneState: AVQueuePlayer] = [:]
        private var loopers: [DroneState: AVPlayerLooper] = [:]
        private var statusObservations: [DroneState: NSKeyValueObservation] = [:]
        private var observers: [NSObjectProtocol] = []

        /// State the UI wants to show.
        private var current: DroneState?
        /// State actually visible on the active layer.
        private var displayedState: DroneState?
        /// Two stacked layers: the active one on screen, the idle one hidden.
        private var activeLayer: AVPlayerLayer?
        private var idleLayer: AVPlayerLayer?
        private var pendingState: DroneState?
        private var pendingObservation: NSKeyValueObservation?
        private var switchGeneration = 0
        private var visible = true

        private static let debugEnabled = ProcessInfo.processInfo.environment["SENTINEL_DEBUG"] == "1"
        private func log(_ message: String) {
            guard Self.debugEnabled else { return }
            if let data = "[drone] \(message)\n".data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
        }

        func attach(container: PlayerContainerView) {
            self.container = container
            container.onTap = {
                NotificationCenter.default.post(name: .droneTapped, object: nil)
            }
            container.wantsLayer = true
            container.layer = CALayer()
            container.layer?.backgroundColor = NSColor.clear.cgColor

            let layerA = makePlayerLayer()
            let layerB = makePlayerLayer()
            layerB.isHidden = true
            layerB.opacity = 0
            container.playerLayers = [layerA, layerB]
            container.layer?.addSublayer(layerA)
            container.layer?.addSublayer(layerB)
            layerA.frame = container.bounds
            layerB.frame = container.bounds
            layerA.zPosition = 0
            layerB.zPosition = 0

            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setVisible(false)
            })
            observers.append(center.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setVisible(true)
            })
            observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
                guard let self, let window = note.object as? NSWindow else { return }
                guard let container = self.container, window === container.window else { return }
                self.setVisible(window.occlusionState.contains(.visible))
            })

            // Pre-create every state so switching clips never waits on loading.
            for state in [DroneState.normal, .carga, .calor] {
                _ = player(for: state)
            }
            log("attached bounds=\(container.bounds) players=\(players.count)")
        }

        private func makePlayerLayer() -> AVPlayerLayer {
            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspect
            layer.backgroundColor = NSColor.clear.cgColor
            layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            return layer
        }

        func setState(_ state: DroneState) {
            guard container != nil else { return }
            let player = player(for: state)

            if current == state {
                if visible && displayedState == state && player.timeControlStatus == .paused {
                    player.playImmediately(atRate: 1.0)
                }
                return
            }
            current = state

            // The user flipped back to the clip still visible: drop the pending swap.
            if displayedState == state {
                cancelPendingSwitch()
                log("reverted to displayed state=\(state.rawValue)")
                return
            }

            // First presentation: nothing on screen yet.
            if activeLayer == nil || displayedState == nil {
                guard let container, container.playerLayers.count == 2 else { return }
                let layer = container.playerLayers[0]
                layer.player = player
                layer.isHidden = false
                layer.opacity = 1
                activeLayer = layer
                idleLayer = container.playerLayers[1]
                displayedState = state
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                if visible { player.playImmediately(atRate: 1.0) }
                log("initial state=\(state.rawValue) tcs=\(player.timeControlStatus.rawValue)")
                return
            }

            startHandoff(to: state, player: player)
        }

        /// Swaps to the new clip without ever showing an empty layer:
        /// the new clip is prepared on the hidden idle layer (rewound to frame 0
        /// and playing) while the old clip stays on screen; as soon as the new
        /// layer reports `isReadyForDisplay`, we flip visibility in one
        /// transaction.
        private func startHandoff(to state: DroneState, player: AVQueuePlayer) {
            cancelPendingSwitch()
            guard let incoming = idleLayer, let outgoing = activeLayer else { return }

            switchGeneration += 1
            let generation = switchGeneration
            pendingState = state

            incoming.isHidden = false
            incoming.opacity = 0
            incoming.zPosition = 1
            outgoing.zPosition = 0
            incoming.player = player
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            if visible { player.playImmediately(atRate: 1.0) }

            let observation = incoming.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async {
                    self?.commitHandoff(to: state, generation: generation, reason: "readyForDisplay")
                }
            }
            pendingObservation = observation

            // Safety net if KVO never fires.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.commitHandoff(to: state, generation: generation, reason: "fallback")
            }
            log("handoff start state=\(state.rawValue) visible=\(visible)")
        }

        private func commitHandoff(to state: DroneState, generation: Int, reason: String) {
            guard generation == switchGeneration,
                  pendingState == state,
                  current == state,
                  let incoming = idleLayer,
                  let outgoing = activeLayer
            else { return }

            pendingState = nil
            pendingObservation?.invalidate()
            pendingObservation = nil

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            incoming.opacity = 1
            incoming.zPosition = 1
            outgoing.opacity = 0
            outgoing.zPosition = 0
            outgoing.isHidden = true
            CATransaction.commit()

            outgoing.player?.pause()
            outgoing.player = nil

            activeLayer = incoming
            idleLayer = outgoing
            displayedState = state
            let geo: String
            if let container, let window = container.window {
                let screenRect = window.convertToScreen(container.convert(container.bounds, to: nil))
                geo = "win=\(window.frame) containerScreen=\(screenRect)"
            } else {
                geo = "no-window"
            }
            log("handoff done state=\(state.rawValue) reason=\(reason) tcs=\(players[state]?.timeControlStatus.rawValue ?? -1) \(geo)")
        }

        private func cancelPendingSwitch() {
            switchGeneration += 1
            pendingState = nil
            pendingObservation?.invalidate()
            pendingObservation = nil
            if let idle = idleLayer {
                idle.player?.pause()
                idle.player = nil
                idle.isHidden = true
                idle.opacity = 0
            }
        }

        private func player(for state: DroneState) -> AVQueuePlayer {
            if let existing = players[state] { return existing }
            let player = AVQueuePlayer()
            player.isMuted = true
            player.actionAtItemEnd = .advance
            if let url = DroneAssets.videoURL(for: state) {
                let item = AVPlayerItem(url: url)
                let looper = AVPlayerLooper(player: player, templateItem: item)
                loopers[state] = looper
                // Warm up once the player is ready so the next switch has decoded frames.
                let observation = player.observe(\.status, options: [.new]) { [weak self] observed, _ in
                    guard observed.status == .readyToPlay else { return }
                    DispatchQueue.main.async {
                        guard let self, let existing = self.players[state], existing === observed else { return }
                        existing.preroll(atRate: 1.0) { _ in }
                    }
                }
                statusObservations[state] = observation
                log("created player for \(state.rawValue) url=\(url.lastPathComponent)")
            } else {
                log("MISSING url for \(state.rawValue)")
            }
            players[state] = player
            return player
        }

        func setVisible(_ isVisible: Bool) {
            guard visible != isVisible else { return }
            visible = isVisible
            if isVisible {
                current.flatMap { players[$0] }?.playImmediately(atRate: 1.0)
                pendingState.flatMap { players[$0] }?.playImmediately(atRate: 1.0)
            } else {
                for (_, player) in players { player.pause() }
            }
            log("setVisible(\(isVisible)) state=\(current?.rawValue ?? "none")")
        }

        func teardown() {
            switchGeneration += 1
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
            for observation in statusObservations.values { observation.invalidate() }
            statusObservations.removeAll()
            pendingObservation?.invalidate()
            pendingObservation = nil
            for (_, player) in players { player.pause() }
            loopers.removeAll()
            players.removeAll()
        }
    }
}

final class PlayerContainerView: NSView {
    var playerLayers: [AVPlayerLayer] = []
    var onTap: (() -> Void)?
    private var mouseDownScreenPoint: NSPoint?

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The video view covers the whole drone area, so it owns the mouse:
    /// a drag moves the floating panel, a click (no movement) toggles the
    /// diagnosis card. Without this the window background drag never fires
    /// because this NSView is the hit-test target.
    override func mouseDown(with event: NSEvent) {
        guard let window else {
            onTap?()
            return
        }
        mouseDownScreenPoint = window.convertPoint(toScreen: event.locationInWindow)
        window.performDrag(with: event)
        if let start = mouseDownScreenPoint {
            let end = NSEvent.mouseLocation
            if hypot(end.x - start.x, end.y - start.y) < 3.0 {
                onTap?()
            }
        }
        mouseDownScreenPoint = nil
    }

    override func layout() {
        super.layout()
        for layer in playerLayers {
            layer.frame = bounds
        }
    }
}
