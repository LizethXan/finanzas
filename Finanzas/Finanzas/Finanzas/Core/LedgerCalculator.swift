import Foundation

// MARK: - Protocolos que desacoplan los cálculos de la base de datos

/// Los cálculos financieros trabajan con estos protocolos. Los modelos de SwiftData los
/// implementan, y las pruebas pueden usar estructuras simples.
protocol LedgerAccount {
    var id: UUID { get }
    var kind: AccountKind { get }
    var includeDebtInAvailable: Bool { get }
    var creditLimit: Money { get }
}

protocol LedgerMovement {
    var id: UUID { get }
    var type: MovementType { get }
    /// Importe positivo. En ajustes es el cambio con signo.
    var amount: Money { get }
    var date: Date { get }
    var accountID: UUID? { get }
    var toAccountID: UUID? { get }
    var categoryID: UUID? { get }
    var pendingIncomeID: UUID? { get }
    var excludedFromStats: Bool { get }
}

protocol LedgerPendingIncome {
    var id: UUID { get }
    var amount: Money { get }
    var status: PendingIncomeStatus { get }
    var expectedDate: Date { get }
    var createdAt: Date { get }
}

protocol LedgerPayment {
    var id: UUID { get }
    var sourceKind: CommitmentKind { get }
    var amount: Money { get }
    var dueDate: Date { get }
    var status: PaymentStatus { get }
    var planID: UUID? { get }
}

// MARK: - Resultados

/// Desglose de compromisos pendientes por origen.
struct CommitmentBreakdown: Equatable, Sendable {
    var subscriptions: Money = .zero
    var recurring: Money = .zero
    var oneTime: Money = .zero
    var installments: Money = .zero

    var total: Money { subscriptions + recurring + oneTime + installments }

    func amount(for kind: CommitmentKind) -> Money {
        switch kind {
        case .subscription: return subscriptions
        case .recurring: return recurring
        case .oneTime: return oneTime
        case .installment: return installments
        }
    }

    mutating func add(_ amount: Money, to kind: CommitmentKind) {
        switch kind {
        case .subscription: subscriptions += amount
        case .recurring: recurring += amount
        case .oneTime: oneTime += amount
        case .installment: installments += amount
        }
    }
}

/// Fotografía de la situación financiera.
struct FinanceOverview: Equatable, Sendable {
    /// Dinero en efectivo.
    var cash: Money = .zero
    /// Dinero propio en tarjetas de débito y cuentas bancarias.
    var accounts: Money = .zero
    /// Ingresos pendientes de recibir (incluye retrasados).
    var pendingIncome: Money = .zero
    /// Parte de los ingresos pendientes que ya está retrasada.
    var overduePendingIncome: Money = .zero
    /// Deuda total en tarjetas de crédito (informativa).
    var creditDebt: Money = .zero
    /// Deuda de tarjetas configuradas para descontarse del disponible real.
    var creditDebtInAvailable: Money = .zero
    /// Compromisos pendientes por origen.
    var commitments = CommitmentBreakdown()

    /// SALDO TOTAL (Inicio) = Efectivo + Tarjetas + Ingresos pendientes.
    var totalBalance: Money { cash + accounts + pendingIncome }

    /// Dinero efectivamente recibido: efectivo + cuentas con dinero propio.
    var realMoney: Money { cash + accounts }

    /// DISPONIBLE REAL = Efectivo + Cuentas propias − Compromisos pendientes − Deuda de crédito configurada.
    /// Nunca incluye ingresos pendientes.
    var availableReal: Money { realMoney - commitments.total - creditDebtInAvailable }

    /// Total que se descuenta del dinero real para obtener el disponible.
    var totalDeductions: Money { commitments.total + creditDebtInAvailable }
}

// MARK: - Calculadora

enum LedgerCalculator {
    /// Saldo con signo de cada cuenta. Para tarjetas de crédito, un saldo negativo es deuda.
    static func balances<M: LedgerMovement>(_ movements: [M]) -> [UUID: Money] {
        var result: [UUID: Money] = [:]
        for movement in movements {
            switch movement.type {
            case .income, .pendingReceipt, .adjustment:
                if let account = movement.accountID {
                    result[account, default: .zero] += movement.amount
                }
            case .expense, .loan:
                if let account = movement.accountID {
                    result[account, default: .zero] -= movement.amount
                }
            case .transfer:
                if let source = movement.accountID {
                    result[source, default: .zero] -= movement.amount
                }
                if let destination = movement.toAccountID {
                    result[destination, default: .zero] += movement.amount
                }
            }
        }
        return result
    }

    /// Cambio que un movimiento produce en una cuenta específica.
    static func effect<M: LedgerMovement>(of movement: M, on accountID: UUID) -> Money {
        var delta = Money.zero
        switch movement.type {
        case .income, .pendingReceipt, .adjustment:
            if movement.accountID == accountID { delta += movement.amount }
        case .expense, .loan:
            if movement.accountID == accountID { delta -= movement.amount }
        case .transfer:
            if movement.accountID == accountID { delta -= movement.amount }
            if movement.toAccountID == accountID { delta += movement.amount }
        }
        return delta
    }

    /// Importe recibido de cada ingreso pendiente.
    static func receivedByPendingIncome<M: LedgerMovement>(_ movements: [M]) -> [UUID: Money] {
        var result: [UUID: Money] = [:]
        for movement in movements where movement.type == .pendingReceipt {
            if let incomeID = movement.pendingIncomeID {
                result[incomeID, default: .zero] += movement.amount
            }
        }
        return result
    }

    /// Lo que falta por recibir de un ingreso pendiente. Cancelados y recibidos valen cero.
    static func outstanding(amount: Money, received: Money, status: PendingIncomeStatus) -> Money {
        guard status == .pending else { return .zero }
        return max(.zero, amount - received)
    }

    /// Deuda de una tarjeta de crédito a partir de su saldo con signo.
    static func creditDebt(fromBalance balance: Money) -> Money {
        balance.isNegative ? -balance : .zero
    }

    /// Compromisos pendientes que se descuentan del disponible real.
    static func commitments<P: LedgerPayment>(_ payments: [P], today: Date, installmentMode: InstallmentCommitmentMode) -> CommitmentBreakdown {
        var breakdown = CommitmentBreakdown()
        let pending = payments.filter { $0.status == .pending }
        let todayStart = DateUtils.startOfDay(today)

        var nextInstallmentByPlan: [UUID: UUID] = [:]
        if installmentMode == .nextOnly {
            let futureInstallments = pending
                .filter { $0.sourceKind == .installment && DateUtils.startOfDay($0.dueDate) > todayStart }
                .sorted { $0.dueDate < $1.dueDate }
            for payment in futureInstallments {
                guard let plan = payment.planID, nextInstallmentByPlan[plan] == nil else { continue }
                nextInstallmentByPlan[plan] = payment.id
            }
        }

        for payment in pending {
            if payment.sourceKind == .installment && installmentMode == .nextOnly {
                let isDue = DateUtils.startOfDay(payment.dueDate) <= todayStart
                let isNext = payment.planID.map { nextInstallmentByPlan[$0] == payment.id } ?? true
                guard isDue || isNext else { continue }
            }
            breakdown.add(payment.amount, to: payment.sourceKind)
        }
        return breakdown
    }

    /// Calcula la situación financiera completa.
    static func overview<A: LedgerAccount, M: LedgerMovement, I: LedgerPendingIncome, P: LedgerPayment>(
        accounts: [A],
        movements: [M],
        pendingIncomes: [I],
        payments: [P],
        today: Date,
        installmentMode: InstallmentCommitmentMode = .allRemaining
    ) -> FinanceOverview {
        var result = FinanceOverview()
        let balanceMap = balances(movements)

        for account in accounts {
            let balance = balanceMap[account.id] ?? .zero
            switch account.kind {
            case .cash:
                result.cash += balance
            case .debit, .bank:
                result.accounts += balance
            case .credit:
                // El límite de crédito nunca se suma. Solo se registra la deuda.
                let debt = creditDebt(fromBalance: balance)
                result.creditDebt += debt
                if account.includeDebtInAvailable {
                    result.creditDebtInAvailable += debt
                }
            }
        }

        let received = receivedByPendingIncome(movements)
        for income in pendingIncomes {
            let outstandingAmount = outstanding(amount: income.amount, received: received[income.id] ?? .zero, status: income.status)
            result.pendingIncome += outstandingAmount
            let display = PendingIncomeDisplayStatus.from(status: income.status, expectedDate: income.expectedDate, today: today)
            if display == .overdue {
                result.overduePendingIncome += outstandingAmount
            }
        }

        result.commitments = commitments(payments, today: today, installmentMode: installmentMode)
        return result
    }
}
