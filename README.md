# Limpa Storage – gerenciador de armazenamento para iPhone

App iOS nativo (SwiftUI, iOS 17+) que analisa fotos, vídeos e arquivos, mostra tudo
organizado **por data**, encontra **duplicados e itens semelhantes (por nome e por
conteúdo)** e **sugere o que apagar**. Toda a análise roda no aparelho e nada é enviado
para a internet.

## Funcionalidades

| Aba | O que faz |
|---|---|
| **Visão geral** | Espaço usado/livre do iPhone, quanto pode ser liberado, gráfico por tipo (fotos, vídeos, capturas de tela, documentos…). |
| **Por data** | Lista agrupada por **mês ou ano**, com filtros por tipo e idade (mais de 6 meses, 1, 2 ou 5 anos), ordenação por data ou tamanho, busca por nome, seleção em massa ("selecionar o mês inteiro") e exclusão. |
| **Semelhantes** | Grupos de **Duplicados**, **Conteúdo semelhante** e **Nome semelhante**. Em cada grupo o app marca o melhor item para **MANTER** e pré-seleciona o resto. Você pode tocar nas miniaturas para mudar o que será apagado. |
| **Sugestões** | Lista com pontuação: duplicados, semelhantes, capturas de tela antigas, vídeos/arquivos grandes, arquivos sem uso e itens antigos. Tem filtros por motivo e permite apagar ou **ignorar** cada item. |
| **Ajustes** | Pastas analisadas, limites de idade e tamanho, sensibilidade de cada detector e proteção de favoritos. |

## Como os semelhantes são identificados

### Por nome (`Services/NameSimilarity.swift`)
1. **Normalização:** remove a extensão, os acentos e as maiúsculas, as marcas de cópia (`(1)`, `cópia`,
   `copy 2`, `Copy of…`) e troca `_ - .` por espaço.
   Assim, `Relatório Final (1).PDF` e `relatorio_final copy.docx` viram `relatorio final`.
2. **Nomes idênticos após normalizar** formam um grupo.
3. **Nomes parecidos:** a nota é o maior valor entre a similaridade de **Levenshtein**
   (diferença de letras: `orçamento v2` ≈ `orçamento v3`) e a de **Jaccard** (palavras em comum:
   `curriculo joao` ≈ `curriculo joao atualizado`). O limite padrão é 82% e pode ser ajustado.
4. Nomes automáticos de câmera e de apps (`IMG_1234`, `WhatsApp Image 2024-…`, `Captura de Tela…`)
   **não** são comparados por aproximação, porque todos se parecem. Eles só entram num grupo quando ficam idênticos.
5. Para não comparar todos com todos, o app compara só nomes que têm uma palavra em comum
   ou o mesmo começo.

### Por conteúdo (`Services/ContentFingerprint.swift` + `SimilarityEngine.swift`)
| Detector | Usado para | Como funciona |
|---|---|---|
| **SHA-256** | Arquivos idênticos | Calculado só para arquivos que têm outro do **mesmo tamanho em bytes** (só eles podem ser idênticos). |
| **dHash (hash perceptual, 64 bits)** | Fotos/vídeos iguais ou quase iguais | Detecta a mesma foto recomprimida, reduzida ou reenviada pelo WhatsApp. Com mesma resolução e tamanho, conta como **duplicado**. Se a distância for pequena, conta como **semelhante**. |
| **Vision `VNFeaturePrint`** | Fotos em sequência (rajadas, várias tentativas) | Usa uma rede neural da Apple. Só compara fotos tiradas dentro de uma janela de tempo (10 min por padrão), o que mantém a análise rápida. Também serve para descartar falsos positivos do dHash. |
| **Shingles de texto + Jaccard** | Documentos (PDF, TXT, RTF…) | Compara trechos de 3 palavras do texto. |

Os pares encontrados são juntados com **union-find**: se A≈B e B≈C, o grupo fica {A, B, C}.
O item que fica é escolhido nesta ordem: favorito, maior resolução, maior arquivo e, por fim, o original mais antigo.
Em versões de documentos (nome parecido), fica o mais recente.

## Como rodar

Requisitos: um Mac com **Xcode 15 ou mais novo** e um iPhone com **iOS 17 ou mais novo**.

```bash
brew install xcodegen        # gera o .xcodeproj a partir do project.yml
cd LimpaStorage
xcodegen generate
open LimpaStorage.xcodeproj
```

No Xcode:
1. Selecione o target **LimpaStorage**, abra *Signing & Capabilities* e escolha o seu **Team**
   (um Apple ID gratuito já serve para instalar no seu próprio iPhone).
   Se precisar, troque o *Bundle Identifier* (`com.exemplo.limpastorage`).
2. Conecte o iPhone e aperte **⌘R**.
3. Para rodar os testes, aperte **⌘U**. Eles cobrem a normalização de nomes, o Levenshtein, o hash, o Jaccard,
   os agrupamentos e as sugestões.

> No Simulador também funciona. Arraste fotos para o app Fotos do simulador para testar.

## Estrutura

```
LimpaStorage/
├── App/LimpaStorageApp.swift          # entrada + TabView
├── Models/                            # StorageItem, grupos, sugestões, ajustes, utilitários
├── Services/
│   ├── PhotoLibraryService.swift      # PhotoKit: listar, miniaturas, apagar
│   ├── FileSystemService.swift        # pastas liberadas (bookmarks), varredura, exclusão
│   ├── NameSimilarity.swift           # identificação por nome
│   ├── ContentFingerprint.swift       # SHA-256, dHash, Vision, texto
│   ├── SimilarityEngine.swift         # pares → grupos + escolha do que manter
│   ├── SuggestionEngine.swift         # regras de sugestão e pontuação
│   ├── ThumbnailLoader.swift          # miniaturas com cache (PhotoKit/QuickLook)
│   └── DeviceStorage.swift            # capacidade e espaço livre
├── ViewModels/StorageViewModel.swift  # orquestra varredura, análise e exclusão
└── Views/                             # telas SwiftUI
LimpaStorageTests/                     # testes XCTest
project.yml                            # projeto XcodeGen
```

## Limitações do iOS (importante)

- **Nenhum app pode ver os dados de outros apps nem do sistema.** Isso inclui caches, a pasta "Dados do Sistema"
  e os anexos do WhatsApp guardados dentro dele. O app analisa só:
  - a **Fototeca** (com sua permissão);
  - as **pastas que você escolher no app Arquivos** (iCloud Drive, "No meu iPhone", Downloads…);
  - a pasta Documentos do próprio app, que aparece no app Arquivos.
- Fotos apagadas vão para **"Apagados recentemente"**. O espaço só é liberado de verdade depois de 30 dias
  ou quando você esvazia essa pasta no app Fotos. O iOS sempre mostra a própria confirmação antes de apagar.
- Fotos guardadas **só no iCloud** (com "Otimizar armazenamento" ligado) não são baixadas para análise visual,
  para não gastar dados móveis. Elas continuam sendo analisadas por nome, data e tamanho.
- O tamanho das fotos vem da chave `fileSize` do `PHAssetResource`. Ela é muito usada, mas não está documentada
  pela Apple.
- A primeira análise de uma fototeca grande (dezenas de milhares de fotos) pode levar alguns minutos.
  A barra de progresso mostra o andamento e você pode cancelar.

## Ideias para próximas versões
- Comprimir vídeos grandes em vez de apagar.
- Guardar os resultados entre aberturas do app (SwiftData) e fazer análise incremental.
- Widget com o espaço livre e lembretes para limpar.
