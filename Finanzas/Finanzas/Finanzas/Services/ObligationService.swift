import Foundation
import SwiftData

struct ObligationDraft: Equatable {
    var kind: ObligationKind = .recurring
    var name: String = ""
    var amount: Money = .zero
    var frequency: Frequency = .monthly
    var customInterval: Int = 1
    var customUnit: CustomUnit = .months
    var anchorDate: Date = DateUtils.startOfDay(Date())
    var startDate: Date = DateUtils.startOfDay(Date())
    var hasEndDate: Bool = false
    var endDate: Date = DateUtils.addMonths(12, to: DateUtils.startOfDay(Date()))
    var paymentAccountID: UUID?
    var categoryID: UUID?
    var autoPay: Bool = false
    var notes: String = ""

    init(kind: ObligationKind = .recurring) {
        self.kind = kind
        self.autoPay = kind == .subscription
        self.categoryID = kind == .subscription ? DefaultCategories.subscriptions : DefaultCategories.services
    }

    init(obligation: Obligation) {
        kind = obligation.kind
        name = obligation.name
        amount = obligation.amount
        frequency = obligation.frequency
        customInterval = obligation.customInterval
        customUnit = obligation.customUnit
        anchorDate = obligation.anchorDate
        startDate = obligation.startDate
        hasEndDate = obligation.endDate != nil
        endDate = obligation.endDate ?? DateUtils.addMonths(12, to: obligation.anchorDate)
        paymentAccountID = obligation.paymentAccountID
        categoryID = obligation.categoryID
        autoPay = obligation.autoPay
        notes = obligation.notes
    }
}

/// Gastos recurrentes y suscripciones: alta, edición, pausa, cancelación y generación de periodos.
struct ObligationService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    /// Nombre de otra obligación (del otro tipo) con el mismo nombre, para advertir duplicados.
    func duplicateName(for name: String, kind: ObligationKind, excluding id: UUID? = nil) -> Obligation? {
        let target = name.trimmed.lowercased()
        guard !target.isEmpty else { return nil }
        return repo.obligations.first {
            $0.id != id && $0.status != .cancelled && $0.name.trimmed.lowercased() == target
        }
    }

    @discardableResult
    func create(_ draft: ObligationDraft, today: Date = Date(), isDemo: Bool = false) throws -> Obligation {
        try validate(draft)
        let obligation = Obligation(
            name: draft.name.trimmed,
            kind: draft.kind,
            amount: draft.amount,
            frequency: draft.frequency,
            customInterval: max(1, draft.customInterval),
            customUnit: draft.customUnit,
            anchorDate: draft.anchorDate,
            startDate: draft.startDate,
            endDate: draft.hasEndDate ? DateUtils.startOfDay(draft.endDate) : nil,
            paymentAccountID: draft.paymentAccountID,
            categoryID: draft.categoryID,
            autoPay: draft.autoPay,
            notes: draft.notes.trimmed,
            isDemo: isDemo
        )
        // Si la fecha de pago indicada ya pasó, solo se genera el periodo más reciente
        // (el actual), no todo el historial anterior.
        let todayStart = DateUtils.startOfDay(today)
        if obligation.anchorDate < todayStart {
            let past = obligation.rule.occurrences(from: obligation.anchorDate, to: DateUtils.addDays(1, to: todayStart))
            obligation.generationFloor = past.last
        }
        context.insert(obligation)
        try context.save()
        sync(obligation, today: today)
        try repo.save()
        return obligation
    }

    func validate(_ draft: ObligationDraft) throws {
        guard !draft.name.trimmed.isEmpty else { throw FinanceError.missingName }
        guard draft.amount.isPositive else { throw FinanceError.invalidAmount }
        if draft.hasEndDate && DateUtils.startOfDay(draft.endDate) < DateUtils.startOfDay(draft.anchorDate) {
            throw FinanceError.invalidOperation("La fecha de finalización debe ser posterior a la fecha de pago.")
        }
    }

    /// Edita la obligación. Si cambia el calendario, se eliminan los periodos pendientes futuros
    /// y se generan de nuevo desde hoy, sin crear periodos vencidos ni duplicados.
    func update(_ obligation: Obligation, with draft: ObligationDraft, today: Date = Date()) throws {
        try validate(draft)
        let newEnd = draft.hasEndDate ? DateUtils.startOfDay(draft.endDate) : nil
        let scheduleChanged =
            obligation.frequency != draft.frequency ||
            obligation.customInterval != max(1, draft.customInterval) ||
            obligation.customUnit != draft.customUnit ||
            !DateUtils.isSameDay(obligation.anchorDate, draft.anchorDate) ||
            obligation.endDate != newEnd

        obligation.name = draft.name.trimmed
        obligation.kind = draft.kind
        obligation.amount = draft.amount
        obligation.frequency = draft.frequency
        obligation.customInterval = max(1, draft.customInterval)
        obligation.customUnit = draft.customUnit
        obligation.anchorDate = DateUtils.startOfDay(draft.anchorDate)
        obligation.startDate = draft.startDate
        obligation.endDate = newEnd
        obligation.paymentAccountID = draft.paymentAccountID
        obligation.categoryID = draft.categoryID
        obligation.autoPay = draft.autoPay
        obligation.notes = draft.notes.trimmed

        let todayStart = DateUtils.startOfDay(today)
        for payment in repo.payments(forObligation: obligation.id) where payment.status == .pending {
            if scheduleChanged && payment.dueDate >= todayStart {
                context.delete(payment)
            } else {
                payment.title = obligation.name
                payment.amount = obligation.amount
                payment.sourceKind = obligation.commitmentKind
            }
        }
        if scheduleChanged {
            obligation.generationFloor = max(todayStart, obligation.anchorDate)
        }
        try context.save()
        sync(obligation, today: today)
        try repo.save()
    }

    /// Pausa: deja de generar periodos y retira los pendientes que aún no vencen.
    func pause(_ obligation: Obligation, today: Date = Date()) throws {
        guard obligation.status == .active else { return }
        obligation.status = .paused
        removeFuturePending(obligation, today: today)
        try context.save()
    }

    /// Reanuda desde hoy. Los periodos del tiempo en pausa no se generan.
    func resume(_ obligation: Obligation, today: Date = Date()) throws {
        guard obligation.status == .paused else { return }
        obligation.status = .active
        obligation.generationFloor = DateUtils.startOfDay(today)
        try context.save()
        sync(obligation, today: today)
        try repo.save()
    }

    func cancel(_ obligation: Obligation, today: Date = Date()) throws {
        guard obligation.status != .cancelled else { return }
        obligation.status = .cancelled
        obligation.cancelledAt = today
        removeFuturePending(obligation, today: today)
        try context.save()
    }

    /// Elimina la obligación y sus periodos. Los movimientos de pagos ya realizados se conservan
    /// en el historial (sin vínculo).
    func delete(_ obligation: Obligation) throws {
        let payments = repo.payments(forObligation: obligation.id)
        let paymentIDs = Set(payments.map(\.id))
        for movement in repo.movements {
            if let paymentID = movement.scheduledPaymentID, paymentIDs.contains(paymentID) {
                movement.scheduledPaymentID = nil
            }
        }
        for payment in payments {
            context.delete(payment)
        }
        context.delete(obligation)
        try context.save()
    }

    private func removeFuturePending(_ obligation: Obligation, today: Date) {
        let todayStart = DateUtils.startOfDay(today)
        for payment in repo.payments(forObligation: obligation.id) where payment.status == .pending && payment.dueDate > todayStart {
            context.delete(payment)
        }
    }

    /// Genera los periodos que falten. Nunca duplica: cada periodo tiene una clave única
    /// (obligación + fecha) que se verifica antes de insertar.
    func sync(_ obligation: Obligation, today: Date = Date()) {
        guard obligation.status == .active else { return }
        let existing = repo.payments(forObligation: obligation.id)
        let existingKeys = Set(existing.map(\.periodKey))
        let dates = RecurrenceEngine.missingDueDates(
            rule: obligation.rule,
            floor: obligation.generationFloor,
            existing: existing.map(\.dueDate),
            today: today
        )
        for date in dates {
            let key = ScheduledPayment.key(obligationID: obligation.id, dueDate: date)
            guard !existingKeys.contains(key) else { continue }
            let payment = ScheduledPayment(
                periodKey: key,
                sourceKind: obligation.commitmentKind,
                obligationID: obligation.id,
                title: obligation.name,
                amount: obligation.amount,
                dueDate: date,
                isDemo: obligation.isDemo
            )
            context.insert(payment)
        }
    }

    func syncAll(today: Date = Date()) {
        for obligation in repo.obligations where obligation.status == .active {
            sync(obligation, today: today)
        }
    }

    /// Siguiente periodo pendiente de la obligación.
    func nextPending(_ obligation: Obligation) -> ScheduledPayment? {
        repo.payments(forObligation: obligation.id).first { $0.status == .pending }
    }
}
