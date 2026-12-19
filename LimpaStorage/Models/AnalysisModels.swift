import Foundation

// MARK: - Grupos de itens semelhantes

enum SimilarityKind: String, CaseIterable, Identifiable {
    case exactDuplicate, similarContent, similarName

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exactDuplicate: return "Duplicados"
        case .similarContent: return "Conteúdo"
        case .similarName: return "Nome"
        }
    }

    var longTitle: String {
        switch self {
        case .exactDuplicate: return "Duplicados idênticos"
        case .similarContent: return "Conteúdo semelhante"
        case .similarName: return "Nomes semelhantes"
        }
    }

    var explanation: String {
        switch self {
        case .exactDuplicate:
            return "Arquivos com o mesmo conteúdo (hash SHA-256) ou fotos com a mesma impressão visual, resolução e tamanho."
        case .similarContent:
            return "Fotos parecidas (sequências, rajadas, versões editadas) detectadas por hash perceptual e pela visão computacional da Apple, e documentos com texto parecido."
        case .similarName:
            return "Arquivos com nomes iguais ou parecidos, como “Relatório (1).pdf”, “Relatório cópia.pdf” ou “Relatório v2.pdf”."
        }
    }

    var symbol: String {
        switch self {
        case .exactDuplicate: return "doc.on.doc"
        case .similarContent: return "eye"
        case .similarName: return "textformat"
        }
    }
}

struct SimilarGroup: Identifiable {
    let id = UUID()
    let kind: SimilarityKind
    /// Itens do grupo, com o item recomendado para manter em primeiro.
    var items: [StorageItem]
    var keeperID: String
    /// Semelhança média (0…1).
    var score: Double

    var keeper: StorageItem? { items.first { $0.id == keeperID } }
    var removable: [StorageItem] { items.filter { $0.id != keeperID } }
    var reclaimableBytes: Int64 { removable.reduce(0) { $0 + $1.sizeInBytes } }
}

// MARK: - Sugestões de exclusão

enum SuggestionReason: String, CaseIterable, Identifiable {
    case duplicate, similarContent, similarName, oldScreenshot, largeVideo, largeFile, notAccessed, oldItem

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duplicate: return "Duplicado"
        case .similarContent: return "Semelhante"
        case .similarName: return "Nome parecido"
        case .oldScreenshot: return "Captura antiga"
        case .largeVideo: return "Vídeo grande"
        case .largeFile: return "Arquivo grande"
        case .notAccessed: return "Sem uso"
        case .oldItem: return "Antigo"
        }
    }

    var symbol: String {
        switch self {
        case .duplicate: return "doc.on.doc"
        case .similarContent: return "eye"
        case .similarName: return "textformat"
        case .oldScreenshot: return "camera.viewfinder"
        case .largeVideo: return "video.badge.ellipsis"
        case .largeFile: return "externaldrive.badge.exclamationmark"
        case .notAccessed: return "clock.badge.questionmark"
        case .oldItem: return "calendar.badge.clock"
        }
    }

    /// Peso usado para ordenar as sugestões.
    var weight: Double {
        switch self {
        case .duplicate: return 100
        case .similarContent: return 55
        case .oldScreenshot: return 50
        case .largeVideo: return 40
        case .similarName: return 30
        case .largeFile: return 30
        case .notAccessed: return 25
        case .oldItem: return 20
        }
    }
}

struct Suggestion: Identifiable {
    var id: String { item.id }
    let item: StorageItem
    let reasons: [SuggestionReason]
    let details: [String]
    let score: Double
}
