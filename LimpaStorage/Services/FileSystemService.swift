import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Varre a pasta Documentos do app e as pastas que o usuário liberou pelo app Arquivos.
final class FileSystemService {
    static let shared = FileSystemService()

    private struct FolderEntry {
        let url: URL
        let bookmark: Data
        let isAccessing: Bool
    }

    private let bookmarksKey = "FolderBookmarks.v1"
    private var entries: [FolderEntry] = []

    var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var folders: [URL] { entries.map(\.url) }

    // MARK: Pastas liberadas (security-scoped bookmarks)

    /// Restaura as pastas salvas e mantém o acesso aberto enquanto o app roda.
    @discardableResult
    func restoreFolders() -> [URL] {
        guard entries.isEmpty else { return folders }
        let saved = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
        for data in saved {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
                continue
            }
            let accessing = url.startAccessingSecurityScopedResource()
            var bookmark = data
            if isStale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                bookmark = fresh
            }
            entries.append(FolderEntry(url: url, bookmark: bookmark, isAccessing: accessing))
        }
        persist()
        return folders
    }

    func addFolder(_ url: URL) throws {
        guard !entries.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            entries.append(FolderEntry(url: url, bookmark: bookmark, isAccessing: accessing))
            persist()
        } catch {
            if accessing { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    func removeFolder(_ url: URL) {
        entries.removeAll { entry in
            guard entry.url.standardizedFileURL == url.standardizedFileURL else { return false }
            if entry.isAccessing { entry.url.stopAccessingSecurityScopedResource() }
            return true
        }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(entries.map(\.bookmark), forKey: bookmarksKey)
    }

    // MARK: Varredura

    private static let resourceKeys: [URLResourceKey] = [
        .isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
        .contentTypeKey, .nameKey
    ]

    func scanFiles(in roots: [URL], progress: (Int) -> Void) -> [StorageItem] {
        var items: [StorageItem] = []
        var seen = Set<String>()
        let keySet = Set(Self.resourceKeys)

        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Self.resourceKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            let folderName = root.lastPathComponent

            while let url = enumerator.nextObject() as? URL {
                autoreleasepool {
                    guard let values = try? url.resourceValues(forKeys: keySet),
                          values.isRegularFile == true else { return }

                    let id = StorageItem.fileID(for: url)
                    guard seen.insert(id).inserted else { return }

                    let type = values.contentType ?? UTType(filenameExtension: url.pathExtension)
                    let kind = Self.kind(for: type, name: url.lastPathComponent)
                    let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                    let dimensions = (kind == .photo || kind == .screenshot) ? Self.imageDimensions(of: url) : nil

                    items.append(StorageItem(
                        id: id,
                        name: url.lastPathComponent,
                        kind: kind,
                        source: .file(url: url),
                        creationDate: values.creationDate,
                        modificationDate: values.contentModificationDate,
                        lastAccessDate: values.contentAccessDate,
                        sizeInBytes: size,
                        pixelWidth: dimensions?.width ?? 0,
                        pixelHeight: dimensions?.height ?? 0,
                        duration: 0,
                        isFavorite: false,
                        location: folderName
                    ))
                    if items.count % 200 == 0 { progress(items.count) }
                }
            }
        }
        progress(items.count)
        return items
    }

    static func kind(for type: UTType?, name: String) -> ItemKind {
        guard let type else { return .other }
        let lower = name.lowercased()
        if type.conforms(to: .image) {
            let looksLikeScreenshot = lower.contains("screenshot") || lower.contains("captura de tela")
                || lower.hasPrefix("captura") || lower.hasPrefix("screen shot")
            return looksLikeScreenshot ? .screenshot : .photo
        }
        if type.conforms(to: .movie) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) || type.conforms(to: .compositeContent) {
            return .document
        }
        return .other
    }

    static func imageDimensions(of url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    // MARK: Exclusão

    struct DeletionOutcome {
        var deleted: [URL] = []
        var failures: [(url: URL, error: Error)] = []
    }

    /// Tenta mover para a lixeira (quando o provedor suporta); senão, remove.
    func delete(urls: [URL]) -> DeletionOutcome {
        var outcome = DeletionOutcome()
        for url in urls {
            do {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                } catch {
                    try FileManager.default.removeItem(at: url)
                }
                outcome.deleted.append(url)
            } catch {
                outcome.failures.append((url, error))
            }
        }
        return outcome
    }
}
