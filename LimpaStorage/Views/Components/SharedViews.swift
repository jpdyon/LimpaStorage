import SwiftUI

/// Miniatura de um item (foto, vídeo ou arquivo).
struct ThumbnailView: View {
    let item: StorageItem
    var side: CGFloat = 56

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.secondarySystemFill))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: side * 0.35))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side > 80 ? 12 : 8, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if let duration = item.durationText {
                Text(duration)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.6), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if item.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
                    .padding(4)
            }
        }
        .task(id: item.id) {
            image = await ThumbnailLoader.shared.image(for: item, side: side, scale: displayScale)
        }
    }
}

/// Linha de lista padrão para um item.
struct ItemRow: View {
    let item: StorageItem
    var detail: String? = nil
    /// nil = fora do modo de seleção.
    var isSelected: Bool? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            ThumbnailView(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.dateText) · \(item.location)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Text(item.sizeInBytes.formattedBytes)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

/// Barra de progresso da varredura.
struct ScanProgressView: View {
    @EnvironmentObject private var model: StorageViewModel

    var body: some View {
        if case .scanning(let message, let progress) = model.phase {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress)
                HStack {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancelar", role: .cancel) { model.cancelScan() }
                        .font(.footnote)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Tela vazia antes da primeira análise.
struct NeedsScanView: View {
    @EnvironmentObject private var model: StorageViewModel

    var body: some View {
        ContentUnavailableView {
            Label("Nenhuma análise ainda", systemImage: "magnifyingglass")
        } description: {
            Text("Analise suas fotos e arquivos para ver os resultados aqui.")
        } actions: {
            if model.isScanning {
                ScanProgressView().frame(maxWidth: 280)
            } else {
                Button("Analisar agora") { model.startScan() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

// MARK: - Confirmação de exclusão

struct DeleteConfirmation: ViewModifier {
    @Binding var pending: [StorageItem]?
    let onConfirm: ([StorageItem]) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Apagar itens selecionados?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { items in
            Button("Apagar \(items.count) \(items.count == 1 ? "item" : "itens")", role: .destructive) {
                onConfirm(items)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { items in
            let photos = items.filter(\.isPhotoLibrary).count
            let note = photos > 0
                ? " Fotos e vídeos vão para “Apagados recentemente” (recuperáveis por 30 dias; o espaço só é liberado ao esvaziar essa pasta)."
                : ""
            Text("Libera aproximadamente \(items.totalBytes.formattedBytes).\(note)")
        }
    }
}

extension View {
    func confirmDeletion(_ pending: Binding<[StorageItem]?>, perform: @escaping ([StorageItem]) -> Void) -> some View {
        modifier(DeleteConfirmation(pending: pending, onConfirm: perform))
    }
}

/// Barra inferior com o botão de apagar seleção.
struct SelectionDeleteBar: View {
    let count: Int
    let bytes: Int64
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label(count == 0 ? "Selecione itens" : "Apagar \(count) · \(bytes.formattedBytes)", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .disabled(count == 0)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
