import Photos
import UIKit

/// Acesso à Fototeca: listar, gerar miniaturas e apagar.
final class PhotoLibraryService {
    static let shared = PhotoLibraryService()

    private let imageManager = PHImageManager.default()

    var authorizationStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    var canRead: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: Leitura

    func fetchItems(progress: (Double) -> Void) -> [StorageItem] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]

        let assets = PHAsset.fetchAssets(with: options)
        let total = max(assets.count, 1)
        var items: [StorageItem] = []
        items.reserveCapacity(assets.count)

        for index in 0 ..< assets.count {
            autoreleasepool {
                items.append(Self.makeItem(from: assets.object(at: index)))
            }
            if index % 250 == 0 { progress(Double(index) / Double(total)) }
        }
        progress(1)
        return items
    }

    private static let primaryResourceTypes: [PHAssetResourceType] = [.photo, .video, .fullSizePhoto, .fullSizeVideo]

    static func makeItem(from asset: PHAsset) -> StorageItem {
        let resources = PHAssetResource.assetResources(for: asset)
        let primary = resources.first { primaryResourceTypes.contains($0.type) } ?? resources.first

        // "fileSize" é a forma usual de obter o tamanho de cada recurso (original, edições, Live Photo).
        let size = resources.reduce(Int64(0)) { total, resource in
            total + ((resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
        }

        let kind: ItemKind
        switch asset.mediaType {
        case .video: kind = .video
        case .audio: kind = .audio
        default: kind = asset.mediaSubtypes.contains(.photoScreenshot) ? .screenshot : .photo
        }

        return StorageItem(
            id: StorageItem.photoID(for: asset.localIdentifier),
            name: primary?.originalFilename ?? "Sem nome",
            kind: kind,
            source: .photoLibrary(localIdentifier: asset.localIdentifier),
            creationDate: asset.creationDate,
            modificationDate: asset.modificationDate,
            lastAccessDate: nil,
            sizeInBytes: size,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            isFavorite: asset.isFavorite,
            location: "Fotos"
        )
    }

    /// Busca vários PHAsset de uma vez (bem mais rápido que um por um).
    func assets(for identifiers: [String]) -> [String: PHAsset] {
        guard !identifiers.isEmpty else { return [:] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var map: [String: PHAsset] = [:]
        map.reserveCapacity(result.count)
        for index in 0 ..< result.count {
            let asset = result.object(at: index)
            map[asset.localIdentifier] = asset
        }
        return map
    }

    // MARK: Imagens

    func image(for localIdentifier: String, targetSize: CGSize, allowNetwork: Bool) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        return await image(for: asset, targetSize: targetSize, contentMode: .aspectFill, allowNetwork: allowNetwork)
    }

    func image(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode, allowNetwork: Bool) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat   // o handler é chamado uma única vez
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = allowNetwork
        options.isSynchronous = false

        return await withCheckedContinuation { continuation in
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: contentMode, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    // MARK: Exclusão

    /// Apaga os itens. O iOS mostra a própria confirmação e os move para "Apagados recentemente".
    func delete(localIdentifiers: [String]) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }
}
