import SwiftUI
import SwiftData

@main
struct FinanzasApp: App {
    private let container: ModelContainer
    @State private var router = AppRouter()

    init() {
        AppSettings.registerDefaults()
        do {
            container = try AppSchema.makeContainer()
        } catch {
            fatalError("No se pudo abrir la base de datos local: \(error.localizedDescription)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .tint(Theme.primary)
        }
        .modelContainer(container)
    }
}
