import Foundation
import SwiftData

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension MovementType {
    /// El movimiento saca dinero de la cuenta indicada en `accountID`.
    var isOutflow: Bool { self == .expense || self == .transfer || self == .loan }
}

/// Acceso de lectura a los datos. Los volúmenes de una app personal son pequeños, así que
/// se leen colecciones completas y se filtra en memoria: es simple, predecible y evita
/// las limitaciones de los predicados de SwiftData con tipos personalizados.
struct FinanceRepository {
    let context: ModelContext

    func fetchAll<T: PersistentModel>(_ type: T.Type) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    var accounts: [Account] {
        fetchAll(Account.self).sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    var movements: [Movement] { fetchAll(Movement.self) }
    var categories: [SpendingCategory] { fetchAll(SpendingCategory.self).sorted { $0.sortOrder < $1.sortOrder } }
    var pendingIncomes: [PendingIncome] { fetchAll(PendingIncome.self) }
    var obligations: [Obligation] { fetchAll(Obligation.self) }
    var plans: [InstallmentPlan] { fetchAll(InstallmentPlan.self) }
    var payments: [ScheduledPayment] { fetchAll(ScheduledPayment.self) }

    func account(_ id: UUID?) -> Account? {
        guard let id else { return nil }
        return fetchAll(Account.self).first { $0.id == id }
    }

    func movement(_ id: UUID?) -> Movement? {
        guard let id else { return nil }
        return movements.first { $0.id == id }
    }

    func category(_ id: UUID?) -> SpendingCategory? {
        guard let id else { return nil }
        return fetchAll(SpendingCategory.self).first { $0.id == id }
    }

    func pendingIncome(_ id: UUID?) -> PendingIncome? {
        guard let id else { return nil }
        return pendingIncomes.first { $0.id == id }
    }

    func obligation(_ id: UUID?) -> Obligation? {
        guard let id else { return nil }
        return obligations.first { $0.id == id }
    }

    func plan(_ id: UUID?) -> InstallmentPlan? {
        guard let id else { return nil }
        return plans.first { $0.id == id }
    }

    func payment(_ id: UUID?) -> ScheduledPayment? {
        guard let id else { return nil }
        return payments.first { $0.id == id }
    }

    func payments(forObligation id: UUID) -> [ScheduledPayment] {
        payments.filter { $0.obligationID == id }.sorted { $0.dueDate < $1.dueDate }
    }

    func payments(forPlan id: UUID) -> [ScheduledPayment] {
        payments.filter { $0.planID == id }.sorted { ($0.installmentNumber == 0 ? Int.max : $0.installmentNumber, $0.dueDate) < ($1.installmentNumber == 0 ? Int.max : $1.installmentNumber, $1.dueDate) }
    }

    func balances() -> [UUID: Money] {
        LedgerCalculator.balances(movements)
    }

    func overview(today: Date = Date(), installmentMode: InstallmentCommitmentMode = AppSettings.load().installmentMode) -> FinanceOverview {
        LedgerCalculator.overview(
            accounts: fetchAll(Account.self),
            movements: movements,
            pendingIncomes: pendingIncomes,
            payments: payments,
            today: today,
            installmentMode: installmentMode
        )
    }

    func save() throws {
        if context.hasChanges {
            try context.save()
        }
    }
}
