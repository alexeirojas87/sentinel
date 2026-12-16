import AppKit
import SentinelCore
import SwiftUI

struct PendingCleanup: Identifiable {
    let id = UUID()
    let suggestion: CleanupSuggestion
}

struct DiskPanelView: View {
    @ObservedObject var model: SentinelModel
    @State private var pending: PendingCleanup?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if model.diskScanning {
                scanningView
            } else if let report = model.diskReport {
                reportView(report)
            } else {
                Text("Sin resultados todavía.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            logSection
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
            "¿Limpiar?",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            presenting: pending
        ) { item in
            Button("Cancelar", role: .cancel) { pending = nil }
            Button("Sí, limpiar", role: .destructive) {
                let suggestion = item.suggestion
                pending = nil
                model.cleanDisk(suggestion)
            }
        } message: { item in
            Text("\(item.suggestion.title) — \(DiskCleaner.formatBytes(item.suggestion.bytes))\n\(item.suggestion.detail)")
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("💾 Análisis del disco")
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

    private var scanningView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Analizando el disco…")
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(model.diskProgress.isEmpty ? "Preparando análisis…" : model.diskProgress)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
            Text("El dron con espejuelos se queda hasta que termine el análisis.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private func reportView(_ report: DiskAnalysis) -> some View {
        let volume = report.volume
        let fraction = volume.totalBytes > 0
            ? min(1, max(0, Double(volume.usedBytes) / Double(volume.totalBytes)))
            : 0
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.12))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(fraction > 0.9 ? Color.red : fraction > 0.75 ? Color.orange : Color.accentColor)
                            .frame(width: max(2, geo.size.width * fraction))
                    }
                }
                .frame(height: 8)
                HStack {
                    Text("Usado \(DiskCleaner.formatBytes(volume.usedBytes)) de \(DiskCleaner.formatBytes(volume.totalBytes))")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    Text("Libre \(DiskCleaner.formatBytes(volume.freeBytes))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text("Escaneado \(DiskCleaner.formatBytes(report.scannedBytes)) en \(report.fileCount.formatted()) archivos · \(String(format: "%.0f", report.duration))s")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("Carpetas más grandes en tu carpeta personal")
                    ForEach(Array(report.topEntries.prefix(10).enumerated()), id: \.offset) { _, entry in
                        HStack(spacing: 6) {
                            Text(entry.name)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(DiskCleaner.formatBytes(entry.bytes))
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Button("Mostrar") { reveal(entry.path) }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                        }
                    }

                    if !report.cleanupSuggestions.isEmpty {
                        Divider()
                        sectionTitle("Limpieza sugerida · \(DiskCleaner.formatBytes(report.totalCleanableBytes))")
                        ForEach(Array(report.cleanupSuggestions.enumerated()), id: \.offset) { _, suggestion in
                            cleanupRow(suggestion)
                        }
                    }
                }
                .padding(.trailing, 4)
            }
            .frame(maxHeight: 250)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func cleanupRow(_ suggestion: CleanupSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(suggestion.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(DiskCleaner.formatBytes(suggestion.bytes))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                Text(suggestion.safety.label)
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(safetyColor(suggestion.safety).opacity(0.18), in: Capsule())
                    .foregroundStyle(safetyColor(suggestion.safety))
            }
            Text(suggestion.detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(suggestion.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 6) {
                Button("Mostrar") { reveal(suggestion.path) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Button("Limpiar…") { pending = PendingCleanup(suggestion: suggestion) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(model.busy)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private func safetyColor(_ safety: DiskSafety) -> Color {
        switch safety {
        case .safe: return .green
        case .caution: return .orange
        case .destructive: return .red
        }
    }

    @ViewBuilder
    private var logSection: some View {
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
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("Reanalizar") { model.startDiskAnalysis() }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .disabled(model.diskScanning)
            Spacer()
            Button("Volver") { model.closeDiskPanel() }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            Button("Salir") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
    }

    private func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
