import Photos
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: StorageViewModel
    @State private var showFolderPicker = false
    @State private var settingsChanged = false

    var body: some View {
        NavigationStack {
            Form {
                sourcesSection
                foldersSection
                dateSection
                sizeSection
                similaritySection
                actionsSection
                aboutSection
            }
            .navigationTitle("Ajustes")
            .onChange(of: model.settings) { settingsChanged = true }
            .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { model.addFolder(url) }
            }
        }
    }

    // MARK: Seções

    private var sourcesSection: some View {
        Section("O que analisar") {
            Toggle("Fotos e vídeos (Fototeca)", isOn: $model.settings.includePhotoLibrary)
            Toggle("Arquivos", isOn: $model.settings.includeFiles)
            Toggle("Nunca sugerir favoritos", isOn: $model.settings.protectFavorites)
            LabeledContent("Acesso às fotos", value: authorizationText)
        }
    }

    private var foldersSection: some View {
        Section {
            Label("Documentos do Limpa Storage", systemImage: "folder")
            ForEach(model.folders, id: \.self) { url in
                Label(url.lastPathComponent, systemImage: "folder.fill")
            }
            .onDelete { offsets in
                offsets.map { model.folders[$0] }.forEach(model.removeFolder)
            }
            Button {
                showFolderPicker = true
            } label: {
                Label("Adicionar pasta…", systemImage: "plus")
            }
        } header: {
            Text("Pastas analisadas")
        } footer: {
            Text("Escolha pastas do app Arquivos (iCloud Drive, “No meu iPhone”, Downloads…). Por segurança, o iOS não deixa nenhum app ler os arquivos de outros apps sem sua permissão.")
        }
    }

    private var dateSection: some View {
        Section("Sugestões por data") {
            Stepper("Itens antigos: mais de \(model.settings.oldItemMonths) meses",
                    value: $model.settings.oldItemMonths, in: 3 ... 120, step: 3)
            Stepper("Capturas de tela: mais de \(model.settings.screenshotDays) dias",
                    value: $model.settings.screenshotDays, in: 1 ... 365, step: 1)
            Stepper("Arquivos sem uso: \(model.settings.notAccessedMonths) meses",
                    value: $model.settings.notAccessedMonths, in: 1 ... 60)
        }
    }

    private var sizeSection: some View {
        Section("Sugestões por tamanho") {
            Stepper("Arquivo grande: \(model.settings.largeFileMB) MB",
                    value: $model.settings.largeFileMB, in: 10 ... 2000, step: 10)
            Stepper("Vídeo grande: \(model.settings.largeVideoMB) MB",
                    value: $model.settings.largeVideoMB, in: 25 ... 5000, step: 25)
        }
    }

    private var similaritySection: some View {
        Section {
            VStack(alignment: .leading) {
                Text("Nomes: \(Int(model.settings.nameSimilarityThreshold * 100))% iguais")
                Slider(value: $model.settings.nameSimilarityThreshold, in: 0.6 ... 0.98, step: 0.02)
            }
            VStack(alignment: .leading) {
                Text("Tolerância de imagem: \(model.settings.imageHashThreshold) de 64 bits")
                Slider(value: Binding(
                    get: { Double(model.settings.imageHashThreshold) },
                    set: { model.settings.imageHashThreshold = Int($0) }
                ), in: 0 ... 16, step: 1)
            }
            Toggle("Visão computacional (fotos em sequência)", isOn: $model.settings.useVisionAnalysis)
            if model.settings.useVisionAnalysis {
                VStack(alignment: .leading) {
                    Text("Sensibilidade visual: \(Int(model.settings.visualSensitivity * 100))%")
                    Slider(value: $model.settings.visualSensitivity, in: 0 ... 1, step: 0.05)
                }
                Stepper("Janela de sequência: \(model.settings.timeWindowMinutes) min",
                        value: $model.settings.timeWindowMinutes, in: 1 ... 120)
            }
            VStack(alignment: .leading) {
                Text("Texto de documentos: \(Int(model.settings.textSimilarityThreshold * 100))% em comum")
                Slider(value: $model.settings.textSimilarityThreshold, in: 0.3 ... 0.95, step: 0.05)
            }
        } header: {
            Text("Identificação de semelhantes")
        } footer: {
            Text("Mais tolerância/sensibilidade encontra mais grupos, mas aumenta o risco de juntar itens diferentes. Mudanças na visão computacional e na janela de sequência só valem na próxima análise completa.")
        }
    }

    private var actionsSection: some View {
        Section {
            Button("Aplicar regras aos resultados atuais") {
                settingsChanged = false
                Task { await model.reanalyze() }
            }
            .disabled(!settingsChanged || model.items.isEmpty)

            Button("Restaurar padrões") { model.settings = ScanSettings() }

            Button("Voltar a sugerir itens ignorados (\(model.ignoredIDs.count))") { model.clearIgnored() }
                .disabled(model.ignoredIDs.isEmpty)
        }
    }

    private var aboutSection: some View {
        Section("Como funciona") {
            Text("• **Por data:** navegue por mês/ano e filtre por idade e tipo.\n• **Duplicados:** arquivos com o mesmo SHA-256 ou fotos com a mesma impressão visual, resolução e tamanho.\n• **Conteúdo semelhante:** hash perceptual (dHash) + Vision da Apple para fotos, e trechos de texto em comum para documentos.\n• **Nome semelhante:** remove “(1)”, “cópia”, acentos e separadores e compara letras (Levenshtein) e palavras (Jaccard).\n\nTudo roda no aparelho. Fotos apagadas vão para “Apagados recentemente”.")
                .font(.footnote)
        }
    }

    private var authorizationText: String {
        switch model.photoAuthorization {
        case .authorized: return "Total"
        case .limited: return "Limitado"
        case .denied: return "Negado"
        case .restricted: return "Restrito"
        case .notDetermined: return "Não solicitado"
        @unknown default: return "—"
        }
    }
}
