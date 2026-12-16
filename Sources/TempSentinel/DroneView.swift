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

    /// 44px alpha frames (12 fps) used for the animated menu bar drone.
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
        private var current: DroneState = .normal
        private var visible = true
        private var observers: [NSObjectProtocol] = []

        private static let debugEnabled = ProcessInfo.processInfo.environment["TEMPSENTINEL_DEBUG"] == "1"
        private func log(_ message: String) {
            guard Self.debugEnabled else { return }
            if let data = "[drone] \(message)\n".data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
        }

        func attach(container: PlayerContainerView) {
            self.container = container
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
            log("attached layer bounds=\(container.bounds)")
        }

        func setState(_ state: DroneState) {
            current = state
            guard let container, let layer = container.playerLayer else {
                log("setState(\(state.rawValue)) but no container/layer yet")
                return
            }
            let player = player(for: state)
            if layer.player !== player {
                layer.player?.pause()
                layer.player = player
                player.seek(to: .zero)
                if visible { player.play() } else { player.pause() }
            } else if visible && player.timeControlStatus != .playing {
                player.play()
            }
            container.needsLayout = true
            let item = player.currentItem
            log("setState(\(state.rawValue)) visible=\(visible) tcs=\(player.timeControlStatus.rawValue) itemStatus=\(item?.status.rawValue ?? -1) error=\(String(describing: item?.error)) bounds=\(container.bounds)")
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
            let player = players[current]
            if isVisible {
                player?.play()
            } else {
                player?.pause()
            }
            log("setVisible(\(isVisible)) state=\(current.rawValue)")
        }

        func teardown() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
            for (_, player) in players { player.pause() }
            loopers.removeAll()
            players.removeAll()
        }
    }
}

final class PlayerContainerView: NSView {
    var playerLayer: AVPlayerLayer?

    override var isOpaque: Bool { false }

    override func layout() {
        super.layout()
        playerLayer?.frame = bounds
    }
}
