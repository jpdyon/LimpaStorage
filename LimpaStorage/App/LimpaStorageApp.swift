import SwiftUI

@main
struct LimpaStorageApp: App {
    @StateObject private var model = StorageViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: StorageViewModel

    var body: some View {
        TabView {
            OverviewView()
                .tabItem { Label("Visão geral", systemImage: "internaldrive") }

            DateBrowserView()
                .tabItem { Label("Por data", systemImage: "calendar") }

            SimilarGroupsView()
                .tabItem { Label("Semelhantes", systemImage: "square.on.square") }
                .badge(model.groups.count)

            SuggestionsView()
                .tabItem { Label("Sugestões", systemImage: "sparkles") }
                .badge(model.suggestions.count)

            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
        }
        .alert(
            "Algo deu errado",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
