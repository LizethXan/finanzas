import Foundation
import SwiftData

/// Resultado de revisar los vencimientos al abrir la app.
struct DueProcessingResult: Equatable {
    var autoPaid: [UUID] = []
    var needsConfirmation: [UUID] = []
    var insufficientFunds: [UUID] = []
}

/// Pagos de compromisos (suscripciones, gastos recurrentes y mensualidades).
///
/// Cuando un periodo se paga:
/// 1. Se verifica que siga pendiente y que no exista ya un movimiento para él.
/// 2. Si no hay saldo suficiente, se lanza un error para pedir confirmación al usuario.
/// 3. Se crea el gasto en movimientos (descuenta del medio de pago).
/// 4. El periodo se marca como pagado y deja de contar como compromiso.
/// El disponible real no cambia: el compromiso se convirtió en un gasto realizado.
struct PaymentService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    /// Medio de pago configurado para el periodo.
    func defaultAccountID(for payment: ScheduledPayment) -> UUID? {
        if let obligation = repo.obligation(payment.obligationID) { return obligation.paymentAccountID }
        if let plan = repo.plan(payment.planID) { return plan.paymentAccountID }
        return nil
    }

    func categoryID(for payment: ScheduledPayment) -> UUID? {
        if let obligation = repo.obligation(payment.obligationID) { return obligation.categoryID }
        if let plan = repo.plan(payment.planID) { return plan.categoryID }
        return nil
    }

    func isAutoPay(_ payment: ScheduledPayment) -> Bool {
        if let obligation = repo.obligation(payment.obligationID) { return obligation.autoPay }
        if let plan = repo.plan(payment.planID) { return plan.autoPay }
        return false
    }

    /// Registra el pago de un periodo.
    @discardableResult
    func pay(_ payment: ScheduledPayment, accountID: UUID?, amount: Money? = nil, date: Date = Date(), allowInsufficient: Bool = false) throws -> Movement {
        guard payment.status == .pending else { throw FinanceError.alreadyPaid }
        guard !repo.movements.contains(where: { $0.scheduledPaymentID == payment.id }) else {
            throw FinanceError.alreadyPaid
        }
        let finalAmount = amount ?? payment.amount
        guard finalAmount.isPositive else { throw FinanceError.invalidAmount }
        guard let accountID, repo.account(accountID) != nil else { throw FinanceError.accountRequired }
        if !allowInsufficient {
            try LedgerService(context: context).checkFunds(accountID: accountID, amount: finalAmount)
        }

        let movement = Movement(
            type: .expense,
            title: payment.title,
            amount: finalAmount,
            date: date,
            accountID: accountID,
            categoryID: categoryID(for: payment),
            scheduledPaymentID: payment.id,
            isDemo: payment.isDemo
        )
        context.insert(movement)
        payment.status = .paid
        payment.paidAt = date
        payment.paidMovementID = movement.id
        try context.save()

        if payment.sourceKind == .installment, let planID = payment.planID {
            InstallmentService(context: context).reconcile(planID: planID)
            try repo.save()
        }
        return movement
    }

    /// Omite un periodo (por ejemplo, un mes en que no se cobró). No aplica a mensualidades.
    func skip(_ payment: ScheduledPayment) throws {
        guard payment.status == .pending else { throw FinanceError.notPending }
        guard payment.sourceKind != .installment else {
            throw FinanceError.invalidOperation("Las mensualidades no se pueden omitir. Usa un abono o liquidación.")
        }
        payment.status = .skipped
        try context.save()
    }

    /// Restaura un periodo omitido.
    func restore(_ payment: ScheduledPayment) throws {
        guard payment.status == .skipped else { return }
        payment.status = .pending
        try context.save()
    }

    /// Revisa los vencimientos. Se ejecuta al abrir la app y al volver a primer plano, porque iOS
    /// no garantiza ejecutar código en segundo plano a la hora exacta del vencimiento.
    ///
    /// - Genera los periodos que falten (sin duplicar).
    /// - Paga automáticamente los periodos vencidos con pago automático y saldo suficiente,
    ///   usando como fecha la de vencimiento.
    /// - Deja pendientes de confirmación los demás.
    /// Ejecutarlo varias veces es seguro: un periodo pagado nunca se vuelve a pagar.
    @discardableResult
    func processDuePayments(today: Date = Date()) -> DueProcessingResult {
        var result = DueProcessingResult()
        ObligationService(context: context).syncAll(today: today)
        try? repo.save()

        let todayStart = DateUtils.startOfDay(today)
        let due = repo.payments
            .filter { $0.status == .pending && $0.dueDate <= todayStart }
            .sorted { $0.dueDate < $1.dueDate }

        for payment in due {
            guard isAutoPay(payment), let accountID = defaultAccountID(for: payment) else {
                result.needsConfirmation.append(payment.id)
                continue
            }
            do {
                try pay(payment, accountID: accountID, date: payment.dueDate)
                result.autoPaid.append(payment.id)
            } catch FinanceError.insufficientFunds {
                result.insufficientFunds.append(payment.id)
                result.needsConfirmation.append(payment.id)
            } catch {
                result.needsConfirmation.append(payment.id)
            }
        }
        // Al pagar un periodo puede corresponder generar el siguiente.
        ObligationService(context: context).syncAll(today: today)
        try? repo.save()
        return result
    }

    /// Periodos vencidos que esperan confirmación del usuario.
    func awaitingConfirmation(today: Date = Date()) -> [ScheduledPayment] {
        let todayStart = DateUtils.startOfDay(today)
        return repo.payments
            .filter { $0.status == .pending && $0.dueDate <= todayStart }
            .sorted { $0.dueDate < $1.dueDate }
    }
}
