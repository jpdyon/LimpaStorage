import Foundation

/// Regras de análise ajustáveis pelo usuário (salvas em UserDefaults).
struct ScanSettings: Codable, Equatable {
    // Fontes
    var includePhotoLibrary = true
    var includeFiles = true
    var protectFavorites = true

    // Regras por data
    var oldItemMonths = 24
    var screenshotDays = 30
    var notAccessedMonths = 12

    // Regras por tamanho
    var largeFileMB = 100
    var largeVideoMB = 200

    // Semelhança
    /// 0…1 – quanto maior, mais parecidos os nomes precisam ser.
    var nameSimilarityThreshold = 0.82
    /// Distância de Hamming máxima entre hashes perceptuais (de 64 bits).
    var imageHashThreshold = 8
    /// Usa a visão computacional (Vision) para confirmar fotos parecidas tiradas em sequência.
    var useVisionAnalysis = true
    /// 0…1 – sensibilidade da comparação visual (maior = agrupa mais).
    var visualSensitivity = 0.5
    /// Janela de tempo para comparar fotos em sequência.
    var timeWindowMinutes = 10
    /// 0…1 – fração de trechos de texto em comum para documentos semelhantes.
    var textSimilarityThreshold = 0.6

    /// Distância máxima entre "feature prints" da Vision (revisão 2, vetores normalizados).
    var featurePrintThreshold: Float { Float(0.2 + 0.5 * visualSensitivity) }

    private static let storageKey = "ScanSettings.v1"

    static func load() -> ScanSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(ScanSettings.self, from: data) else {
            return ScanSettings()
        }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
