import Foundation
import SwiftData

/// Configuración de la base de datos local (SwiftData). Sin iCloud ni servidores.
enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        Account.self,
        Movement.self,
        SpendingCategory.self,
        PendingIncome.self,
        Obligation.self,
        InstallmentPlan.self,
        ScheduledPayment.self
    ]

    static var schema: Schema { Schema(models) }

    /// Contenedor persistente de la app (o en memoria para pruebas y vistas previas).
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Contenedor en un archivo específico (se usa en las pruebas de persistencia).
    static func makeContainer(url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
