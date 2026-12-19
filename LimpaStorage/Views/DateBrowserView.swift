import SwiftUI

/// Navegação pelos arquivos agrupados por mês ou ano.
struct DateBrowserView: View {
    @EnvironmentObject private var model: StorageViewModel

    enum Grouping: String, CaseIterable, Identifiable {
        case month = "Mês", year = "Ano"
        var id: Self { self }
    }

    enum Sorting: String, CaseIterable, Identifiable {
        case newest = "Mais recentes", oldest = "Mais antigos", largest = "Maiores"
        var id: Self { self }
    }

    struct DateSection: Identifiable {
        let start: Date
        let items: [StorageItem]
        var id: Date { start }
        var bytes: Int64 { items.totalBytes }
    }

    @State private var grouping: Grouping = .month
    @State private var sorting: Sorting = .newest
    @State private var kindFilter: ItemKind?
    @State private var olderThanMonths = 0
    @State private var searchText = ""
    @State private var isSelecting = false
    @State private var selection = Set<String>()
    @State private var pendingDeletion: [StorageItem]?

    private var filteredItems: [StorageItem] {
        let cutoff = olderThanMonths > 0
            ? Calendar.current.date(byAdding: .month, value: -olderThanMonths, to: Date())
            : nil
        return model.items.filter { item in
            if let kindFilter, item.kind != kindFilter { return false }
            if let cutoff, !(item.hasDate && item.date < cutoff) { return false }
            if !searchText.isEmpty, !item.name.localizedCaseInsensitiveContains(searchText) { return false }
            return true
        }
    }

    private var sections: [DateSection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredItems) { item -> Date in
            guard item.hasDate else { return .distantPast }
            let components = grouping == .month
                ? calendar.dateComponents([.year, .month], from: item.date)
                : calendar.dateComponents([.year], from: item.date)
            return calendar.date(from: components) ?? .distantPast
        }
        let sortItems: (StorageItem, StorageItem) -> Bool = {
            switch sorting {
            case .newest: return { $0.date > $1.date }
            case .oldest: return { $0.date < $1.date }
            case .largest: return { $0.sizeInBytes > $1.sizeInBytes }
            }
        }()
        return grouped
            .map { DateSection(start: $0.key, items: $0.value.sorted(by: sortItems)) }
            .sorted { sorting == .oldest ? $0.start < $1.start : $0.start > $1.start }
    }

    private var selectedItems: [StorageItem] {
        model.items.filter { selection.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.items.isEmpty {
                    NeedsScanView()
                } else {
                    list
                }
            }
            .navigationTitle("Por data")
            .navigationDestination(for: StorageItem.self) { ItemDetailView(item: $0) }
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if isSelecting {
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
        let sections = self.sections
        return List {
            if sections.isEmpty {
                ContentUnavailableView.search
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        row(for: item)
                    }
                } header: {
                    sectionHeader(section)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $searchText, prompt: "Buscar pelo nome")
    }

    @ViewBuilder
    private func row(for item: StorageItem) -> some View {
        if isSelecting {
            Button {
                toggle(item)
            } label: {
                ItemRow(item: item, isSelected: selection.contains(item.id))
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: item) {
                ItemRow(item: item)
            }
            .swipeActions {
                Button(role: .destructive) { pendingDeletion = [item] } label: {
                    Label("Apagar", systemImage: "trash")
                }
            }
        }
    }

    private func sectionHeader(_ section: DateSection) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(title(for: section.start)).font(.headline).foregroundStyle(.primary)
                Text("\(section.items.count) itens · \(section.bytes.formattedBytes)").font(.caption)
            }
            Spacer()
            if isSelecting {
                let ids = Set(section.items.map(\.id))
                let allSelected = ids.isSubset(of: selection)
                Button(allSelected ? "Desmarcar" : "Selecionar tudo") {
                    if allSelected { selection.subtract(ids) } else { selection.formUnion(ids) }
                }
                .font(.caption.bold())
            }
        }
        .textCase(nil)
    }

    private func title(for date: Date) -> String {
        guard date != .distantPast else { return "Sem data" }
        return grouping == .month
            ? date.formatted(.dateTime.month(.wide).year()).capitalized
            : date.formatted(.dateTime.year())
    }

    private func toggle(_ item: StorageItem) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Agrupar por", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Ordenar", selection: $sorting) {
                    ForEach(Sorting.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Tipo", selection: $kindFilter) {
                    Text("Todos os tipos").tag(ItemKind?.none)
                    ForEach(ItemKind.allCases) { Label($0.title, systemImage: $0.symbol).tag(ItemKind?.some($0)) }
                }
                Picker("Idade", selection: $olderThanMonths) {
                    Text("Qualquer data").tag(0)
                    Text("Mais de 6 meses").tag(6)
                    Text("Mais de 1 ano").tag(12)
                    Text("Mais de 2 anos").tag(24)
                    Text("Mais de 5 anos").tag(60)
                }
            } label: {
                Label("Filtros", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(isSelecting ? "OK" : "Selecionar") {
                isSelecting.toggle()
                if !isSelecting { selection.removeAll() }
            }
            .disabled(model.items.isEmpty)
        }
    }
}
