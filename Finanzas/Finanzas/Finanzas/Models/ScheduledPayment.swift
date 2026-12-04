import Foundation
import SwiftData

/// Un periodo de pago concreto de una suscripción, gasto recurrente o mensualidad.
///
/// Cada periodo tiene un identificador único (`id`) y una clave determinista
/// (`periodKey`) formada por la obligación y la fecha. Antes de crear un periodo se
/// comprueba que la clave no exista, y antes de pagarlo se comprueba que siga pendiente
/// y que no haya un movimiento vinculado: así un pago nunca se registra dos veces.
@Model
final class ScheduledPayment {
    var id: UUID = UUID()
    var periodKey: String = ""
    var sourceKindRaw: String = CommitmentKind.recurring.rawValue
    var obligationID: UUID?
    var planID: UUID?
    /// Número de mensualidad (1...n). 0 indica un abono a capital o liquidación.
    var installmentNumber: Int = 0
    var title: String = ""
    var amountCents: Int64 = 0
    var dueDate: Date = Date()
    var statusRaw: String = PaymentStatus.pending.rawValue
    var paidAt: Date?
    var paidMovementID: UUID?
    /// Pagado antes de registrar la compra en la app (sin movimiento asociado).
    var paidExternally: Bool = false
    /// Para abonos: valores del plan antes del abono, para poder revertirlo.
    var previousInstallmentCount: Int = 0
    var previousFixedCents: Int64 = 0
    var createdAt: Date = Date()
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        periodKey: String,
        sourceKind: CommitmentKind,
        obligationID: UUID? = nil,
        planID: UUID? = nil,
        installmentNumber: Int = 0,
        title: String,
        amount: Money,
        dueDate: Date,
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.periodKey = periodKey
        self.sourceKindRaw = sourceKind.rawValue
        self.obligationID = obligationID
        self.planID = planID
        self.installmentNumber = installmentNumber
        self.title = title
        self.amountCents = amount.cents
        self.dueDate = DateUtils.startOfDay(dueDate)
        self.statusRaw = PaymentStatus.pending.rawValue
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var sourceKind: CommitmentKind {
        get { CommitmentKind(rawValue: sourceKindRaw) ?? .recurring }
        set { sourceKindRaw = newValue.rawValue }
    }

    var status: PaymentStatus {
        get { PaymentStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var amount: Money {
        get { Money(cents: amountCents) }
        set { amountCents = newValue.cents }
    }

    var isExtraPayment: Bool { sourceKind == .installment && installmentNumber == 0 }

    func isDue(today: Date = Date()) -> Bool {
        status == .pending && DateUtils.startOfDay(dueDate) <= DateUtils.startOfDay(today)
    }

    static func key(obligationID: UUID, dueDate: Date) -> String {
        "obligation|\(obligationID.uuidString)|\(DateUtils.dayKey(dueDate))"
    }

    static func key(planID: UUID, number: Int) -> String {
        "plan|\(planID.uuidString)|\(number)"
    }

    static func extraKey(planID: UUID) -> String {
        "plan|\(planID.uuidString)|extra|\(UUID().uuidString)"
    }
}

extension ScheduledPayment: LedgerPayment {}
