import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import Photos
import UIKit
import UniformTypeIdentifiers
import Vision

/// "Impressões digitais" do conteúdo de um item, usadas para comparar.
struct ContentFingerprint {
    /// Hash criptográfico do arquivo inteiro → duplicado idêntico.
    var sha256: String?
    /// Hash perceptual (dHash, 64 bits) → imagens visualmente iguais/parecidas.
    var dHash: UInt64?
    /// Vetor da Vision (rede neural da Apple) → fotos parecidas mesmo com enquadramento diferente.
    var featurePrint: VNFeaturePrintObservation?
    /// Trechos de 3 palavras do texto → documentos com texto parecido.
    var textShingles: Set<UInt64>?
}

// MARK: - Imagens

enum ImageHasher {
    /// dHash: reduz a imagem para 9×8 em tons de cinza e compara cada pixel com o vizinho.
    static func dHash(_ image: CGImage) -> UInt64? {
        let width = 9, height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        var hash: UInt64 = 0
        for row in 0 ..< height {
            for column in 0 ..< (width - 1) {
                hash <<= 1
                if pixels[row * width + column] > pixels[row * width + column + 1] { hash |= 1 }
            }
        }
        return hash
    }

    static func hamming(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    /// Imagens lisas (toda preta/branca) geram hashes quase vazios e casariam com tudo.
    static func isInformative(_ hash: UInt64) -> Bool {
        let bits = hash.nonzeroBitCount
        return bits >= 6 && bits <= 58
    }

    static func featurePrint(_ image: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        return request.results?.first
    }

    static func distance(_ a: VNFeaturePrintObservation, _ b: VNFeaturePrintObservation) -> Float? {
        var distance: Float = 0
        do {
            try a.computeDistance(&distance, to: b)
            return distance
        } catch {
            return nil
        }
    }
}

enum FileThumbnailer {
    static func cgImage(for url: URL, isVideo: Bool, maxPixel: Int) async -> CGImage? {
        if isVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            return try? await generator.image(at: .zero).image
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

// MARK: - Arquivos

enum FileHasher {
    /// SHA-256 lendo o arquivo em blocos de 1 MB (não carrega tudo na memória).
    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var finished = false
        while !finished {
            autoreleasepool {
                if let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                    hasher.update(data: chunk)
                } else {
                    finished = true
                }
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Texto

enum TextFingerprinter {
    static func extractText(from url: URL, maxCharacters: Int = 60_000) -> String? {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }

        if type.conforms(to: .pdf) {
            guard let document = PDFDocument(url: url) else { return nil }
            var text = ""
            for index in 0 ..< min(document.pageCount, 40) {
                text += document.page(at: index)?.string ?? ""
                text += "\n"
                if text.utf16.count > maxCharacters { break }
            }
            return text
        }

        if type.conforms(to: .rtf) {
            let attributed = try? NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
            return attributed.map { String($0.string.prefix(maxCharacters)) }
        }

        if type.conforms(to: .text) {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return String(decoding: data.prefix(maxCharacters * 2), as: UTF8.self)
        }
        return nil
    }

    /// Conjunto de trechos de 3 palavras (shingles), com hash estável.
    static func shingles(_ text: String, size: Int = 3, limit: Int = 4000) -> Set<UInt64> {
        let words = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        guard words.count >= size else { return [stableHash(words.joined(separator: " "))] }

        var result = Set<UInt64>()
        for start in 0 ... (words.count - size) {
            result.insert(stableHash(words[start ..< start + size].joined(separator: " ")))
            if result.count >= limit { break }
        }
        return result
    }

    static func jaccard(_ a: Set<UInt64>, _ b: Set<UInt64>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let (small, large) = a.count <= b.count ? (a, b) : (b, a)
        let common = small.reduce(0) { large.contains($1) ? $0 + 1 : $0 }
        return Double(common) / Double(a.count + b.count - common)
    }

    /// FNV-1a 64 bits (o `hashValue` do Swift muda a cada execução).
    static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

// MARK: - Cálculo para todos os itens

final class Fingerprinter {
    typealias Progress = (String, Double) -> Void

    func compute(items: [StorageItem], settings: ScanSettings, progress: Progress) async -> [String: ContentFingerprint] {
        var result: [String: ContentFingerprint] = [:]

        // 1) SHA-256 só para arquivos que têm outro do MESMO tamanho (só eles podem ser idênticos).
        let files = items.filter { $0.fileURL != nil && $0.sizeInBytes > 0 }
        let sameSize = Dictionary(grouping: files, by: \.sizeInBytes).values.filter { $0.count > 1 }.flatMap { $0 }
        for (index, item) in sameSize.enumerated() {
            if Task.isCancelled { return result }
            if let url = item.fileURL, let hash = FileHasher.sha256(of: url) {
                result[item.id, default: ContentFingerprint()].sha256 = hash
            }
            if index % 10 == 0 {
                progress("Comparando arquivos byte a byte…", 0.15 * Double(index) / Double(max(sameSize.count, 1)))
            }
        }

        // 2) Texto de documentos.
        let documents = items.filter { $0.kind == .document && $0.fileURL != nil && $0.sizeInBytes < 30_000_000 }
        for (index, item) in documents.enumerated() {
            if Task.isCancelled { return result }
            autoreleasepool {
                if let url = item.fileURL, let text = TextFingerprinter.extractText(from: url) {
                    let shingles = TextFingerprinter.shingles(text)
                    if !shingles.isEmpty { result[item.id, default: ContentFingerprint()].textShingles = shingles }
                }
            }
            if index % 10 == 0 {
                progress("Lendo o texto dos documentos…", 0.15 + 0.15 * Double(index) / Double(max(documents.count, 1)))
            }
        }

        // 3) Imagens e vídeos: dHash para todos; Vision só para fotos tiradas em sequência.
        let visual = items.filter { $0.kind.isVisual }
        let printCandidates: Set<String> = settings.useVisionAnalysis
            ? Self.timeNeighbors(visual, window: TimeInterval(settings.timeWindowMinutes * 60))
            : []
        let assets = PhotoLibraryService.shared.assets(for: visual.compactMap(\.localIdentifier))
        let chunks = visual.chunked(into: 8)

        for (chunkIndex, chunk) in chunks.enumerated() {
            if Task.isCancelled { break }
            await withTaskGroup(of: (String, UInt64?, VNFeaturePrintObservation?).self) { group in
                for item in chunk {
                    let wantsPrint = printCandidates.contains(item.id)
                    group.addTask {
                        guard let image = await Self.analysisImage(for: item, assets: assets) else {
                            return (item.id, nil, nil)
                        }
                        let hash = ImageHasher.dHash(image)
                        let print = wantsPrint ? ImageHasher.featurePrint(image) : nil
                        return (item.id, hash, print)
                    }
                }
                for await (id, hash, observation) in group where hash != nil || observation != nil {
                    result[id, default: ContentFingerprint()].dHash = hash
                    result[id, default: ContentFingerprint()].featurePrint = observation
                }
            }
            let done = min((chunkIndex + 1) * 8, visual.count)
            progress("Analisando fotos e vídeos (\(done) de \(visual.count))…",
                     0.3 + 0.7 * Double(chunkIndex + 1) / Double(max(chunks.count, 1)))
        }
        return result
    }

    /// Itens que têm outro item a menos de `window` segundos (rajadas, séries de fotos).
    static func timeNeighbors(_ items: [StorageItem], window: TimeInterval) -> Set<String> {
        let dated = items.filter(\.hasDate).sorted { $0.date < $1.date }
        var ids = Set<String>()
        guard dated.count > 1 else { return ids }
        for index in 1 ..< dated.count where dated[index].date.timeIntervalSince(dated[index - 1].date) <= window {
            ids.insert(dated[index].id)
            ids.insert(dated[index - 1].id)
        }
        return ids
    }

    private static func analysisImage(for item: StorageItem, assets: [String: PHAsset]) async -> CGImage? {
        switch item.source {
        case .photoLibrary(let identifier):
            guard let asset = assets[identifier] else { return nil }
            // Sem rede: não baixa do iCloud só para analisar.
            let image = await PhotoLibraryService.shared.image(
                for: asset, targetSize: CGSize(width: 256, height: 256),
                contentMode: .aspectFit, allowNetwork: false
            )
            return image?.cgImage
        case .file(let url):
            return await FileThumbnailer.cgImage(for: url, isVideo: item.kind == .video, maxPixel: 256)
        }
    }
}
