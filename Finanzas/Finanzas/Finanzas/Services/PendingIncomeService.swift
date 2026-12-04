import Foundation
import SwiftData

struct PendingIncomeDraft: Equatable {
    var title: String = ""
    var debtor: String = ""
    var amount: Money = .zero
    var createdAt: Date = Date()
    var expectedDate: Date = DateUtils.addDays(7, to: DateUtils.startOfDay(Date()))
    var notes: String = ""
    var isLoan: Bool = false
    var loanAccountID: UUID?
}

/// Ingresos pendientes: dinero que me deben o espero recibir.
///
/// - Al registrarse suma al saldo total (no al disponible real).
/// - Al recibirse (total o parcialmente) se crea un movimiento de "cobro" hacia la cuenta
///   elegida: el pendiente baja y la cuenta sube en el mismo importe, por lo que el saldo
///   total no cambia.
/// - Al cancelarse deja de sumar al saldo total.
struct PendingIncomeService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    func receivedAmount(incomeID: UUID) -> Money {
        repo.movements
            .filter { $0.type == .pendingReceipt && $0.pendingIncomeID == incomeID }
            .sum { $0.amount }
    }

    func outstanding(_ income: PendingIncome) -> Money {
        LedgerCalculator.outstanding(amount: income.amount, received: receivedAmount(incomeID: income.id), status: income.status)
    }

    func receipts(incomeID: UUID) -> [Movement] {
        repo.movements
            .filter { $0.pendingIncomeID == incomeID }
            .sorted { $0.date > $1.date }
    }

    @discardableResult
    func create(_ draft: PendingIncomeDraft, allowInsufficient: Bool = false, isDemo: Bool = false) throws -> PendingIncome {
        let title = draft.title.trimmed
        guard !title.isEmpty else { throw FinanceError.missingName }
        guard draft.amount.isPositive else { throw FinanceError.invalidAmount }

        var loanAccountID: UUID?
        if draft.isLoan {
            guard let accountID = draft.loanAccountID, repo.account(accountID) != nil else {
                throw FinanceError.accountRequired
            }
            if !allowInsufficient {
                try LedgerService(context: context).checkFunds(accountID: accountID, amount: draft.amount)
            }
            loanAccountID = accountID
        }

        let income = PendingIncome(
            title: title,
            debtor: draft.debtor.trimmed,
            amount: draft.amount,
            createdAt: draft.createdAt,
            expectedDate: DateUtils.startOfDay(draft.expectedDate),
            notes: draft.notes.trimmed,
            isLoan: draft.isLoan,
            loanAccountID: loanAccountID,
            isDemo: isDemo
        )
        context.insert(income)

        if let loanAccountID {
            // El dinero prestado sale de la cuenta y queda como pendiente: el saldo total no cambia.
            let movement = Movement(
                type: .loan,
                title: "Préstamo: \(title)",
                amount: draft.amount,
                date: draft.createdAt,
                accountID: loanAccountID,
                notes: draft.debtor.trimmed,
                pendingIncomeID: income.id,
                excludedFromStats: true,
                isDemo: isDemo
            )
            context.insert(movement)
        }
        try context.save()
        return income
    }

    func update(_ income: PendingIncome, with draft: PendingIncomeDraft) throws {
        let title = draft.title.trimmed
        guard !title.isEmpty else { throw FinanceError.missingName }
        guard draft.amount.isPositive else { throw FinanceError.invalidAmount }
        let received = receivedAmount(incomeID: income.id)
        guard draft.amount >= received else { throw FinanceError.amountBelowReceived(received: received) }
        income.title = title
        income.debtor = draft.debtor.trimmed
        income.amount = draft.amount
        income.expectedDate = DateUtils.startOfDay(draft.expectedDate)
        income.notes = draft.notes.trimmed
        try context.save()
        refreshStatus(incomeID: income.id)
        try repo.save()
    }

    /// Registra la recepción total o parcial de un ingreso pendiente.
    @discardableResult
    func receive(_ income: PendingIncome, amount: Money, accountID: UUID, date: Date = Date(), notes: String = "") throws -> Movement {
        guard income.status == .pending else { throw FinanceError.notPending }
        guard amount.isPositive else { throw FinanceError.invalidAmount }
        guard let account = repo.account(accountID) else { throw FinanceError.accountRequired }
        let pending = outstanding(income)
        guard amount <= pending else { throw FinanceError.exceedsOutstanding(outstanding: pending) }

        let movement = Movement(
            type: .pendingReceipt,
            title: "Cobro: \(income.title)",
            amount: amount,
            date: date,
            accountID: account.id,
            notes: notes.trimmed,
            pendingIncomeID: income.id,
            excludedFromStats: income.isLoan,
            isDemo: income.isDemo
        )
        context.insert(movement)
        try context.save()
        refreshStatus(incomeID: income.id)
        try repo.save()
        return movement
    }

    /// Recalcula el estado según lo recibido. No modifica ingresos cancelados.
    func refreshStatus(incomeID: UUID) {
        guard let income = repo.pendingIncome(incomeID), income.status != .cancelled else { return }
        let receipts = repo.movements.filter { $0.type == .pendingReceipt && $0.pendingIncomeID == incomeID }
        let received = receipts.sum { $0.amount }
        if income.amount.isPositive && received >= income.amount {
            income.status = .received
            income.receivedAt = receipts.map(\.date).max()
        } else {
            income.status = .pending
            income.receivedAt = nil
        }
    }

    func cancel(_ income: PendingIncome, date: Date = Date()) throws {
        guard income.status == .pending else { throw FinanceError.notPending }
        income.status = .cancelled
        income.cancelledAt = date
        try context.save()
    }

    func reactivate(_ income: PendingIncome) throws {
        guard income.status == .cancelled else { return }
        income.status = .pending
        income.cancelledAt = nil
        refreshStatus(incomeID: income.id)
        try context.save()
    }

    /// Elimina el registro y todos sus movimientos vinculados (cobros y préstamo),
    /// como si nunca hubiera existido.
    func delete(_ income: PendingIncome) throws {
        for movement in repo.movements where movement.pendingIncomeID == income.id {
            context.delete(movement)
        }
        context.delete(income)
        try context.save()
    }
}
