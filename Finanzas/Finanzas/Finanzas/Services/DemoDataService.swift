import Foundation
import SwiftData

/// Datos de demostración opcionales. Todo lo que crea queda marcado con `isDemo`
/// y se puede eliminar sin tocar los datos reales del usuario.
///
/// Reproduce el ejemplo de validación del documento:
/// Efectivo $2,000 · Tarjetas $8,000 · Pendientes $2,500 · Compromisos $1,500.
struct DemoDataService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    func load(today: Date = Date()) throws {
        guard !UserDefaults.standard.bool(forKey: SettingsKeys.demoActive) else { return }
        let ledger = LedgerService(context: context)
        let todayStart = DateUtils.startOfDay(today)

        let cash = try ledger.createAccount(name: "Efectivo (demo)", kind: .cash, colorIndex: 0, openingBalance: Money(pesos: 2000), isDemo: true)
        let debit = try ledger.createAccount(name: "Nómina (demo)", kind: .debit, institution: "Banco", colorIndex: 1, openingBalance: Money(pesos: 8000), isDemo: true)
        try ledger.createAccount(name: "Crédito (demo)", kind: .credit, institution: "Banco", colorIndex: 2, creditLimit: Money(pesos: 20000), isDemo: true)

        var income = PendingIncomeDraft()
        income.title = "Pago de proyecto"
        income.debtor = "Cliente de ejemplo"
        income.amount = Money(pesos: 2500)
        income.createdAt = today
        income.expectedDate = DateUtils.addDays(10, to: todayStart)
        try PendingIncomeService(context: context).create(income, isDemo: true)

        var subscription = ObligationDraft(kind: .subscription)
        subscription.name = "Plataforma de video"
        subscription.amount = Money(pesos: 500)
        subscription.frequency = .monthly
        subscription.anchorDate = DateUtils.addDays(6, to: todayStart)
        subscription.startDate = DateUtils.addMonths(-6, to: todayStart)
        subscription.paymentAccountID = debit.id
        subscription.autoPay = true
        try ObligationService(context: context).create(subscription, today: today, isDemo: true)

        var internet = ObligationDraft(kind: .recurring)
        internet.name = "Internet y teléfono"
        internet.amount = Money(pesos: 1000)
        internet.frequency = .monthly
        internet.anchorDate = DateUtils.addDays(12, to: todayStart)
        internet.startDate = DateUtils.addMonths(-12, to: todayStart)
        internet.paymentAccountID = debit.id
        internet.autoPay = false
        try ObligationService(context: context).create(internet, today: today, isDemo: true)

        var lunch = MovementDraft(type: .expense, title: "Comida", amount: Money(pesos: 180), date: DateUtils.addDays(-1, to: today), accountID: cash.id, categoryID: DefaultCategories.food)
        // El gasto de ejemplo se compensa con un ingreso igual para conservar los saldos del ejemplo.
        try ledger.create(lunch, allowInsufficient: true, isDemo: true)
        lunch.type = .income
        lunch.title = "Reembolso de comida"
        lunch.categoryID = DefaultCategories.other
        try ledger.create(lunch, isDemo: true)

        UserDefaults.standard.set(true, forKey: SettingsKeys.demoActive)
    }

    /// Elimina todo lo creado como demostración (y lo que dependa de ello).
    func remove() throws {
        let demoAccounts = Set(repo.fetchAll(Account.self).filter(\.isDemo).map(\.id))
        let demoIncomes = Set(repo.pendingIncomes.filter(\.isDemo).map(\.id))
        let demoObligations = Set(repo.obligations.filter(\.isDemo).map(\.id))
        let demoPlans = Set(repo.plans.filter(\.isDemo).map(\.id))
        let demoPayments = repo.payments.filter { payment in
            payment.isDemo ||
                (payment.obligationID.map { demoObligations.contains($0) } ?? false) ||
                (payment.planID.map { demoPlans.contains($0) } ?? false)
        }
        let demoPaymentIDs = Set(demoPayments.map(\.id))

        for movement in repo.movements {
            let linkedToDemo =
                movement.isDemo ||
                (movement.accountID.map { demoAccounts.contains($0) } ?? false) ||
                (movement.toAccountID.map { demoAccounts.contains($0) } ?? false) ||
                (movement.pendingIncomeID.map { demoIncomes.contains($0) } ?? false) ||
                (movement.scheduledPaymentID.map { demoPaymentIDs.contains($0) } ?? false)
            if linkedToDemo { context.delete(movement) }
        }
        for payment in demoPayments { context.delete(payment) }
        for plan in repo.plans where plan.isDemo { context.delete(plan) }
        for obligation in repo.obligations where obligation.isDemo { context.delete(obligation) }
        for income in repo.pendingIncomes where income.isDemo { context.delete(income) }
        for account in repo.fetchAll(Account.self) where account.isDemo { context.delete(account) }
        try context.save()
        UserDefaults.standard.set(false, forKey: SettingsKeys.demoActive)
    }
}
