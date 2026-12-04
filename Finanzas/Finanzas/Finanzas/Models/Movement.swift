import Foundation
import SwiftData

/// Movimiento financiero: ingreso, gasto, transferencia, ajuste, cobro de pendiente o préstamo.
@Model
final class Movement {
    var id: UUID = UUID()
    var title: String = ""
    /// Importe en centavos. Positivo, salvo en ajustes, donde lleva signo.
    var amountCents: Int64 = 0
    var date: Date = Date()
    var typeRaw: String = MovementType.expense.rawValue
    /// Cuenta afectada (origen en gastos y transferencias, destino en ingresos).
    var accountID: UUID?
    /// Cuenta destino en transferencias.
    var toAccountID: UUID?
    var categoryID: UUID?
    var notes: String = ""
    /// Ingreso pendiente relacionado (cobros y préstamos).
    var pendingIncomeID: UUID?
    /// Periodo de pago que este movimiento liquidó.
    var scheduledPaymentID: UUID?
    /// Se excluye de las estadísticas de ingresos y gastos (préstamos y su devolución).
    var excludedFromStats: Bool = false
    var createdAt: Date = Date()
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        type: MovementType,
        title: String,
        amount: Money,
        date: Date = Date(),
        accountID: UUID?,
        toAccountID: UUID? = nil,
        categoryID: UUID? = nil,
        notes: String = "",
        pendingIncomeID: UUID? = nil,
        scheduledPaymentID: UUID? = nil,
        excludedFromStats: Bool = false,
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.typeRaw = type.rawValue
        self.title = title
        self.amountCents = amount.cents
        self.date = date
        self.accountID = accountID
        self.toAccountID = toAccountID
        self.categoryID = categoryID
        self.notes = notes
        self.pendingIncomeID = pendingIncomeID
        self.scheduledPaymentID = scheduledPaymentID
        self.excludedFromStats = excludedFromStats
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var type: MovementType {
        get { MovementType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var amount: Money {
        get { Money(cents: amountCents) }
        set { amountCents = newValue.cents }
    }

    /// Indica si el movimiento proviene de un proceso (pago programado o ingreso pendiente).
    var isLinked: Bool { scheduledPaymentID != nil || pendingIncomeID != nil }
}

extension Movement: LedgerMovement {}
