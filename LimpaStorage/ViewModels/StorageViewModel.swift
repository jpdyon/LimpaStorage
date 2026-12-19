import Foundation
import Photos
import SwiftUI

@MainActor
final class StorageViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning(message: String, progress: Double)
        case finished(Date)
    }

    @Published private(set) var items: [StorageItem] = []
    @Published private(set) var groups: [SimilarGroup] = []
    @Published private(set) var suggestions: [Suggestion] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var photoAuthorization: PHAuthorizationStatus
    @Published private(set) var folders: [URL] = []
    @Published private(set) var deviceStorage: DeviceStorage.Info? = nil
    @Published private(set) var ignoredIDs: Set<String>
    @Published var settings: ScanSettings {
        didSet { settings.save() }
    }
    @Published var errorMessage: String? = nil

    private var fingerprints: [String: ContentFingerprint] = [:]
    private var scanTask: Task<Void, Never>?
    private let photos = PhotoLibraryService.shared
    private let files = FileSystemService.shared
    private static let ignoredKey = "IgnoredSuggestions.v1"

    init() {
        settings = ScanSettings.load()
        photoAuthorization = PhotoLibraryService.shared.authorizationStatus
        ignoredIDs = Set(UserDefaults.standard.stringArray(forKey: Self.ignoredKey) ?? [])
        folders = FileSystemService.shared.restoreFolders()
        deviceStorage = DeviceStorage.current()
    }

    // MARK: Estado derivado

    var isScanning: Bool {
        if case .scanning = phase { return true }
        return false
    }

    var lastScan: Date? {
        if case .finished(let date) = phase { return date }
        return nil
    }

    var scannedBytes: Int64 { items.totalBytes }
    var reclaimableBytes: Int64 { suggestions.reduce(0) { $0 + $1.item.sizeInBytes } }

    func reclaimableBytes(for kind: SimilarityKind) -> Int64 {
        // Um item pode estar em mais de um grupo: conta só uma vez.
        var seen = Set<String>()
        var total: Int64 = 0
        for group in groups where group.kind == kind {
            for item in group.removable where seen.insert(item.id).inserted { total += item.sizeInBytes }
        }
        return total
    }

    func bytes(for kind: ItemKind) -> Int64 {
        items.lazy.filter { $0.kind == kind }.reduce(0) { $0 + $1.sizeInBytes }
    }

    func count(for kind: ItemKind) -> Int {
        items.lazy.filter { $0.kind == kind }.count
    }

    func groups(containing item: StorageItem) -> [SimilarGroup] {
        groups.filter { group in group.items.contains { $0.id == item.id } }
    }

    func suggestion(for item: StorageItem) -> Suggestion? {
        suggestions.first { $0.id == item.id }
    }

    // MARK: Permissões e pastas

    func requestPhotoAccess() async {
        photoAuthorization = await photos.requestAuthorization()
    }

    func addFolder(_ url: URL) {
        do {
            try files.addFolder(url)
            folders = files.folders
        } catch {
            errorMessage = "Não foi possível adicionar a pasta: \(error.localizedDescription)"
        }
    }

    func removeFolder(_ url: URL) {
        files.removeFolder(url)
        folders = files.folders
    }

    // MARK: Varredura

    func startScan() {
        guard !isScanning else { return }
        scanTask = Task { await scan() }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        phase = items.isEmpty ? .idle : .finished(Date())
    }

    func scan() async {
        guard !isScanning else { return }
        phase = .scanning(message: "Preparando…", progress: 0)

        if settings.includePhotoLibrary && photoAuthorization == .notDetermined {
            await requestPhotoAccess()
        }

        let settings = self.settings
        let readPhotos = settings.includePhotoLibrary && photos.canRead
        let roots = settings.includeFiles ? [files.documentsDirectory] + folders : []
        let photosService = photos
        let filesService = files

        let report: @Sendable (String, Double) -> Void = { [weak self] message, value in
            Task { @MainActor [weak self] in
                guard let self, self.isScanning else { return }
                self.phase = .scanning(message: message, progress: min(max(value, 0), 1))
            }
        }

        let worker = Task.detached(priority: .userInitiated) { () -> ([StorageItem], [String: ContentFingerprint]) in
            var all: [StorageItem] = []
            if readPhotos {
                report("Lendo a Fototeca…", 0.02)
                all += photosService.fetchItems { report("Lendo a Fototeca…", 0.02 + $0 * 0.08) }
            }
            if !roots.isEmpty {
                report("Lendo arquivos…", 0.1)
                all += filesService.scanFiles(in: roots) { report("Lendo arquivos (\($0))…", 0.12) }
            }
            if Task.isCancelled { return (all, [:]) }
            let fingerprints = await Fingerprinter().compute(items: all, settings: settings) { message, value in
                report(message, 0.15 + value * 0.8)
            }
            return (all, fingerprints)
        }

        let (scanned, prints) = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        if Task.isCancelled { return }

        items = scanned
        fingerprints = prints
        phase = .scanning(message: "Agrupando semelhantes…", progress: 0.97)
        await reanalyze()
        deviceStorage = DeviceStorage.current()
        phase = .finished(Date())
    }

    /// Reaplica as regras (após mudar os ajustes) sem varrer tudo de novo.
    func reanalyze() async {
        let items = self.items
        let prints = fingerprints
        let settings = self.settings
        let ignored = ignoredIDs

        let (newGroups, newSuggestions) = await Task.detached(priority: .userInitiated) {
            let groups = SimilarityEngine(settings: settings).findGroups(items: items, fingerprints: prints)
            let suggestions = SuggestionEngine(settings: settings, ignoredIDs: ignored).suggestions(items: items, groups: groups)
            return (groups, suggestions)
        }.value

        groups = newGroups
        suggestions = newSuggestions
    }

    private func rebuildSuggestions() {
        suggestions = SuggestionEngine(settings: settings, ignoredIDs: ignoredIDs).suggestions(items: items, groups: groups)
    }

    // MARK: Ignorar

    func ignore(_ items: [StorageItem]) {
        ignoredIDs.formUnion(items.map(\.id))
        UserDefaults.standard.set(Array(ignoredIDs), forKey: Self.ignoredKey)
        let ids = Set(items.map(\.id))
        suggestions.removeAll { ids.contains($0.id) }
    }

    func clearIgnored() {
        ignoredIDs = []
        UserDefaults.standard.removeObject(forKey: Self.ignoredKey)
        rebuildSuggestions()
    }

    // MARK: Exclusão

    /// Apaga os itens. Retorna quantos foram apagados.
    @discardableResult
    func delete(_ toDelete: [StorageItem]) async -> Int {
        var deleted = Set<String>()

        let photoItems = toDelete.filter(\.isPhotoLibrary)
        if !photoItems.isEmpty {
            do {
                try await photos.delete(localIdentifiers: photoItems.compactMap(\.localIdentifier))
                deleted.formUnion(photoItems.map(\.id))
            } catch let error as PHPhotosError where error.code == .userCancelled {
                // Usuário cancelou no alerta do sistema.
            } catch {
                errorMessage = "Não foi possível apagar as fotos: \(error.localizedDescription)"
            }
        }

        let urls = toDelete.compactMap(\.fileURL)
        if !urls.isEmpty {
            let outcome = files.delete(urls: urls)
            deleted.formUnion(outcome.deleted.map(StorageItem.fileID(for:)))
            if let failure = outcome.failures.first {
                errorMessage = "\(outcome.failures.count) arquivo(s) não puderam ser apagados. Ex.: \(failure.url.lastPathComponent) — \(failure.error.localizedDescription)"
            }
        }

        remove(ids: deleted)
        return deleted.count
    }

    private func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        for id in ids { fingerprints[id] = nil }

        groups = groups.compactMap { group in
            var group = group
            group.items.removeAll { ids.contains($0.id) }
            guard group.items.count > 1 else { return nil }
            if !group.items.contains(where: { $0.id == group.keeperID }) {
                let keeper = SimilarityEngine.chooseKeeper(group.items, kind: group.kind)
                group.keeperID = keeper.id
                group.items = [keeper] + group.items.filter { $0.id != keeper.id }
            }
            return group
        }
        rebuildSuggestions()
        deviceStorage = DeviceStorage.current()
    }
}
