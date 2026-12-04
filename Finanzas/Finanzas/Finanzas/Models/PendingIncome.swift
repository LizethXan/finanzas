import Foundation
import SwiftData

/// Dinero que me deben o que espero recibir.
///
/// Lo recibido no se guarda aquí: se calcula a partir de los movimientos de tipo
/// "cobro de pendiente" vinculados. Así nunca se cuenta un ingreso dos veces y
/// eliminar un cobro devuelve automáticamente el importe a pendiente.
@Model
final class PendingIncome {
    var id: UUID = UUID()
    var title: String = ""
    var debtor: String = ""
    var amountCents: Int64 = 0
    /// Fecha en que se registró.
    var createdAt: Date = Date()
    /// Fecha estimada de recepción.
    var expectedDate: Date = Date()
    var statusRaw: String = PendingIncomeStatus.pending.rawValue
    var notes: String = ""
    /// Si es un préstamo que salió de una de mis cuentas.
    var isLoan: Bool = false
    var loanAccountID: UUID?
    var receivedAt: Date?
    var cancelledAt: Date?
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        title: String,
        debtor: String,
        amount: Money,
        createdAt: Date = Date(),
        expectedDate: Date,
        notes: String = "",
        isLoan: Bool = false,
        loanAccountID: UUID? = nil,
        isDemo: Bool = false
    ) {
        self.id = id
        self.title = title
        self.debtor = debtor
        self.amountCents = amount.cents
        self.createdAt = createdAt
        self.expectedDate = expectedDate
        self.statusRaw = PendingIncomeStatus.pending.rawValue
        self.notes = notes
        self.isLoan = isLoan
        self.loanAccountID = loanAccountID
        self.isDemo = isDemo
    }

    var status: PendingIncomeStatus {
        get { PendingIncomeStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var amount: Money {
        get { Money(cents: amountCents) }
        set { amountCents = newValue.cents }
    }

    func displayStatus(today: Date = Date()) -> PendingIncomeDisplayStatus {
        PendingIncomeDisplayStatus.from(status: status, expectedDate: expectedDate, today: today)
    }
}

extension PendingIncome: LedgerPendingIncome {}
