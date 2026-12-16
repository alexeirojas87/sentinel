import AppKit
import AVFoundation
import SentinelCore
import SwiftUI

/// Floating agent visual: plays the looping H.264 clip for the active state.
/// Honors Reduce Motion (static poster frame) and pauses playback when the
/// hosting window is hidden/occluded.
struct DroneView: View {
    let state: DroneState
    let tempText: String
    let alarm: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if reduceMotion {
                    posterImage
                } else {
                    DronePlayerView(state: state)
                }
            }
            .frame(width: 176, height: 176)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(stateAccent.opacity(alarm ? 0.65 : 0.25), lineWidth: 1)
            )
            .shadow(color: stateAccent.opacity(alarm ? 0.5 : 0.25), radius: alarm ? 14 : 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dron centinela: \(state.statusText), \(tempText)")
            .onTapGesture {
                NotificationCenter.default.post(name: .droneTapped, object: nil)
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

    private var stateAccent: Color {
        switch state {
        case .normal: return Color(red: 0.10, green: 0.82, blue: 1.0)
        case .carga: return Color(red: 1.0, green: 0.55, blue: 0.11)
        case .calor: return Color(red: 1.0, green: 0.13, blue: 0.24)
        }
    }

    private var posterImage: some View {
        Group {
            if let image = DroneAssets.poster(for: state) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color(red: 0.024, green: 0.035, blue: 0.064)
            }
        }
    }
}

extension Notification.Name {
    static let droneTapped = Notification.Name("TempSentinel.droneTapped")
}

enum DroneAssets {
    static func videoURL(for state: DroneState) -> URL? {
        Bundle.module.url(forResource: state.resourceName, withExtension: "mp4")
    }

    static func poster(for state: DroneState) -> NSImage? {
        guard let url = Bundle.module.url(forResource: "poster-\(state.resourceName)", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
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
            container.layer?.backgroundColor = NSColor(red: 0.024, green: 0.035, blue: 0.064, alpha: 1).cgColor

            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspectFill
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
            if Self.debugEnabled {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self, weak player, weak layer] in
                    guard let self, let player, let layer else { return }
                    let windowInfo = container.window.map { "winOccl=\($0.occlusionState.contains(.visible))" } ?? "noWindow"
                    self.log("2s later tcs=\(player.timeControlStatus.rawValue) time=\(String(format: "%.2f", player.currentTime().seconds)) rate=\(player.rate) ready=\(layer.isReadyForDisplay) layerBounds=\(layer.bounds) \(windowInfo) reduceMotion=\(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
                }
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

    override func layout() {
        super.layout()
        playerLayer?.frame = bounds
    }
}
