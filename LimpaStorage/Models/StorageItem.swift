import Foundation

/// Tipo de conteúdo de um item analisado.
enum ItemKind: String, CaseIterable, Codable, Identifiable {
    case photo, screenshot, video, document, audio, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: return "Fotos"
        case .screenshot: return "Capturas de tela"
        case .video: return "Vídeos"
        case .document: return "Documentos"
        case .audio: return "Áudios"
        case .other: return "Outros"
        }
    }

    var symbol: String {
        switch self {
        case .photo: return "photo"
        case .screenshot: return "camera.viewfinder"
        case .video: return "video"
        case .document: return "doc.text"
        case .audio: return "waveform"
        case .other: return "doc"
        }
    }

    var isVisual: Bool { self == .photo || self == .screenshot || self == .video }
}

/// De onde o item vem: Fototeca (PhotoKit) ou um arquivo (pasta liberada pelo usuário).
enum ItemSource: Hashable {
    case photoLibrary(localIdentifier: String)
    case file(url: URL)
}

/// Um arquivo/foto/vídeo encontrado na análise.
struct StorageItem: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: ItemKind
    let source: ItemSource
    let creationDate: Date?
    let modificationDate: Date?
    let lastAccessDate: Date?
    let sizeInBytes: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let isFavorite: Bool
    /// "Fotos" ou o nome da pasta onde o arquivo está.
    let location: String

    /// Data de referência usada para ordenar e agrupar.
    var date: Date { creationDate ?? modificationDate ?? .distantPast }
    var hasDate: Bool { creationDate != nil || modificationDate != nil }
    var pixelCount: Int { pixelWidth * pixelHeight }

    var isPhotoLibrary: Bool {
        if case .photoLibrary = source { return true }
        return false
    }

    var localIdentifier: String? {
        if case .photoLibrary(let id) = source { return id }
        return nil
    }

    var fileURL: URL? {
        if case .file(let url) = source { return url }
        return nil
    }

    var dateText: String {
        guard hasDate else { return "Sem data" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var dimensionsText: String? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var durationText: String? {
        guard duration > 0 else { return nil }
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func fileID(for url: URL) -> String { "file:" + url.standardizedFileURL.path }
    static func photoID(for localIdentifier: String) -> String { "ph:" + localIdentifier }
}
