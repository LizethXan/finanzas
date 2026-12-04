import Foundation
import SwiftData

/// Categoría de movimientos. Se llama `SpendingCategory` para evitar conflicto con el
/// tipo `Category` del runtime de Objective‑C.
@Model
final class SpendingCategory {
    var id: UUID = UUID()
    var name: String = ""
    var icon: String = "tag"
    var isDefault: Bool = false
    var sortOrder: Int = 0

    init(id: UUID = UUID(), name: String, icon: String, isDefault: Bool = false, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.icon = icon
        self.isDefault = isDefault
        self.sortOrder = sortOrder
    }
}

/// Categorías predeterminadas con identificadores fijos (estables entre respaldos).
enum DefaultCategories {
    struct Definition {
        let id: UUID
        let name: String
        let icon: String
    }

    static let food = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000001")!
    static let transport = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000002")!
    static let school = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000003")!
    static let shopping = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000004")!
    static let entertainment = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000005")!
    static let services = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000006")!
    static let health = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000007")!
    static let home = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000008")!
    static let subscriptions = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000009")!
    static let other = UUID(uuidString: "0B3A4F7E-1C2D-4E5F-8A01-000000000010")!

    static let all: [Definition] = [
        Definition(id: food, name: "Comida", icon: "fork.knife"),
        Definition(id: transport, name: "Transporte", icon: "car"),
        Definition(id: school, name: "Escuela", icon: "graduationcap"),
        Definition(id: shopping, name: "Compras", icon: "bag"),
        Definition(id: entertainment, name: "Entretenimiento", icon: "film"),
        Definition(id: services, name: "Servicios", icon: "bolt"),
        Definition(id: health, name: "Salud", icon: "cross.case"),
        Definition(id: home, name: "Hogar", icon: "house"),
        Definition(id: subscriptions, name: "Suscripciones", icon: "repeat"),
        Definition(id: other, name: "Otros", icon: "square.grid.2x2")
    ]

    /// Iconos disponibles para categorías personalizadas.
    static let iconChoices: [String] = [
        "tag", "fork.knife", "cup.and.saucer", "cart", "bag", "car", "bus", "fuelpump",
        "graduationcap", "book", "film", "gamecontroller", "music.note", "bolt", "drop",
        "wifi", "phone", "cross.case", "heart", "pills", "house", "sofa", "wrench.and.screwdriver",
        "pawprint", "gift", "airplane", "briefcase", "dumbbell", "tshirt", "scissors", "square.grid.2x2"
    ]
}
