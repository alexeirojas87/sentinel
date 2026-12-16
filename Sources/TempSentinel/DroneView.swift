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
            .accessibilityLabel("Dron centinela: \(state.statusText), \(tempText)")
            .onTapGesture {
                NotificationCenter.default.post(name: .droneTapped, object: nil)
            }
            .contextMenu {
                Button("Ocultar en la barra de menús") {
                    NotificationCenter.default.post(name: .droneDockRequested, object: nil)
                }
                Divider()
                Button("Salir de TempSentinel") {
                    NSApp.terminate(nil)
                }
            }

            Text("\(tempText) · \(state.statusText)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .foregroundStyle(alarm ? Color.red : Color.primary)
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
    static let droneTapped = Notification.Name("TempSentinel.droneTapped")
    static let droneDockRequested = Notification.Name("TempSentinel.droneDockRequested")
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
        private var current: DroneState?
        private var visible = true
        private var observers: [NSObjectProtocol] = []
        private var statusObservations: [DroneState: NSKeyValueObservation] = [:]
        private var switchGeneration = 0

        private static let debugEnabled = ProcessInfo.processInfo.environment["TEMPSENTINEL_DEBUG"] == "1"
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

            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspect
            layer.backgroundColor = NSColor.clear.cgColor
            layer.frame = container.bounds
            layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            container.playerLayer = layer
            container.layer?.addSublayer(layer)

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
            // Each player pre-rolls itself once its status becomes readyToPlay.
            for state in [DroneState.normal, .carga, .calor] {
                _ = player(for: state)
            }
            log("attached layer bounds=\(container.bounds) players=\(players.count)")
        }

        func setState(_ state: DroneState) {
            guard let container, let layer = container.playerLayer else {
                log("setState(\(state.rawValue)) but no container/layer yet")
                return
            }
            let player = player(for: state)

            // Same state: never restart, just make sure it plays if it should.
            if current == state {
                if visible && player.timeControlStatus == .paused {
                    player.playImmediately(atRate: 1.0)
                }
                return
            }

            let previous = current
            current = state
            switchGeneration += 1
            let generation = switchGeneration

            // Always restart from frame 0 so the drone starts from the same
            // pose/position every time a state becomes active.
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)

            // First presentation: nothing is on screen yet, assign directly.
            if previous == nil || layer.player == nil {
                layer.player = player
                container.needsLayout = true
                if visible { player.playImmediately(atRate: 1.0) }
                log("initial state=\(state.rawValue) tcs=\(player.timeControlStatus.rawValue)")
                return
            }

            let oldPlayer = players[previous!]

            // Keep the old clip on screen while the new one pre-rolls, so there
            // is never a blank frame; swap as soon as the new player is ready.
            if player.status == .readyToPlay {
                player.preroll(atRate: 1.0) { [weak self, weak layer] finished in
                    DispatchQueue.main.async {
                        self?.commitSwitch(
                            to: state,
                            player: player,
                            oldPlayer: oldPlayer,
                            layer: layer,
                            generation: generation,
                            finished: finished
                        )
                    }
                }
                // Safety net: never leave the old state on screen if preroll hangs.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, weak layer] in
                    self?.commitSwitch(
                        to: state,
                        player: player,
                        oldPlayer: oldPlayer,
                        layer: layer,
                        generation: generation,
                        finished: false
                    )
                }
            } else {
                // Not ready yet: swap immediately and let AVPlayer start when it can.
                commitSwitch(
                    to: state,
                    player: player,
                    oldPlayer: oldPlayer,
                    layer: layer,
                    generation: generation,
                    finished: false
                )
            }
            log("switch requested state=\(state.rawValue) visible=\(visible)")
        }

        private func commitSwitch(
            to state: DroneState,
            player: AVQueuePlayer,
            oldPlayer: AVQueuePlayer?,
            layer: AVPlayerLayer?,
            generation: Int,
            finished: Bool
        ) {
            guard let layer, generation == switchGeneration, current == state, layer.player !== player else { return }
            oldPlayer?.pause()
            layer.player = player
            if visible {
                if finished {
                    player.playImmediately(atRate: 1.0)
                } else {
                    player.play()
                }
            }
            log("switched state=\(state.rawValue) prerolt=\(finished) tcs=\(player.timeControlStatus.rawValue)")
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
            let player = current.flatMap { players[$0] }
            if isVisible {
                player?.playImmediately(atRate: 1.0)
            } else {
                player?.pause()
            }
            log("setVisible(\(isVisible)) state=\(current?.rawValue ?? "none")")
        }

        func teardown() {
            switchGeneration += 1
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
            for observation in statusObservations.values { observation.invalidate() }
            statusObservations.removeAll()
            for (_, player) in players { player.pause() }
            loopers.removeAll()
            players.removeAll()
        }
    }
}

final class PlayerContainerView: NSView {
    var playerLayer: AVPlayerLayer?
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
        playerLayer?.frame = bounds
    }
}
