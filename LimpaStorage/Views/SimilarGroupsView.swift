import SwiftUI

/// Grupos de duplicados, conteúdo semelhante e nomes semelhantes.
struct SimilarGroupsView: View {
    @EnvironmentObject private var model: StorageViewModel
    @State private var kind: SimilarityKind = .exactDuplicate
    @State private var pendingDeletion: [StorageItem]?

    private var groups: [SimilarGroup] { model.groups.filter { $0.kind == kind } }

    var body: some View {
        NavigationStack {
            Group {
                if model.items.isEmpty {
                    NeedsScanView()
                } else {
                    content
                }
            }
            .navigationTitle("Semelhantes")
            .navigationDestination(for: StorageItem.self) { ItemDetailView(item: $0) }
            .confirmDeletion($pendingDeletion) { items in
                Task { await model.delete(items) }
            }
        }
    }

    private var content: some View {
        List {
            Section {
                Picker("Tipo", selection: $kind) {
                    ForEach(SimilarityKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(kind.explanation)
            }

            if groups.isEmpty {
                ContentUnavailableView(
                    "Nada encontrado",
                    systemImage: "checkmark.seal",
                    description: Text("Nenhum grupo de \(kind.longTitle.lowercased()).")
                )
            } else {
                Section {
                    let allRemovable = uniqueRemovable(groups)
                    LabeledContent("\(groups.count) grupos", value: allRemovable.totalBytes.formattedBytes)
                    Button(role: .destructive) {
                        pendingDeletion = allRemovable
                    } label: {
                        Label("Manter o melhor de cada grupo e apagar o resto", systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("O item marcado “Manter” é escolhido por: favorito, maior resolução, maior arquivo e, por fim, o original mais antigo. Toque nas miniaturas para mudar o que será apagado.")
                }

                ForEach(groups) { group in
                    GroupCard(group: group) { items in pendingDeletion = items }
                        .id(group.id)
                }
            }
        }
    }

    private func uniqueRemovable(_ groups: [SimilarGroup]) -> [StorageItem] {
        // Nunca apaga um item que é o "Manter" de outro grupo.
        let keepers = Set(groups.map(\.keeperID))
        var seen = Set<String>()
        return groups.flatMap(\.removable).filter { !keepers.contains($0.id) && seen.insert($0.id).inserted }
    }
}

/// Cartão de um grupo, com seleção do que apagar.
private struct GroupCard: View {
    let group: SimilarGroup
    let onDelete: ([StorageItem]) -> Void

    @State private var marked: Set<String>

    init(group: SimilarGroup, onDelete: @escaping ([StorageItem]) -> Void) {
        self.group = group
        self.onDelete = onDelete
        _marked = State(initialValue: Set(group.removable.map(\.id)))
    }

    private var markedItems: [StorageItem] { group.items.filter { marked.contains($0.id) } }

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(group.items) { item in
                        tile(for: item)
                    }
                }
                .padding(.vertical, 4)
            }

            HStack {
                Button {
                    if marked.count == group.items.count { return }
                    onDelete(markedItems)
                } label: {
                    Label("Apagar \(marked.count) · \(markedItems.totalBytes.formattedBytes)", systemImage: "trash")
                }
                .disabled(marked.isEmpty || marked.count == group.items.count)
                .foregroundStyle(marked.isEmpty ? Color.secondary : Color.red)
                .buttonStyle(.borderless)
                Spacer()
                if marked.count == group.items.count {
                    Text("Mantenha pelo menos um")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        } header: {
            HStack {
                Text("\(group.items.count) itens")
                Spacer()
                if group.kind != .exactDuplicate {
                    Text("\(Int(group.score * 100))% parecidos")
                }
            }
        }
    }

    private func tile(for item: StorageItem) -> some View {
        let isMarked = marked.contains(item.id)
        return VStack(alignment: .leading, spacing: 4) {
            ThumbnailView(item: item, side: 110)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isMarked ? Color.red : (item.id == group.keeperID ? Color.green : Color.clear), lineWidth: 3)
                }
                .overlay(alignment: .topLeading) {
                    Image(systemName: isMarked ? "trash.circle.fill" : "checkmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isMarked ? Color.red : Color.green)
                        .padding(4)
                }
                .overlay(alignment: .bottomLeading) {
                    if item.id == group.keeperID {
                        Text("MANTER")
                            .font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.green, in: Capsule())
                            .foregroundStyle(.white)
                            .padding(5)
                    }
                }
                .onTapGesture {
                    if isMarked { marked.remove(item.id) } else { marked.insert(item.id) }
                }

            NavigationLink(value: item) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.caption2).lineLimit(1).truncationMode(.middle)
                    Text(item.sizeInBytes.formattedBytes).font(.caption2).foregroundStyle(.secondary)
                    Text(item.hasDate ? item.date.formatted(date: .numeric, time: .shortened) : "Sem data")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let dimensions = item.dimensionsText {
                        Text(dimensions).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .frame(width: 110)
    }
}
