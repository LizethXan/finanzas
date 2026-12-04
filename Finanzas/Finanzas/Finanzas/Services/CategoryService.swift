import Foundation
import SwiftData

/// Categorías predeterminadas y personalizadas.
struct CategoryService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    /// Crea las categorías predeterminadas que falten.
    func seedDefaults() {
        let existing = Set(repo.categories.map(\.id))
        for (index, definition) in DefaultCategories.all.enumerated() where !existing.contains(definition.id) {
            context.insert(SpendingCategory(
                id: definition.id,
                name: definition.name,
                icon: definition.icon,
                isDefault: true,
                sortOrder: index
            ))
        }
    }

    @discardableResult
    func create(name: String, icon: String) throws -> SpendingCategory {
        let clean = name.trimmed
        guard !clean.isEmpty else { throw FinanceError.missingName }
        if repo.categories.contains(where: { $0.name.lowercased() == clean.lowercased() }) {
            throw FinanceError.invalidOperation("Ya existe una categoría con ese nombre.")
        }
        let order = (repo.categories.map(\.sortOrder).max() ?? 0) + 1
        let category = SpendingCategory(name: clean, icon: icon, isDefault: false, sortOrder: order)
        context.insert(category)
        try context.save()
        return category
    }

    func update(_ category: SpendingCategory, name: String, icon: String) throws {
        let clean = name.trimmed
        guard !clean.isEmpty else { throw FinanceError.missingName }
        if repo.categories.contains(where: { $0.id != category.id && $0.name.lowercased() == clean.lowercased() }) {
            throw FinanceError.invalidOperation("Ya existe una categoría con ese nombre.")
        }
        category.name = clean
        category.icon = icon
        try context.save()
    }

    /// Elimina una categoría personalizada. Sus movimientos y pagos pasan a "Otros".
    func delete(_ category: SpendingCategory) throws {
        guard !category.isDefault else {
            throw FinanceError.invalidOperation("Las categorías predeterminadas no se pueden eliminar.")
        }
        let id = category.id
        let fallback = DefaultCategories.other
        for movement in repo.movements where movement.categoryID == id { movement.categoryID = fallback }
        for obligation in repo.obligations where obligation.categoryID == id { obligation.categoryID = fallback }
        for plan in repo.plans where plan.categoryID == id { plan.categoryID = fallback }
        context.delete(category)
        try context.save()
    }
}

/// Tareas que se ejecutan al abrir la app y al volver a primer plano.
struct FinanceMaintenance {
    let context: ModelContext

    /// Prepara datos base (categorías y una cuenta de efectivo) y procesa vencimientos.
    @discardableResult
    func run(today: Date = Date()) -> DueProcessingResult {
        CategoryService(context: context).seedDefaults()
        let repo = FinanceRepository(context: context)
        if !repo.accounts.contains(where: { $0.kind == .cash }) && !UserDefaults.standard.bool(forKey: "maintenance.cashCreated") {
            context.insert(Account(name: "Efectivo", kind: .cash, colorIndex: 0, sortOrder: 0))
            UserDefaults.standard.set(true, forKey: "maintenance.cashCreated")
        }
        try? repo.save()
        return PaymentService(context: context).processDuePayments(today: today)
    }
}
