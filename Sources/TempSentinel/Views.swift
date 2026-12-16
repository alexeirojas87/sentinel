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
            orbSection
            if model.expanded {
                DiagnosisCardView(model: model)
            }
        }
        .padding(10)
        .frame(
            width: model.expanded ? 380 : 150,
            height: model.expanded ? 620 : 190,
            alignment: .topTrailing
        )
        .background(Color.clear)
    }

    private var orbSection: some View {
        VStack(spacing: 4) {
            OrbView(
                temp: model.peakTemp,
                alarm: model.alarmActive,
                readingOK: model.readingOK,
                threshold: model.threshold
            )
            .onTapGesture { model.toggleExpanded() }
            Text(model.readingOK ? "\(Int(model.peakTemp.rounded()))°C" : "--°C")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}

struct OrbView: View {
    let temp: Double
    let alarm: Bool
    let readingOK: Bool
    let threshold: Double

    private var color: Color {
        guard readingOK else { return .gray }
        if alarm { return .red }
        if temp >= threshold - 10 { return .orange }
        return .green
    }

    var body: some View {
        // Low-frequency breathing (2 fps) instead of a 60 fps repeatForever animation,
        // so the alarm state does not itself burn CPU.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.6) / 1.6
            let breath = alarm ? 1.0 + 0.045 * (0.5 - 0.5 * cos(2 * .pi * phase)) : 1.0
            orbCore.scaleEffect(breath)
        }
        .help("Temp. máxima \(String(format: "%.1f", temp))°C · clic para abrir/cerrar")
    }

    private var orbCore: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [color.opacity(0.98), color.opacity(0.72)],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: 64
                    )
                )
                .frame(width: 96, height: 96)
                .shadow(color: color.opacity(alarm ? 0.85 : 0.45), radius: alarm ? 16 : 7)

            HStack(spacing: 20) {
                eye
                eye
            }
            .offset(y: -8)

            if alarm {
                Ellipse()
                    .fill(Color.black.opacity(0.8))
                    .frame(width: 20, height: 16)
                    .offset(y: 20)
            } else {
                Capsule()
                    .fill(Color.black.opacity(0.7))
                    .frame(width: 26, height: 4)
                    .offset(y: 20)
            }
        }
    }

    private var eye: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: alarm ? 16 : 13, height: alarm ? 16 : 13)
            Circle()
                .fill(Color.black)
                .frame(width: alarm ? 7 : 6, height: alarm ? 7 : 6)
                .offset(y: alarm ? 0 : 2)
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
