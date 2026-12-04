import Foundation
import SwiftData

/// Efectivo, tarjeta de débito, cuenta bancaria o tarjeta de crédito.
///
/// El saldo no se guarda: se calcula sumando sus movimientos. Así, editar o eliminar
/// cualquier movimiento recalcula automáticamente el saldo sin riesgo de desajustes.
@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = AccountKind.debit.rawValue
    var institution: String = ""
    var colorIndex: Int = 0
    var creditLimitCents: Int64 = 0
    /// Solo tarjetas de crédito: si la deuda actual se descuenta del disponible real.
    var includeDebtInAvailable: Bool = true
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        institution: String = "",
        colorIndex: Int = 0,
        creditLimit: Money = .zero,
        includeDebtInAvailable: Bool = true,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.institution = institution
        self.colorIndex = colorIndex
        self.creditLimitCents = creditLimit.cents
        self.includeDebtInAvailable = includeDebtInAvailable
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .debit }
        set { kindRaw = newValue.rawValue }
    }

    var creditLimit: Money {
        get { Money(cents: creditLimitCents) }
        set { creditLimitCents = newValue.cents }
    }
}

extension Account: LedgerAccount {}
