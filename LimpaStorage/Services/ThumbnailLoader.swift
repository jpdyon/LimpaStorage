import QuickLookThumbnailing
import UIKit

/// Miniaturas para exibição, com cache em memória.
final class ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 600
        return cache
    }()

    func image(for item: StorageItem, side: CGFloat, scale: CGFloat) async -> UIImage? {
        let key = "\(item.id)#\(Int(side * scale))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let image: UIImage?
        switch item.source {
        case .photoLibrary(let identifier):
            let pixels = CGSize(width: side * scale, height: side * scale)
            image = await PhotoLibraryService.shared.image(for: identifier, targetSize: pixels, allowNetwork: true)
        case .file(let url):
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: side, height: side),
                scale: scale,
                representationTypes: .thumbnail
            )
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
        }

        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}
