import AppKit
import SentinelCore
import SwiftUI

struct PendingAction: Identifiable {
    let id = UUID()
    let action: RemediationAction
}

struct AgentRootView: View {
    @ObservedObject var model: SentinelModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            DroneView(
                state: model.droneState,
                tempText: model.readingOK ? "\(Int(model.peakTemp.rounded()))°C" : "--°C",
                fanText: model.fanStatus?.compactText,
                alarm: model.alarmActive
            )
            if model.expanded {
                if model.showDiskPanel {
                    DiskPanelView(model: model)
                } else {
                    DiagnosisCardView(model: model)
                }
            }
        }
        .padding(10)
        .frame(
            width: model.expanded ? 380 : 212,
            height: model.expanded ? 660 : 236,
            alignment: .topTrailing
        )
        .background(Color.clear)
        .onReceive(NotificationCenter.default.publisher(for: .droneTapped)) { _ in
            model.toggleExpanded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .diskAnalysisRequested)) { _ in
            model.startDiskAnalysis()
        }
    }
}

struct DiagnosisCardView: View {
    @ObservedObject var model: SentinelModel
    @State private var pending: PendingAction?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if model.findingsLoading && model.findings.isEmpty {
                ProgressView().controlSize(.small)
            } else if model.findings.isEmpty {
                Text(model.alarmActive
                     ? "Ningún proceso puntual se destaca ahora mismo."
                     : "Todo tranquilo. No hay procesos que se destaquen.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(model.findings.enumerated()), id: \.offset) { _, finding in
                            FindingRow(finding: finding, busy: model.busy) { action in
                                request(action)
                            }
                        }
                    }
                    .padding(.trailing, 4)
                }
                .frame(maxHeight: 330)
            }
            if !model.actionsLog.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.actionsLog.suffix(3).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            footer
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .alert(
            "¿Seguro?",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            presenting: pending
        ) { item in
            Button("Cancelar", role: .cancel) { pending = nil }
            Button("Sí, hacerlo", role: .destructive) {
                let action = item.action
                pending = nil
                model.perform(action)
            }
        } message: { item in
            Text(item.action.detail)
        }
    }

    private func request(_ action: RemediationAction) {
        switch action.kind {
        case .wait:
            return
        case .killProcess, .disableMCPServer:
            pending = PendingAction(action: action)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 6) {
                Text(headerTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    model.toggleExpanded()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .help("Cerrar el panel")
            }
            if let fans = model.fanStatus {
                Text(fans.detailText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel(fans.accessibilityText)
            }
        }
    }

    private var headerTitle: String {
        if model.alarmActive {
            return "🔥 \(Int(model.peakTemp.rounded()))°C — esto te está calentando"
        }
        return "🌡 \(Int(model.peakTemp.rounded()))°C — qué está usando CPU"
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("Umbral \(Int(model.threshold))°C")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button { model.adjustThreshold(-5) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
            Button { model.adjustThreshold(5) } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.borderless)
            Spacer()
            Button("Salir") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
    }
}

struct FindingRow: View {
    let finding: Finding
    let busy: Bool
    let onAction: (RemediationAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(finding.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(Int(finding.impactCPU.rounded()))%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(finding.detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !finding.originLines.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(finding.originLines.enumerated()), id: \.offset) { _, line in
                        Text("↳ \(line)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 2)
            }
            HStack(spacing: 6) {
                ForEach(Array(finding.actions.enumerated()), id: \.offset) { _, action in
                    Button(action.title) { onAction(action) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .help(action.detail)
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}
