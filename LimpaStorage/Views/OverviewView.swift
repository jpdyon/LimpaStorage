import Charts
import Photos
import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var model: StorageViewModel
    @Environment(\.openURL) private var openURL

    private struct KindUsage: Identifiable {
        let kind: ItemKind
        let bytes: Int64
        let count: Int
        var id: String { kind.id }
    }

    private var usage: [KindUsage] {
        ItemKind.allCases
            .map { KindUsage(kind: $0, bytes: model.bytes(for: $0), count: model.count(for: $0)) }
            .filter { $0.count > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    var body: some View {
        NavigationStack {
            List {
                deviceSection
                scanSection
                permissionSection

                if !model.items.isEmpty {
                    reclaimSection
                    usageSection
                }
            }
            .navigationTitle("Armazenamento")
            .refreshable { await model.scan() }
        }
    }

    // MARK: Seções

    @ViewBuilder
    private var deviceSection: some View {
        if let info = model.deviceStorage {
            Section("iPhone") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(info.used.formattedBytes).font(.title2.bold())
                        Text("de \(info.total.formattedBytes) usados").foregroundStyle(.secondary)
                    }
                    Gauge(value: info.usedFraction) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(info.usedFraction > 0.9 ? Color.red : info.usedFraction > 0.75 ? Color.orange : Color.accentColor)
                    Text("\(info.available.formattedBytes) livres")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var scanSection: some View {
        Section {
            if model.isScanning {
                ScanProgressView()
            } else {
                Button {
                    model.startScan()
                } label: {
                    Label(model.items.isEmpty ? "Analisar fotos e arquivos" : "Analisar novamente",
                          systemImage: "arrow.clockwise")
                }
            }
        } footer: {
            if let date = model.lastScan {
                Text("Última análise: \(date.formatted(date: .abbreviated, time: .shortened)) · \(model.items.count) itens · \(model.scannedBytes.formattedBytes)")
            } else {
                Text("A análise acontece só no aparelho. Nada é enviado para a internet.")
            }
        }
    }

    @ViewBuilder
    private var permissionSection: some View {
        switch model.photoAuthorization {
        case .denied, .restricted:
            Section {
                Label("Sem acesso às fotos", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Button("Abrir Ajustes do iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } footer: {
                Text("Permita o acesso em Ajustes › Limpa Storage › Fotos para analisar fotos e vídeos.")
            }
        case .limited:
            Section {
                Label("Acesso limitado às fotos", systemImage: "photo.badge.exclamationmark")
            } footer: {
                Text("Só as fotos que você escolheu serão analisadas. Para analisar todas, permita “Acesso Total” nos Ajustes.")
            }
        case .notDetermined:
            Section {
                Button("Permitir acesso às fotos") { Task { await model.requestPhotoAccess() } }
            }
        default:
            EmptyView()
        }
    }

    private var reclaimSection: some View {
        Section("Espaço que pode ser liberado") {
            HStack {
                VStack(alignment: .leading) {
                    Text(model.reclaimableBytes.formattedBytes).font(.title.bold()).foregroundStyle(.green)
                    Text("em \(model.suggestions.count) sugestões").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(.green.opacity(0.7))
            }
            ForEach(SimilarityKind.allCases) { kind in
                let count = model.groups.filter { $0.kind == kind }.count
                LabeledContent {
                    Text(model.reclaimableBytes(for: kind).formattedBytes)
                } label: {
                    Label("\(kind.longTitle) (\(count) grupos)", systemImage: kind.symbol)
                }
            }
        }
    }

    private var usageSection: some View {
        Section("O que foi analisado") {
            Chart(usage) { entry in
                BarMark(
                    x: .value("Tamanho (MB)", Double(entry.bytes) / 1_000_000),
                    y: .value("Tipo", entry.kind.title)
                )
                .foregroundStyle(by: .value("Tipo", entry.kind.title))
                .annotation(position: .trailing) {
                    Text(entry.bytes.formattedBytes).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .chartLegend(.hidden)
            .chartXAxis(.hidden)
            .frame(height: CGFloat(max(usage.count, 1)) * 36)
            .padding(.vertical, 6)

            ForEach(usage) { entry in
                LabeledContent {
                    Text(entry.bytes.formattedBytes)
                } label: {
                    Label("\(entry.kind.title) (\(entry.count))", systemImage: entry.kind.symbol)
                }
            }
        }
    }
}
