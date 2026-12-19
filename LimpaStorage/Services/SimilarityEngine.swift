import Foundation
import Vision

/// Junta os itens em grupos de duplicados, conteúdo semelhante e nome semelhante.
struct SimilarityEngine {
    let settings: ScanSettings

    struct Pair {
        let a: Int
        let b: Int
        let score: Double
    }

    func findGroups(items: [StorageItem], fingerprints: [String: ContentFingerprint]) -> [SimilarGroup] {
        let exact = exactDuplicatePairs(items, fingerprints)
        let exactKeys = Set(exact.map { PairKey($0.a, $0.b) })
        let content = similarContentPairs(items, fingerprints).filter { !exactKeys.contains(PairKey($0.a, $0.b)) }
        let names = similarNamePairs(items)

        let groups = makeGroups(.exactDuplicate, items, exact)
            + makeGroups(.similarContent, items, content)
            + makeGroups(.similarName, items, names)
        return groups.sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    // MARK: - Duplicados idênticos

    func exactDuplicatePairs(_ items: [StorageItem], _ fingerprints: [String: ContentFingerprint]) -> [Pair] {
        var pairs: [Pair] = []

        // Arquivos com o mesmo SHA-256.
        var byHash: [String: [Int]] = [:]
        for (index, item) in items.enumerated() {
            if let hash = fingerprints[item.id]?.sha256 { byHash[hash, default: []].append(index) }
        }
        for bucket in byHash.values where bucket.count > 1 {
            for other in bucket.dropFirst() { pairs.append(Pair(a: bucket[0], b: other, score: 1)) }
        }

        // Fotos/vídeos: mesmo hash perceptual + mesma resolução + (tamanho quase igual ou mesmo instante).
        var byVisual: [String: [Int]] = [:]
        for (index, item) in items.enumerated() {
            guard let hash = fingerprints[item.id]?.dHash, ImageHasher.isInformative(hash), item.pixelWidth > 0 else { continue }
            let key = "\(item.kind == .video ? "v" : "i")-\(hash)-\(item.pixelWidth)x\(item.pixelHeight)"
            byVisual[key, default: []].append(index)
        }
        for bucket in byVisual.values where bucket.count > 1 && bucket.count <= 200 {
            for x in 0 ..< bucket.count {
                for y in (x + 1) ..< bucket.count {
                    let a = items[bucket[x]], b = items[bucket[y]]
                    if a.kind == .video, abs(a.duration - b.duration) > 0.5 { continue }
                    if Self.sizesMatch(a.sizeInBytes, b.sizeInBytes, tolerance: 0.02) || Self.sameMoment(a, b) {
                        pairs.append(Pair(a: bucket[x], b: bucket[y], score: 1))
                    }
                }
            }
        }
        return pairs
    }

    // MARK: - Conteúdo semelhante

    func similarContentPairs(_ items: [StorageItem], _ fingerprints: [String: ContentFingerprint]) -> [Pair] {
        var pairs: [Pair] = []
        var seen = Set<PairKey>()
        let featureThreshold = settings.featurePrintThreshold

        // (1) Hash perceptual em todas as imagens/vídeos (pega a mesma foto salva duas vezes,
        //     reduzida, recomprimida, enviada pelo WhatsApp etc.).
        var indices: [Int] = []
        var hashes: [UInt64] = []
        var isVideo: [Bool] = []
        for (index, item) in items.enumerated() {
            guard let hash = fingerprints[item.id]?.dHash, ImageHasher.isInformative(hash) else { continue }
            indices.append(index)
            hashes.append(hash)
            isVideo.append(item.kind == .video)
        }
        let maxDistance = settings.imageHashThreshold
        for x in 0 ..< hashes.count {
            let hx = hashes[x]
            for y in (x + 1) ..< hashes.count where isVideo[x] == isVideo[y] {
                let distance = (hx ^ hashes[y]).nonzeroBitCount
                guard distance <= maxDistance else { continue }
                let ia = indices[x], ib = indices[y]
                // Se a Vision tiver os dois vetores e discordar muito, descarta (evita falso positivo).
                if let fa = fingerprints[items[ia].id]?.featurePrint,
                   let fb = fingerprints[items[ib].id]?.featurePrint,
                   let d = ImageHasher.distance(fa, fb), d > featureThreshold * 1.5 {
                    continue
                }
                seen.insert(PairKey(ia, ib))
                pairs.append(Pair(a: ia, b: ib, score: 1 - Double(distance) / 64))
            }
        }

        // (2) Vision para fotos tiradas em sequência (rajadas, várias tentativas da mesma cena).
        let window = TimeInterval(settings.timeWindowMinutes * 60)
        let withPrints = items.indices
            .filter { fingerprints[items[$0].id]?.featurePrint != nil }
            .sorted { items[$0].date < items[$1].date }
        for x in 0 ..< withPrints.count {
            let ia = withPrints[x]
            guard let fa = fingerprints[items[ia].id]?.featurePrint else { continue }
            var y = x + 1
            var compared = 0
            while y < withPrints.count, compared < 40 {
                let ib = withPrints[y]
                y += 1
                compared += 1
                if items[ib].date.timeIntervalSince(items[ia].date) > window { break }
                if (items[ia].kind == .video) != (items[ib].kind == .video) { continue }
                let key = PairKey(ia, ib)
                if seen.contains(key) { continue }
                guard let fb = fingerprints[items[ib].id]?.featurePrint,
                      let distance = ImageHasher.distance(fa, fb),
                      distance <= featureThreshold else { continue }
                seen.insert(key)
                pairs.append(Pair(a: ia, b: ib, score: max(0, 1 - Double(distance / (featureThreshold * 2)))))
            }
        }

        // (3) Documentos com texto parecido.
        let documents = Array(items.indices.filter { fingerprints[items[$0].id]?.textShingles?.isEmpty == false }.prefix(2000))
        for x in 0 ..< documents.count {
            guard let sa = fingerprints[items[documents[x]].id]?.textShingles else { continue }
            for y in (x + 1) ..< documents.count {
                guard let sb = fingerprints[items[documents[y]].id]?.textShingles else { continue }
                // Atalho: se os tamanhos são muito diferentes, a semelhança não chega ao limite.
                let ratio = Double(min(sa.count, sb.count)) / Double(max(sa.count, sb.count))
                guard ratio >= settings.textSimilarityThreshold else { continue }
                let similarity = TextFingerprinter.jaccard(sa, sb)
                if similarity >= settings.textSimilarityThreshold {
                    pairs.append(Pair(a: documents[x], b: documents[y], score: similarity))
                }
            }
        }
        return pairs
    }

    // MARK: - Nome semelhante

    func similarNamePairs(_ items: [StorageItem]) -> [Pair] {
        let threshold = settings.nameSimilarityThreshold
        let normalized = items.map { NameSimilarity.normalize($0.name) }
        var pairs: [Pair] = []
        var seen = Set<PairKey>()

        // (1) Nomes idênticos após normalizar ("Foto (1).jpg" = "foto.JPG" = "Foto cópia.heic").
        var identical: [String: [Int]] = [:]
        for (index, name) in normalized.enumerated() where !name.isEmpty {
            identical[name, default: []].append(index)
        }
        for bucket in identical.values where bucket.count > 1 && bucket.count <= 50 {
            for other in bucket.dropFirst() {
                seen.insert(PairKey(bucket[0], other))
                pairs.append(Pair(a: bucket[0], b: other, score: 1))
            }
        }

        // (2) Nomes parecidos. Para não comparar todos com todos, só compara nomes
        //     que compartilham uma palavra (≥ 3 letras) ou o mesmo começo.
        var blocks: [String: [Int]] = [:]
        for (index, name) in normalized.enumerated() where !name.isEmpty && !NameSimilarity.isGeneric(name) {
            var keys = Set(NameSimilarity.tokens(name).filter { $0.count >= 3 })
            keys.insert("#" + String(name.prefix(4)))
            for key in keys { blocks[key, default: []].append(index) }
        }
        for bucket in blocks.values where bucket.count > 1 && bucket.count <= 400 {
            for x in 0 ..< bucket.count {
                for y in (x + 1) ..< bucket.count {
                    let key = PairKey(bucket[x], bucket[y])
                    guard seen.insert(key).inserted else { continue }
                    let score = NameSimilarity.similarity(normalized: normalized[bucket[x]], normalized[bucket[y]])
                    if score >= threshold { pairs.append(Pair(a: bucket[x], b: bucket[y], score: score)) }
                }
            }
        }
        return pairs
    }

    // MARK: - Montagem dos grupos

    func makeGroups(_ kind: SimilarityKind, _ items: [StorageItem], _ pairs: [Pair]) -> [SimilarGroup] {
        guard !pairs.isEmpty else { return [] }
        var unionFind = UnionFind(count: items.count)
        for pair in pairs { unionFind.union(pair.a, pair.b) }

        var members: [Int: Set<Int>] = [:]
        var scores: [Int: (sum: Double, count: Int)] = [:]
        for pair in pairs {
            let root = unionFind.find(pair.a)
            members[root, default: []].formUnion([pair.a, pair.b])
            let current = scores[root] ?? (0, 0)
            scores[root] = (current.sum + pair.score, current.count + 1)
        }

        return members.compactMap { root, indexSet -> SimilarGroup? in
            let groupItems = indexSet.map { items[$0] }
            guard groupItems.count > 1 else { return nil }
            let keeper = Self.chooseKeeper(groupItems, kind: kind)
            let ordered = [keeper] + groupItems.filter { $0.id != keeper.id }.sorted { $0.date > $1.date }
            let score = scores[root].map { $0.sum / Double(max($0.count, 1)) } ?? 1
            return SimilarGroup(kind: kind, items: ordered, keeperID: keeper.id, score: score)
        }
    }

    /// Qual item manter: favorito > maior resolução > maior arquivo > original (mais antigo).
    /// Para nomes parecidos (versões de documento), mantém o mais recente.
    static func chooseKeeper(_ items: [StorageItem], kind: SimilarityKind) -> StorageItem {
        items.max { a, b in
            if a.isFavorite != b.isFavorite { return !a.isFavorite }
            if kind == .similarName, a.kind == .document || b.kind == .document {
                let da = a.modificationDate ?? a.date, db = b.modificationDate ?? b.date
                if da != db { return da < db }
            }
            if a.pixelCount != b.pixelCount { return a.pixelCount < b.pixelCount }
            if a.sizeInBytes != b.sizeInBytes { return a.sizeInBytes < b.sizeInBytes }
            return a.date > b.date
        } ?? items[0]
    }

    static func sizesMatch(_ a: Int64, _ b: Int64, tolerance: Double) -> Bool {
        guard a > 0, b > 0 else { return a == b }
        return Double(abs(a - b)) / Double(max(a, b)) <= tolerance
    }

    static func sameMoment(_ a: StorageItem, _ b: StorageItem) -> Bool {
        guard let da = a.creationDate, let db = b.creationDate else { return false }
        return abs(da.timeIntervalSince(db)) <= 1
    }
}
