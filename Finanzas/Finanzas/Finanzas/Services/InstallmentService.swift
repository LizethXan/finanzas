import Foundation
import SwiftData

struct InstallmentDraft: Equatable {
    var name: String = ""
    var details: String = ""
    var interestType: InstallmentInterestType = .interestFree
    var price: Money = .zero
    var totalToPay: Money = .zero
    var installmentCount: Int = 12
    var purchaseDate: Date = DateUtils.startOfDay(Date())
    var firstPaymentDate: Date = DateUtils.addMonths(1, to: DateUtils.startOfDay(Date()))
    var alreadyPaidCount: Int = 0
    var paymentAccountID: UUID?
    var categoryID: UUID? = DefaultCategories.shopping
    var autoPay: Bool = true
    var notes: String = ""

    /// Total efectivo a pagar: igual al precio si es sin intereses.
    var effectiveTotal: Money {
        interestType == .interestFree ? price : totalToPay
    }
}

/// Resumen calculado de una compra a meses.
struct InstallmentProgress: Equatable {
    var totalToPay: Money
    var paid: Money
    var remaining: Money
    var paidCount: Int
    var pendingCount: Int
    var totalCount: Int
    var nextPayment: (date: Date, amount: Money)?
    var lastDueDate: Date?

    var fraction: Double {
        guard totalToPay.isPositive else { return 0 }
        return min(1, max(0, paid.ratio(to: totalToPay)))
    }

    var isCompleted: Bool { remaining.isZero && pendingCount == 0 }

    static func == (lhs: InstallmentProgress, rhs: InstallmentProgress) -> Bool {
        lhs.totalToPay == rhs.totalToPay && lhs.paid == rhs.paid && lhs.remaining == rhs.remaining &&
            lhs.paidCount == rhs.paidCount && lhs.pendingCount == rhs.pendingCount && lhs.totalCount == rhs.totalCount
    }
}

/// Compras a meses: alta, pagos, abonos a capital y liquidación.
///
/// Tratamiento contable (evita contar dos veces):
/// - La compra no genera un gasto completo al registrarse.
/// - Cada mensualidad pendiente es un compromiso que se descuenta del disponible real.
/// - Al pagarse, la mensualidad se convierte en un gasto real del medio de pago y deja de ser compromiso.
/// - Si el medio de pago es una tarjeta de crédito, el pago aumenta su deuda; esa deuda se liquida
///   después con una transferencia desde una cuenta propia (que no es gasto).
struct InstallmentService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    func validate(_ draft: InstallmentDraft) throws {
        guard !draft.name.trimmed.isEmpty else { throw FinanceError.missingName }
        guard draft.price.isPositive else { throw FinanceError.invalidAmount }
        guard draft.installmentCount >= 1, draft.installmentCount <= 120 else { throw FinanceError.invalidInstallmentCount }
        guard draft.alreadyPaidCount >= 0, draft.alreadyPaidCount < draft.installmentCount else {
            throw FinanceError.invalidOperation("Las mensualidades ya pagadas deben ser menos que el total.")
        }
        if draft.interestType == .withInterest {
            guard draft.totalToPay >= draft.price else { throw FinanceError.invalidTotal }
        }
    }

    @discardableResult
    func create(_ draft: InstallmentDraft, isDemo: Bool = false) throws -> InstallmentPlan {
        try validate(draft)
        let total = draft.effectiveTotal
        let plan = InstallmentPlan(
            name: draft.name.trimmed,
            details: draft.details.trimmed,
            price: draft.price,
            totalToPay: total,
            interestType: draft.interestType,
            installmentCount: draft.installmentCount,
            purchaseDate: draft.purchaseDate,
            firstPaymentDate: draft.firstPaymentDate,
            paymentAccountID: draft.paymentAccountID,
            categoryID: draft.categoryID,
            autoPay: draft.autoPay,
            notes: draft.notes.trimmed,
            isDemo: isDemo
        )
        context.insert(plan)

        let amounts = InstallmentCalculator.schedule(total: total, count: draft.installmentCount)
        for (index, amount) in amounts.enumerated() {
            let number = index + 1
            let payment = ScheduledPayment(
                periodKey: ScheduledPayment.key(planID: plan.id, number: number),
                sourceKind: .installment,
                planID: plan.id,
                installmentNumber: number,
                title: "\(plan.name) \(number)/\(draft.installmentCount)",
                amount: amount,
                dueDate: InstallmentCalculator.dueDate(firstPayment: plan.firstPaymentDate, number: number),
                isDemo: isDemo
            )
            if number <= draft.alreadyPaidCount {
                // Pagada antes de registrar la compra: no mueve saldos, solo refleja el avance.
                payment.status = .paid
                payment.paidExternally = true
                payment.paidAt = payment.dueDate
            }
            context.insert(payment)
        }
        try context.save()
        return plan
    }

    /// Edita datos descriptivos. Las condiciones financieras solo se pueden cambiar si no hay pagos.
    func update(_ plan: InstallmentPlan, with draft: InstallmentDraft) throws {
        try validate(draft)
        plan.name = draft.name.trimmed
        plan.details = draft.details.trimmed
        plan.paymentAccountID = draft.paymentAccountID
        plan.categoryID = draft.categoryID
        plan.autoPay = draft.autoPay
        plan.notes = draft.notes.trimmed
        plan.purchaseDate = draft.purchaseDate

        let payments = repo.payments(forPlan: plan.id)
        let hasPayments = payments.contains { $0.status == .paid }
        let termsChanged = plan.price != draft.price ||
            plan.totalToPay != draft.effectiveTotal ||
            plan.interestType != draft.interestType ||
            plan.originalInstallmentCount != draft.installmentCount ||
            !DateUtils.isSameDay(plan.firstPaymentDate, draft.firstPaymentDate)

        if termsChanged {
            guard !hasPayments else {
                throw FinanceError.invalidOperation("No se pueden cambiar precio, plazo o fechas porque ya hay mensualidades pagadas.")
            }
            plan.price = draft.price
            plan.totalToPay = draft.effectiveTotal
            plan.interestType = draft.interestType
            plan.installmentCount = draft.installmentCount
            plan.originalInstallmentCount = draft.installmentCount
            plan.fixedInstallmentCents = 0
            plan.firstPaymentDate = DateUtils.startOfDay(draft.firstPaymentDate)
            for payment in payments { context.delete(payment) }
            try context.save()
            let amounts = InstallmentCalculator.schedule(total: plan.totalToPay, count: plan.installmentCount)
            for (index, amount) in amounts.enumerated() {
                let number = index + 1
                context.insert(ScheduledPayment(
                    periodKey: ScheduledPayment.key(planID: plan.id, number: number),
                    sourceKind: .installment,
                    planID: plan.id,
                    installmentNumber: number,
                    title: "\(plan.name) \(number)/\(plan.installmentCount)",
                    amount: amount,
                    dueDate: InstallmentCalculator.dueDate(firstPayment: plan.firstPaymentDate, number: number),
                    isDemo: plan.isDemo
                ))
            }
        }
        try context.save()
        reconcile(planID: plan.id)
        try repo.save()
    }

    // MARK: Consultas

    /// Importe efectivamente pagado en un periodo: el del movimiento si existe, o el programado.
    private func paidAmount(of payment: ScheduledPayment, movements: [UUID: Movement]) -> Money {
        if let movement = movements[payment.id] { return movement.amount }
        return payment.amount
    }

    private func movementsByPayment() -> [UUID: Movement] {
        var result: [UUID: Movement] = [:]
        for movement in repo.movements {
            if let paymentID = movement.scheduledPaymentID {
                result[paymentID] = movement
            }
        }
        return result
    }

    func progress(_ plan: InstallmentPlan) -> InstallmentProgress {
        let payments = repo.payments(forPlan: plan.id)
        let movements = movementsByPayment()
        let paid = payments.filter { $0.status == .paid }.sum { paidAmount(of: $0, movements: movements) }
        let pending = payments.filter { $0.status == .pending }.sorted { $0.dueDate < $1.dueDate }
        let regularPaid = payments.filter { $0.status == .paid && $0.installmentNumber > 0 }.count
        let next = pending.first.map { (date: $0.dueDate, amount: $0.amount) }
        let lastDue = payments.filter { $0.installmentNumber > 0 }.map(\.dueDate).max()
        return InstallmentProgress(
            totalToPay: plan.totalToPay,
            paid: paid,
            remaining: pending.sum { $0.amount },
            paidCount: regularPaid,
            pendingCount: pending.count,
            totalCount: regularPaid + pending.count,
            nextPayment: next,
            lastDueDate: lastDue
        )
    }

    // MARK: Recalculo

    /// Recalcula las mensualidades pendientes para que sumen exactamente lo que falta por pagar.
    /// Se ejecuta tras cada pago, edición o eliminación relacionada con el plan.
    func reconcile(planID: UUID) {
        guard let plan = repo.plan(planID) else { return }
        let payments = repo.payments(forPlan: planID)
        let movements = movementsByPayment()
        let paidTotal = payments.filter { $0.status == .paid }.sum { paidAmount(of: $0, movements: movements) }
        let remaining = max(.zero, plan.totalToPay - paidTotal)

        let regular = payments.filter { $0.installmentNumber > 0 }
        let paidNumbers = Set(regular.filter { $0.status == .paid }.map(\.installmentNumber))
        let pendingRegular = regular.filter { $0.status == .pending }

        guard remaining.isPositive else {
            for payment in pendingRegular { context.delete(payment) }
            plan.installmentCount = max(paidNumbers.max() ?? 0, 1)
            return
        }

        let maxPaid = paidNumbers.max() ?? 0
        let count = max(plan.installmentCount, maxPaid)
        var unpaid = (1...max(1, count)).filter { !paidNumbers.contains($0) }
        if unpaid.isEmpty {
            unpaid = [count + 1]
        }

        let distribution = InstallmentCalculator.distribute(
            remaining: remaining,
            unpaidNumbers: unpaid,
            fixedAmount: plan.fixedInstallment
        )
        let assigned = Dictionary(uniqueKeysWithValues: distribution.map { ($0.number, $0.amount) })
        let finalCount = max(maxPaid, distribution.map { $0.number }.max() ?? 0)
        plan.installmentCount = finalCount

        var existingByNumber: [Int: ScheduledPayment] = [:]
        for payment in pendingRegular {
            if assigned[payment.installmentNumber] == nil || existingByNumber[payment.installmentNumber] != nil {
                // Sobra (se redujo el plazo) o está duplicada: se elimina.
                context.delete(payment)
            } else {
                existingByNumber[payment.installmentNumber] = payment
            }
        }

        for (number, amount) in assigned {
            let title = "\(plan.name) \(number)/\(finalCount)"
            let dueDate = InstallmentCalculator.dueDate(firstPayment: plan.firstPaymentDate, number: number)
            if let payment = existingByNumber[number] {
                payment.amount = amount
                payment.dueDate = dueDate
                payment.title = title
            } else {
                context.insert(ScheduledPayment(
                    periodKey: ScheduledPayment.key(planID: plan.id, number: number),
                    sourceKind: .installment,
                    planID: plan.id,
                    installmentNumber: number,
                    title: title,
                    amount: amount,
                    dueDate: dueDate,
                    isDemo: plan.isDemo
                ))
            }
        }
        // Actualiza el título "n/total" de las mensualidades pagadas.
        for payment in regular where payment.status == .paid {
            payment.title = "\(plan.name) \(payment.installmentNumber)/\(finalCount)"
        }
    }

    // MARK: Abonos y liquidación

    /// Abono a capital. Reduce el número de mensualidades (conservando su importe) o el importe
    /// de cada una (conservando el plazo). Si el abono cubre todo el saldo, liquida la compra.
    @discardableResult
    func prepay(_ plan: InstallmentPlan, amount: Money, mode: PrepaymentMode, accountID: UUID, date: Date = Date(), allowInsufficient: Bool = false) throws -> Movement {
        guard amount.isPositive else { throw FinanceError.invalidAmount }
        let current = progress(plan)
        guard current.remaining.isPositive else { throw FinanceError.notPending }
        guard amount <= current.remaining else {
            throw FinanceError.exceedsOutstanding(outstanding: current.remaining)
        }
        guard repo.account(accountID) != nil else { throw FinanceError.accountRequired }
        if !allowInsufficient {
            try LedgerService(context: context).checkFunds(accountID: accountID, amount: amount)
        }

        let isLiquidation = amount == current.remaining
        let extra = ScheduledPayment(
            periodKey: ScheduledPayment.extraKey(planID: plan.id),
            sourceKind: .installment,
            planID: plan.id,
            installmentNumber: 0,
            title: isLiquidation ? "Liquidación: \(plan.name)" : "Abono a capital: \(plan.name)",
            amount: amount,
            dueDate: date,
            isDemo: plan.isDemo
        )
        extra.previousInstallmentCount = plan.installmentCount
        extra.previousFixedCents = plan.fixedInstallmentCents
        extra.status = .paid
        extra.paidAt = date

        let movement = Movement(
            type: .expense,
            title: extra.title,
            amount: amount,
            date: date,
            accountID: accountID,
            categoryID: plan.categoryID,
            scheduledPaymentID: extra.id,
            isDemo: plan.isDemo
        )
        extra.paidMovementID = movement.id

        switch mode {
        case .reduceCount:
            // Conserva el importe de la próxima mensualidad y reduce el plazo.
            let reference = current.nextPayment?.amount ?? plan.originalInstallmentAmount
            plan.fixedInstallmentCents = reference.cents
        case .reduceAmount:
            plan.fixedInstallmentCents = 0
        }

        context.insert(extra)
        context.insert(movement)
        try context.save()
        reconcile(planID: plan.id)
        try repo.save()
        return movement
    }

    /// Liquida el saldo restante en un solo pago.
    @discardableResult
    func liquidate(_ plan: InstallmentPlan, accountID: UUID, date: Date = Date(), allowInsufficient: Bool = false) throws -> Movement {
        let remaining = progress(plan).remaining
        return try prepay(plan, amount: remaining, mode: .reduceCount, accountID: accountID, date: date, allowInsufficient: allowInsufficient)
    }

    /// Elimina la compra y sus mensualidades. Los movimientos de pagos realizados se conservan.
    func delete(_ plan: InstallmentPlan) throws {
        let payments = repo.payments(forPlan: plan.id)
        let ids = Set(payments.map(\.id))
        for movement in repo.movements {
            if let paymentID = movement.scheduledPaymentID, ids.contains(paymentID) {
                movement.scheduledPaymentID = nil
            }
        }
        for payment in payments { context.delete(payment) }
        context.delete(plan)
        try context.save()
    }
}
