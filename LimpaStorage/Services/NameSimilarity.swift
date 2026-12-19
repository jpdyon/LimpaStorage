import Foundation

/// Compara nomes de arquivos.
///
/// 1. Normaliza: tira extensão, acentos, maiúsculas e marcas de cópia
///    ("(1)", "cópia", "copy 2"…), e troca "_", "-", "." por espaço.
/// 2. Nomes genéricos de câmera ("IMG_1234", "WhatsApp Image 2024-…") só
///    contam quando ficam idênticos após a normalização.
/// 3. Os outros usam o maior valor entre a similaridade de Levenshtein
///    (letras) e a de Jaccard (palavras em comum).
enum NameSimilarity {

    private static let copyMarkers: [NSRegularExpression] = [
        #"\s*\(\d+\)$"#,                                          // "foto (1)"
        #"[\s_-]+(copy|copia|copiar|kopie|copie)(\s*\(?\d+\)?)?$"#, // "foto copy 2", "foto - cópia"
        #"^(copy of|copia de)\s+"#                                // "Copy of foto"
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Palavras que, junto com números, formam nomes automáticos (câmera, WhatsApp, prints…).
    private static let genericWords: Set<String> = [
        "img", "image", "imagem", "dsc", "dscn", "dscf", "pxl", "mvimg", "vid", "video", "movie",
        "photo", "foto", "pic", "picture", "screenshot", "screen", "shot", "captura", "de", "da", "do",
        "tela", "whatsapp", "audio", "ptt", "at", "as", "em", "scan", "scanned", "cam", "camera",
        "snapchat", "telegram", "signal", "insta", "instagram", "fb", "file", "arquivo", "document",
        "documento", "untitled", "sem", "titulo", "recording", "gravacao", "voice", "memo", "new",
        "novo", "nova", "download", "edited", "editada", "editado", "trim", "burst", "hdr", "pano"
    ]

    static func normalize(_ name: String) -> String {
        var base = (name as NSString).deletingPathExtension
        base = base.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                            locale: Locale(identifier: "pt_BR")).lowercased()
        base = base.trimmingCharacters(in: .whitespaces)

        // Remove marcas de cópia repetidamente ("foto copy (1)" → "foto").
        var changed = true
        while changed {
            changed = false
            for regex in copyMarkers {
                let range = NSRange(base.startIndex..., in: base)
                let replaced = regex.stringByReplacingMatches(in: base, range: range, withTemplate: "")
                if replaced != base, !replaced.trimmingCharacters(in: .whitespaces).isEmpty {
                    base = replaced
                    changed = true
                }
            }
        }

        base = base.replacingOccurrences(of: #"[_\.\-\s]+"#, with: " ", options: .regularExpression)
        return base.trimmingCharacters(in: .whitespaces)
    }

    static func tokens(_ normalized: String) -> [String] {
        normalized.split(separator: " ").map(String.init)
    }

    /// Nome automático: só tem números e palavras genéricas.
    static func isGeneric(_ normalized: String) -> Bool {
        let parts = tokens(normalized)
        guard !parts.isEmpty else { return true }
        return parts.allSatisfy { token in
            token.contains(where: \.isNumber) || genericWords.contains(token)
        }
    }

    /// Similaridade entre dois nomes de arquivo (0…1).
    static func similarity(_ a: String, _ b: String) -> Double {
        let na = normalize(a), nb = normalize(b)
        guard !na.isEmpty, !nb.isEmpty else { return 0 }
        if na == nb { return 1 }
        if isGeneric(na) || isGeneric(nb) { return 0 }
        return similarity(normalized: na, nb)
    }

    /// Similaridade entre dois nomes já normalizados e não genéricos.
    static func similarity(normalized a: String, _ b: String) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 1 }
        // Nomes muito curtos dão falsos positivos ("ab" ≈ "ac").
        guard min(a.count, b.count) >= 4 else { return 0 }

        let charsA = Array(a), charsB = Array(b)
        let distance = levenshtein(charsA, charsB)
        let letterScore = 1 - Double(distance) / Double(max(charsA.count, charsB.count))

        let tokensA = Set(tokens(a)), tokensB = Set(tokens(b))
        let union = tokensA.union(tokensB).count
        let wordScore = union > 0 ? Double(tokensA.intersection(tokensB).count) / Double(union) : 0

        return max(letterScore, wordScore)
    }

    /// Distância de edição (inserções, remoções e trocas) com duas linhas de memória.
    static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0 ... b.count)
        var current = Array(repeating: 0, count: b.count + 1)
        for i in 1 ... a.count {
            current[0] = i
            for j in 1 ... b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = Swift.min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
