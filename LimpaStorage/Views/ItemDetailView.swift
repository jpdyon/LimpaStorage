import SwiftUI

/// Detalhes de um item: informações, por que foi sugerido e com o que se parece.
struct ItemDetailView: View {
    @EnvironmentObject private var model: StorageViewModel
    @Environment(\.dismiss) private var dismiss
    let item: StorageItem

    @State private var pendingDeletion: [StorageItem]?

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    ThumbnailView(item: item, side: 260)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section("Informações") {
                LabeledContent("Nome", value: item.name)
                LabeledContent("Tipo", value: item.kind.title)
                LabeledContent("Tamanho", value: item.sizeInBytes.formattedBytes)
                if let dimensions = item.dimensionsText { LabeledContent("Resolução", value: dimensions) }
                if let duration = item.durationText { LabeledContent("Duração", value: duration) }
                if let created = item.creationDate {
                    LabeledContent("Criado", value: created.formatted(date: .long, time: .shortened))
                }
                if let modified = item.modificationDate {
                    LabeledContent("Modificado", value: modified.formatted(date: .long, time: .shortened))
                }
                if let accessed = item.lastAccessDate {
                    LabeledContent("Último acesso", value: accessed.formatted(date: .long, time: .shortened))
                }
                LabeledContent("Local", value: item.location)
                if item.isFavorite { Label("Favorito", systemImage: "heart.fill").foregroundStyle(.pink) }
                if let url = item.fileURL {
                    Text(url.path).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            if let suggestion = model.suggestion(for: item) {
                Section("Por que apagar?") {
                    ForEach(Array(zip(suggestion.reasons, suggestion.details)), id: \.0) { reason, detail in
                        Label {
                            VStack(alignment: .leading) {
                                Text(reason.title).font(.subheadline.bold())
                                Text(detail).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: reason.symbol)
                        }
                    }
                }
            }

            ForEach(model.groups(containing: item)) { group in
                Section(group.kind.longTitle) {
                    ForEach(group.items.filter { $0.id != item.id }) { other in
                        NavigationLink(value: other) {
                            ItemRow(item: other, detail: other.id == group.keeperID ? "Recomendado manter" : nil)
                        }
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    pendingDeletion = [item]
                } label: {
                    Label("Apagar este item", systemImage: "trash")
                }
                if model.suggestion(for: item) != nil {
                    Button {
                        model.ignore([item])
                    } label: {
                        Label("Não sugerir este item", systemImage: "eye.slash")
                    }
                }
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmDeletion($pendingDeletion) { items in
            Task {
                let deleted = await model.delete(items)
                if deleted > 0 { dismiss() }
            }
        }
    }
}
