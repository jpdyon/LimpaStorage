import Foundation

/// Decide o que sugerir para exclusão, com os motivos e uma pontuação.
struct SuggestionEngine {
    let settings: ScanSettings
    var ignoredIDs: Set<String> = []

    func suggestions(items: [StorageItem], groups: [SimilarGroup], now: Date = Date()) -> [Suggestion] {
        var reasons: [String: [SuggestionReason]] = [:]
        var details: [String: [String]] = [:]

        func add(_ reason: SuggestionReason, _ detail: String, to item: StorageItem) {
            if reasons[item.id]?.contains(reason) == true { return }
            reasons[item.id, default: []].append(reason)
            details[item.id, default: []].append(detail)
        }

        // Itens que sobram nos grupos (todos menos o recomendado para manter).
        for group in groups {
            let keeperName = group.keeper?.name ?? "outro item"
            for item in group.removable {
                switch group.kind {
                case .exactDuplicate:
                    add(.duplicate, "Cópia idêntica de “\(keeperName)”", to: item)
                case .similarContent:
                    add(.similarContent, "Parecido com “\(keeperName)” (\(Int(group.score * 100))%)", to: item)
                case .similarName:
                    add(.similarName, "Nome parecido com “\(keeperName)”", to: item)
                }
            }
        }

        let day: TimeInterval = 86_400
        let month: TimeInterval = 30.44 * day
        let largeFile = Int64(settings.largeFileMB) * 1_000_000
        let largeVideo = Int64(settings.largeVideoMB) * 1_000_000

        for item in items {
            if let created = item.creationDate ?? item.modificationDate {
                let age = now.timeIntervalSince(created)
                if item.kind == .screenshot, age > Double(settings.screenshotDays) * day {
                    add(.oldScreenshot, "Captura de tela de \(Int(age / day)) dias atrás", to: item)
                }
                if age > Double(settings.oldItemMonths) * month {
                    let years = age / (12 * month)
                    let text = years >= 1
                        ? String(format: "Criado há %.1f anos", years)
                        : "Criado há \(Int(age / month)) meses"
                    add(.oldItem, text, to: item)
                }
            }
            if item.kind == .video, item.sizeInBytes >= largeVideo {
                add(.largeVideo, "Vídeo de \(item.sizeInBytes.formattedBytes)", to: item)
            } else if item.kind != .video, item.sizeInBytes >= largeFile {
                add(.largeFile, "Ocupa \(item.sizeInBytes.formattedBytes)", to: item)
            }
            if let accessed = item.lastAccessDate,
               now.timeIntervalSince(accessed) > Double(settings.notAccessedMonths) * month {
                add(.notAccessed, "Não é aberto há \(Int(now.timeIntervalSince(accessed) / month)) meses", to: item)
            }
        }

        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        return reasons.compactMap { id, itemReasons -> Suggestion? in
            guard let item = byID[id], !ignoredIDs.contains(id) else { return nil }
            if settings.protectFavorites && item.isFavorite { return nil }
            let sorted = itemReasons.sorted { $0.weight > $1.weight }
            // Pontuação: soma dos pesos × fator de tamanho (arquivos maiores liberam mais espaço).
            let megabytes = Double(item.sizeInBytes) / 1_000_000
            let sizeFactor = 1 + log10(megabytes + 1) / 3
            let score = sorted.reduce(0) { $0 + $1.weight } * sizeFactor
            let orderedDetails = sorted.compactMap { reason -> String? in
                guard let index = itemReasons.firstIndex(of: reason) else { return nil }
                return details[id]?[index]
            }
            return Suggestion(item: item, reasons: sorted, details: orderedDetails, score: score)
        }
        .sorted { $0.score == $1.score ? $0.item.sizeInBytes > $1.item.sizeInBytes : $0.score > $1.score }
    }
}
