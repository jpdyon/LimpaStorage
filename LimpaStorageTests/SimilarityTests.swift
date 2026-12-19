import XCTest
@testable import LimpaStorage

final class NameSimilarityTests: XCTestCase {

    func testNormalizeRemovesCopyMarkersAccentsAndExtension() {
        XCTAssertEqual(NameSimilarity.normalize("Relatório Final (1).PDF"), "relatorio final")
        XCTAssertEqual(NameSimilarity.normalize("Relatório Final - cópia.pdf"), "relatorio final")
        XCTAssertEqual(NameSimilarity.normalize("relatorio_final copy 2.docx"), "relatorio final")
        XCTAssertEqual(NameSimilarity.normalize("Copy of Relatorio-Final.pdf"), "relatorio final")
    }

    func testDoesNotStripWordsThatOnlyContainCopy() {
        XCTAssertEqual(NameSimilarity.normalize("fotocopia.pdf"), "fotocopia")
    }

    func testCopiesAreIdentical() {
        XCTAssertEqual(NameSimilarity.similarity("Contrato.pdf", "Contrato (2).pdf"), 1)
        XCTAssertEqual(NameSimilarity.similarity("IMG_1234.HEIC", "IMG_1234 (1).JPG"), 1)
    }

    func testVersionsAreSimilar() {
        XCTAssertGreaterThan(NameSimilarity.similarity("Orçamento 2024 v2.xlsx", "Orcamento 2024 v3.xlsx"), 0.9)
        XCTAssertGreaterThan(NameSimilarity.similarity("curriculo joao.pdf", "curriculo joao atualizado.pdf"), 0.6)
    }

    func testGenericCameraNamesDoNotMatchEachOther() {
        XCTAssertTrue(NameSimilarity.isGeneric(NameSimilarity.normalize("IMG_1234.HEIC")))
        XCTAssertTrue(NameSimilarity.isGeneric(NameSimilarity.normalize("WhatsApp Image 2024-03-01 at 10.22.11.jpeg")))
        XCTAssertEqual(NameSimilarity.similarity("IMG_1234.HEIC", "IMG_1235.HEIC"), 0)
    }

    func testDifferentNamesAreNotSimilar() {
        XCTAssertLessThan(NameSimilarity.similarity("Contrato aluguel.pdf", "Receita bolo.pdf"), 0.5)
    }

    func testLevenshtein() {
        XCTAssertEqual(NameSimilarity.levenshtein(Array("kitten"), Array("sitting")), 3)
        XCTAssertEqual(NameSimilarity.levenshtein(Array(""), Array("abc")), 3)
        XCTAssertEqual(NameSimilarity.levenshtein(Array("igual"), Array("igual")), 0)
    }
}

final class ContentSimilarityTests: XCTestCase {

    func testHammingAndInformative() {
        XCTAssertEqual(ImageHasher.hamming(0b1011, 0b0010), 2)
        XCTAssertFalse(ImageHasher.isInformative(0))
        XCTAssertFalse(ImageHasher.isInformative(.max))
        XCTAssertTrue(ImageHasher.isInformative(0x0F0F_0F0F_0F0F_0F0F))
    }

    func testTextJaccard() {
        let a = TextFingerprinter.shingles("O rato roeu a roupa do rei de Roma ontem à noite")
        let b = TextFingerprinter.shingles("O rato roeu a roupa do rei de Roma ontem a noite!")
        let c = TextFingerprinter.shingles("Receita de bolo de cenoura com cobertura de chocolate")
        XCTAssertEqual(TextFingerprinter.jaccard(a, b), 1, accuracy: 0.0001)
        XCTAssertLessThan(TextFingerprinter.jaccard(a, c), 0.1)
    }
}

final class EngineTests: XCTestCase {

    private func item(_ name: String, kind: ItemKind = .photo, size: Int64 = 1_000_000,
                      date: Date = Date(), width: Int = 4032, height: Int = 3024,
                      favorite: Bool = false) -> StorageItem {
        StorageItem(id: "test:\(name)", name: name, kind: kind,
                    source: .file(url: URL(fileURLWithPath: "/tmp/\(name)")),
                    creationDate: date, modificationDate: date, lastAccessDate: nil,
                    sizeInBytes: size, pixelWidth: width, pixelHeight: height,
                    duration: 0, isFavorite: favorite, location: "Teste")
    }

    func testExactDuplicatesBySHA256() {
        let a = item("a.pdf", kind: .document, width: 0, height: 0)
        let b = item("b.pdf", kind: .document, width: 0, height: 0)
        let c = item("c.pdf", kind: .document, width: 0, height: 0)
        var prints: [String: ContentFingerprint] = [:]
        prints[a.id] = ContentFingerprint(sha256: "abc")
        prints[b.id] = ContentFingerprint(sha256: "abc")
        prints[c.id] = ContentFingerprint(sha256: "xyz")

        let groups = SimilarityEngine(settings: ScanSettings()).findGroups(items: [a, b, c], fingerprints: prints)
        let duplicates = groups.filter { $0.kind == .exactDuplicate }
        XCTAssertEqual(duplicates.count, 1)
        XCTAssertEqual(Set(duplicates[0].items.map(\.id)), [a.id, b.id])
    }

    func testSimilarPhotosByPerceptualHashAndKeeperChoice() {
        let base: UInt64 = 0x0F0F_0F0F_0F0F_0F0F
        let small = item("IMG_0001.JPG", size: 400_000, width: 1080, height: 810)
        let big = item("IMG_0500.HEIC", size: 3_000_000)
        let other = item("IMG_0900.HEIC")
        var prints: [String: ContentFingerprint] = [:]
        prints[small.id] = ContentFingerprint(dHash: base ^ 0b111)       // 3 bits de diferença
        prints[big.id] = ContentFingerprint(dHash: base)
        prints[other.id] = ContentFingerprint(dHash: ~base & 0x00FF_00FF_00FF_00FF)

        let groups = SimilarityEngine(settings: ScanSettings()).findGroups(items: [small, big, other], fingerprints: prints)
        let similar = groups.filter { $0.kind == .similarContent }
        XCTAssertEqual(similar.count, 1)
        XCTAssertEqual(similar[0].keeperID, big.id, "Deve manter a foto de maior resolução")
        XCTAssertEqual(similar[0].removable.map(\.id), [small.id])
    }

    func testTransitiveGrouping() {
        let a = item("Projeto final.key", kind: .document, width: 0, height: 0)
        let b = item("Projeto final (1).key", kind: .document, width: 0, height: 0)
        let c = item("Projeto final cópia.key", kind: .document, width: 0, height: 0)
        let groups = SimilarityEngine(settings: ScanSettings()).findGroups(items: [a, b, c], fingerprints: [:])
        let names = groups.filter { $0.kind == .similarName }
        XCTAssertEqual(names.count, 1)
        XCTAssertEqual(names[0].items.count, 3)
    }

    func testSuggestionsRespectFavoritesAndAge() {
        let old = Calendar.current.date(byAdding: .year, value: -3, to: Date())!
        let oldScreenshot = item("Captura de tela 1.png", kind: .screenshot, date: old)
        let favorite = item("Viagem.jpg", date: old, favorite: true)
        let recent = item("Hoje.jpg")

        let suggestions = SuggestionEngine(settings: ScanSettings())
            .suggestions(items: [oldScreenshot, favorite, recent], groups: [])
        XCTAssertEqual(suggestions.map(\.id), [oldScreenshot.id])
        XCTAssertTrue(suggestions[0].reasons.contains(.oldScreenshot))
        XCTAssertTrue(suggestions[0].reasons.contains(.oldItem))
    }
}
