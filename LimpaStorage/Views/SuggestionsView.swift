import SwiftUI

/// Lista de itens sugeridos para exclusão, com os motivos.
struct SuggestionsView: View {
    @EnvironmentObject private var model: StorageViewModel

    @State private var reasonFilter: SuggestionReason?
    @State private var selection = Set<String>()
    @State private var pendingDeletion: [StorageItem]?
    @State private var detailItem: StorageItem?

    private var filtered: [Suggestion] {
        guard let reasonFilter else { return model.suggestions }
        return model.suggestions.filter { $0.reasons.contains(reasonFilter) }
    }

    private var selectedItems: [StorageItem] {
        model.suggestions.filter { selection.contains($0.id) }.map(\.item)
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.items.isEmpty {
                    NeedsScanView()
                } else if model.suggestions.isEmpty {
                    ContentUnavailableView(
                        "Tudo limpo!",
                        systemImage: "checkmark.seal.fill",
                        description: Text("Nenhuma sugestão de exclusão com as regras atuais.")
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Sugestões")
            .navigationDestination(for: StorageItem.self) { ItemDetailView(item: $0) }
            .navigationDestination(item: $detailItem) { ItemDetailView(item: $0) }
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if !model.suggestions.isEmpty {
                    SelectionDeleteBar(count: selection.count, bytes: selectedItems.totalBytes) {
                        pendingDeletion = selectedItems
                    }
                }
            }
            .confirmDeletion($pendingDeletion) { items in
                Task {
                    await model.delete(items)
                    selection.subtract(items.map(\.id))
                }
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip(nil, count: model.suggestions.count)
                        ForEach(SuggestionReason.allCases) { reason in
                            let count = model.suggestions.filter { $0.reasons.contains(reason) }.count
                            if count > 0 { chip(reason, count: count) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))

                LabeledContent("\(filtered.count) itens", value: filtered.map(\.item).totalBytes.formattedBytes)
                    .font(.subheadline)
            } footer: {
                Text("Toque para marcar. Deslize para apagar ou ignorar um item. Favoritos nunca são sugeridos (ajustável).")
            }

            Section {
                ForEach(filtered) { suggestion in
                    Button {
                        toggle(suggestion.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ItemRow(item: suggestion.item,
                                    detail: suggestion.details.first,
                                    isSelected: selection.contains(suggestion.id))
                            reasonBadges(suggestion)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { pendingDeletion = [suggestion.item] } label: {
                            Label("Apagar", systemImage: "trash")
                        }
                        Button { model.ignore([suggestion.item]) } label: {
                            Label("Ignorar", systemImage: "eye.slash")
                        }
                        .tint(.gray)
                    }
                    .swipeActions(edge: .leading) {
                        Button { detailItem = suggestion.item } label: {
                            Label("Detalhes", systemImage: "info.circle")
                        }
                        .tint(.blue)
                    }
                }
            }
        }
    }

    private func chip(_ reason: SuggestionReason?, count: Int) -> some View {
        let isActive = reasonFilter == reason
        return Button {
            reasonFilter = reason
        } label: {
            Label("\(reason?.title ?? "Todas") \(count)", systemImage: reason?.symbol ?? "tray.full")
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isActive ? Color.accentColor : Color(.secondarySystemFill), in: Capsule())
                .foregroundStyle(isActive ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func reasonBadges(_ suggestion: Suggestion) -> some View {
        HStack(spacing: 6) {
            ForEach(suggestion.reasons) { reason in
                Label(reason.title, systemImage: reason.symbol)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
        }
        .padding(.leading, 34)
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Selecionar todos os visíveis") { selection.formUnion(filtered.map(\.id)) }
                Button("Selecionar só duplicados") {
                    selection.formUnion(model.suggestions.filter { $0.reasons.contains(.duplicate) }.map(\.id))
                }
                Button("Limpar seleção") { selection.removeAll() }
                Divider()
                Button("Ignorar selecionados") {
                    model.ignore(selectedItems)
                    selection.removeAll()
                }
                .disabled(selection.isEmpty)
            } label: {
                Label("Selecionar", systemImage: "checklist")
            }
        }
    }
}
