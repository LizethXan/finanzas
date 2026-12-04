import Foundation
import SwiftData

/// Datos editables de un movimiento.
struct MovementDraft: Equatable {
    var type: MovementType = .expense
    var title: String = ""
    var amount: Money = .zero
    var date: Date = Date()
    var accountID: UUID?
    var toAccountID: UUID?
    var categoryID: UUID?
    var notes: String = ""

    init(
        type: MovementType = .expense,
        title: String = "",
        amount: Money = .zero,
        date: Date = Date(),
        accountID: UUID? = nil,
        toAccountID: UUID? = nil,
        categoryID: UUID? = nil,
        notes: String = ""
    ) {
        self.type = type
        self.title = title
        self.amount = amount
        self.date = date
        self.accountID = accountID
        self.toAccountID = toAccountID
        self.categoryID = categoryID
        self.notes = notes
    }

    init(movement: Movement) {
        self.type = movement.type
        self.title = movement.title
        self.amount = movement.amount
        self.date = movement.date
        self.accountID = movement.accountID
        self.toAccountID = movement.toAccountID
        self.categoryID = movement.categoryID
        self.notes = movement.notes
    }
}

/// Efectivo, cuentas y movimientos. Los saldos siempre se derivan de los movimientos,
/// por lo que crear, editar o eliminar un movimiento recalcula todo automáticamente.
struct LedgerService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    // MARK: Saldos

    func balance(of accountID: UUID, excluding movementID: UUID? = nil) -> Money {
        let movements = repo.movements.filter { $0.id != movementID }
        return LedgerCalculator.balances(movements)[accountID] ?? .zero
    }

    /// Dinero que se puede cargar a la cuenta: saldo propio, o crédito disponible si es
    /// tarjeta de crédito con límite configurado. `nil` = no se valida (crédito sin límite).
    func availableFunds(for account: Account, excluding movementID: UUID? = nil) -> Money? {
        let balance = balance(of: account.id, excluding: movementID)
        if account.kind == .credit {
            guard account.creditLimit.isPositive else { return nil }
            return account.creditLimit + balance
        }
        return balance
    }

    func checkFunds(accountID: UUID, amount: Money, excluding movementID: UUID? = nil) throws {
        guard let account = repo.account(accountID) else { throw FinanceError.accountRequired }
        if let available = availableFunds(for: account, excluding: movementID), available < amount {
            throw FinanceError.insufficientFunds(available: available, required: amount)
        }
    }

    // MARK: Cuentas

    @discardableResult
    func createAccount(
        name: String,
        kind: AccountKind,
        institution: String = "",
        colorIndex: Int = 0,
        creditLimit: Money = .zero,
        includeDebtInAvailable: Bool = true,
        openingBalance: Money = .zero,
        date: Date = Date(),
        isDemo: Bool = false
    ) throws -> Account {
        let cleanName = name.trimmed
        guard !cleanName.isEmpty else { throw FinanceError.missingName }
        let order = (repo.accounts.map(\.sortOrder).max() ?? 0) + 1
        let account = Account(
            name: cleanName,
            kind: kind,
            institution: institution.trimmed,
            colorIndex: colorIndex,
            creditLimit: kind == .credit ? creditLimit.absolute : .zero,
            includeDebtInAvailable: includeDebtInAvailable,
            sortOrder: order,
            isDemo: isDemo
        )
        context.insert(account)
        try context.save()
        if !openingBalance.isZero {
            // En crédito, el importe inicial es la deuda actual.
            let target = kind == .credit ? -openingBalance.absolute : openingBalance
            try adjustBalance(
                accountID: account.id,
                to: target,
                date: date,
                title: kind == .credit ? "Deuda inicial" : "Saldo inicial",
                isDemo: isDemo
            )
        }
        return account
    }

    func updateAccount(_ account: Account, name: String, kind: AccountKind, institution: String, colorIndex: Int, creditLimit: Money, includeDebtInAvailable: Bool) throws {
        let cleanName = name.trimmed
        guard !cleanName.isEmpty else { throw FinanceError.missingName }
        account.name = cleanName
        account.kind = kind
        account.institution = institution.trimmed
        account.colorIndex = colorIndex
        account.creditLimit = kind == .credit ? creditLimit.absolute : .zero
        account.includeDebtInAvailable = includeDebtInAvailable
        try context.save()
    }

    /// Elimina una cuenta.
    /// - keepHistory = true: los movimientos se conservan sin cuenta asignada (las estadísticas no cambian).
    /// - keepHistory = false: se eliminan los movimientos propios de la cuenta. Las transferencias con
    ///   otras cuentas y los movimientos vinculados a pagos o ingresos pendientes se conservan sin cuenta,
    ///   para no alterar el saldo de las demás cuentas ni reabrir pagos ya realizados.
    func deleteAccount(_ account: Account, keepHistory: Bool) throws {
        let id = account.id
        for movement in repo.movements where movement.accountID == id || movement.toAccountID == id {
            let ownOnly = movement.type != .transfer && !movement.isLinked
            if movement.type == .adjustment || (!keepHistory && ownOnly) {
                context.delete(movement)
                continue
            }
            if movement.accountID == id { movement.accountID = nil }
            if movement.toAccountID == id { movement.toAccountID = nil }
        }
        for obligation in repo.obligations where obligation.paymentAccountID == id {
            obligation.paymentAccountID = nil
        }
        for plan in repo.plans where plan.paymentAccountID == id {
            plan.paymentAccountID = nil
        }
        context.delete(account)
        try context.save()
    }

    // MARK: Movimientos

    func validate(_ draft: MovementDraft) throws {
        if draft.type == .adjustment {
            guard !draft.amount.isZero else { throw FinanceError.invalidAmount }
        } else {
            guard draft.amount.isPositive else { throw FinanceError.invalidAmount }
        }
        guard let accountID = draft.accountID, repo.account(accountID) != nil else {
            throw FinanceError.accountRequired
        }
        if draft.type == .transfer {
            guard let destination = draft.toAccountID, repo.account(destination) != nil else {
                throw FinanceError.accountRequired
            }
            guard destination != accountID else { throw FinanceError.sameAccount }
        }
    }

    private func resolvedTitle(_ draft: MovementDraft) -> String {
        let title = draft.title.trimmed
        if !title.isEmpty { return title }
        if draft.type != .transfer, let category = repo.category(draft.categoryID) {
            return category.name
        }
        return draft.type.title
    }

    /// Registra un ingreso, gasto o transferencia.
    @discardableResult
    func create(_ draft: MovementDraft, allowInsufficient: Bool = false, isDemo: Bool = false) throws -> Movement {
        try validate(draft)
        if !allowInsufficient, draft.type.isOutflow, let accountID = draft.accountID {
            try checkFunds(accountID: accountID, amount: draft.amount)
        }
        let movement = Movement(
            type: draft.type,
            title: resolvedTitle(draft),
            amount: draft.amount,
            date: draft.date,
            accountID: draft.accountID,
            toAccountID: draft.type == .transfer ? draft.toAccountID : nil,
            categoryID: draft.type == .transfer ? nil : draft.categoryID,
            notes: draft.notes.trimmed,
            isDemo: isDemo
        )
        context.insert(movement)
        try context.save()
        return movement
    }

    /// Edita un movimiento y actualiza todo lo que depende de él.
    func update(_ movement: Movement, with newDraft: MovementDraft, allowInsufficient: Bool = false) throws {
        var draft = newDraft
        // Los movimientos generados por procesos y los ajustes conservan su tipo.
        if movement.isLinked || movement.type == .adjustment || movement.type == .loan {
            draft.type = movement.type
        }
        if movement.type == .adjustment {
            // Un ajuste conserva el signo original del cambio.
            let magnitude = draft.amount.absolute
            draft.amount = movement.amount.isNegative ? -magnitude : magnitude
        }
        try validate(draft)

        if movement.type == .pendingReceipt, let incomeID = movement.pendingIncomeID, let income = repo.pendingIncome(incomeID) {
            let otherReceipts = repo.movements
                .filter { $0.type == .pendingReceipt && $0.pendingIncomeID == incomeID && $0.id != movement.id }
                .sum { $0.amount }
            let maximum = income.amount - otherReceipts
            if draft.amount > maximum {
                throw FinanceError.exceedsOutstanding(outstanding: max(.zero, maximum))
            }
        }

        if !allowInsufficient, draft.type.isOutflow, let accountID = draft.accountID {
            let changed = accountID != movement.accountID || draft.amount > movement.amount
            if changed {
                try checkFunds(accountID: accountID, amount: draft.amount, excluding: movement.id)
            }
        }

        movement.type = draft.type
        movement.title = resolvedTitle(draft)
        movement.amount = draft.amount
        movement.date = draft.date
        movement.accountID = draft.accountID
        movement.toAccountID = draft.type == .transfer ? draft.toAccountID : nil
        movement.categoryID = draft.type == .transfer ? nil : draft.categoryID
        movement.notes = draft.notes.trimmed
        try context.save()

        if movement.type == .pendingReceipt, let incomeID = movement.pendingIncomeID {
            PendingIncomeService(context: context).refreshStatus(incomeID: incomeID)
        }
        if let paymentID = movement.scheduledPaymentID, let payment = repo.payment(paymentID) {
            payment.paidAt = movement.date
            if payment.sourceKind == .installment, let planID = payment.planID {
                InstallmentService(context: context).reconcile(planID: planID)
            }
        }
        try repo.save()
    }

    /// Elimina un movimiento y revierte sus efectos: un pago vuelve a quedar pendiente y un
    /// cobro vuelve a sumarse a lo pendiente por recibir.
    func delete(_ movement: Movement) throws {
        let paymentID = movement.scheduledPaymentID
        let incomeID = movement.pendingIncomeID
        let type = movement.type
        context.delete(movement)
        try context.save()

        if let payment = repo.payment(paymentID) {
            let planID = payment.planID
            if payment.isExtraPayment {
                // Abono o liquidación: se revierte y se restauran las condiciones previas del plan.
                if let plan = repo.plan(planID) {
                    if payment.previousInstallmentCount > 0 {
                        plan.installmentCount = payment.previousInstallmentCount
                    }
                    plan.fixedInstallmentCents = payment.previousFixedCents
                }
                context.delete(payment)
            } else {
                payment.status = .pending
                payment.paidAt = nil
                payment.paidMovementID = nil
                payment.paidExternally = false
            }
            try context.save()
            if let planID {
                InstallmentService(context: context).reconcile(planID: planID)
            }
        }

        if type == .pendingReceipt, let incomeID {
            PendingIncomeService(context: context).refreshStatus(incomeID: incomeID)
        }
        try repo.save()
    }

    /// Ajusta el saldo de una cuenta a un valor exacto mediante un movimiento de ajuste.
    /// En tarjetas de crédito, `newBalance` negativo representa deuda.
    @discardableResult
    func adjustBalance(accountID: UUID, to newBalance: Money, date: Date = Date(), note: String = "", title: String = "Ajuste de saldo", isDemo: Bool = false) throws -> Movement? {
        guard repo.account(accountID) != nil else { throw FinanceError.accountRequired }
        let delta = newBalance - balance(of: accountID)
        guard !delta.isZero else { return nil }
        let movement = Movement(
            type: .adjustment,
            title: title,
            amount: delta,
            date: date,
            accountID: accountID,
            notes: note.trimmed,
            excludedFromStats: true,
            isDemo: isDemo
        )
        context.insert(movement)
        try context.save()
        return movement
    }
}
