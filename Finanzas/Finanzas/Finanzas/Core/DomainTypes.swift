import Foundation

/// Tipo de cuenta o medio de pago.
enum AccountKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case cash
    case debit
    case bank
    case credit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cash: return "Efectivo"
        case .debit: return "Tarjeta de débito"
        case .bank: return "Cuenta bancaria"
        case .credit: return "Tarjeta de crédito"
        }
    }

    var icon: String {
        switch self {
        case .cash: return "banknote"
        case .debit: return "creditcard"
        case .bank: return "building.columns"
        case .credit: return "creditcard.and.123"
        }
    }

    /// El saldo de la cuenta es dinero propio. Las tarjetas de crédito nunca lo son:
    /// su límite no se suma y su saldo representa deuda.
    var isOwnMoney: Bool { self != .credit }
}

/// Tipo de movimiento.
enum MovementType: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Ingreso recibido (suma al medio de pago).
    case income
    /// Gasto (resta del medio de pago; en crédito aumenta la deuda).
    case expense
    /// Transferencia interna (no es ingreso ni gasto).
    case transfer
    /// Ajuste de saldo (importe con signo; no es ingreso ni gasto).
    case adjustment
    /// Recepción total o parcial de un ingreso pendiente.
    case pendingReceipt
    /// Dinero prestado que sale de una cuenta y queda como ingreso pendiente.
    case loan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: return "Ingreso"
        case .expense: return "Gasto"
        case .transfer: return "Transferencia"
        case .adjustment: return "Ajuste de saldo"
        case .pendingReceipt: return "Cobro de pendiente"
        case .loan: return "Préstamo otorgado"
        }
    }

    var icon: String {
        switch self {
        case .income: return "arrow.down.left"
        case .expense: return "arrow.up.right"
        case .transfer: return "arrow.left.arrow.right"
        case .adjustment: return "slider.horizontal.3"
        case .pendingReceipt: return "tray.and.arrow.down"
        case .loan: return "person.badge.clock"
        }
    }

    /// Tipos que el usuario puede capturar directamente desde el formulario de movimientos.
    static let userCreatable: [MovementType] = [.expense, .income, .transfer]
}

/// Estado guardado de un ingreso pendiente.
enum PendingIncomeStatus: String, CaseIterable, Codable, Sendable {
    case pending
    case received
    case cancelled
}

/// Estado mostrado de un ingreso pendiente (incluye "retrasado", que se deriva de la fecha).
enum PendingIncomeDisplayStatus: String, Sendable {
    case pending
    case overdue
    case received
    case cancelled

    var title: String {
        switch self {
        case .pending: return "Pendiente"
        case .overdue: return "Retrasado"
        case .received: return "Recibido"
        case .cancelled: return "Cancelado"
        }
    }

    static func from(status: PendingIncomeStatus, expectedDate: Date, today: Date) -> PendingIncomeDisplayStatus {
        switch status {
        case .received: return .received
        case .cancelled: return .cancelled
        case .pending:
            return DateUtils.startOfDay(expectedDate) < DateUtils.startOfDay(today) ? .overdue : .pending
        }
    }
}

/// Clase de obligación periódica.
enum ObligationKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case recurring
    case subscription

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recurring: return "Gasto recurrente"
        case .subscription: return "Suscripción"
        }
    }
}

/// Estado de una obligación periódica.
enum ObligationStatus: String, CaseIterable, Codable, Sendable {
    case active
    case paused
    case cancelled

    var title: String {
        switch self {
        case .active: return "Activa"
        case .paused: return "En pausa"
        case .cancelled: return "Cancelada"
        }
    }
}

/// Origen de un compromiso (periodo de pago).
enum CommitmentKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case subscription
    case recurring
    case oneTime
    case installment

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subscription: return "Suscripciones"
        case .recurring: return "Gastos recurrentes"
        case .oneTime: return "Otros pagos programados"
        case .installment: return "Compras a meses"
        }
    }

    var icon: String {
        switch self {
        case .subscription: return "repeat"
        case .recurring: return "arrow.triangle.2.circlepath"
        case .oneTime: return "calendar"
        case .installment: return "square.stack.3d.up"
        }
    }
}

/// Estado de un periodo de pago.
enum PaymentStatus: String, CaseIterable, Codable, Sendable {
    case pending
    case paid
    case skipped

    var title: String {
        switch self {
        case .pending: return "Pendiente"
        case .paid: return "Pagado"
        case .skipped: return "Omitido"
        }
    }
}

/// Tipo de compra a meses.
enum InstallmentInterestType: String, CaseIterable, Codable, Identifiable, Sendable {
    case interestFree
    case withInterest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .interestFree: return "Sin intereses"
        case .withInterest: return "Con intereses"
        }
    }
}

/// Cómo se reflejan las compras a meses en el disponible real.
enum InstallmentCommitmentMode: String, CaseIterable, Identifiable, Sendable {
    /// Se descuentan todas las mensualidades pendientes (saldo restante completo).
    case allRemaining
    /// Se descuentan solo la próxima mensualidad y las vencidas.
    case nextOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allRemaining: return "Todas las mensualidades pendientes"
        case .nextOnly: return "Solo la próxima mensualidad"
        }
    }
}

/// Modo de recálculo tras un abono a capital.
enum PrepaymentMode: String, CaseIterable, Identifiable, Sendable {
    case reduceCount
    case reduceAmount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reduceCount: return "Reducir número de mensualidades"
        case .reduceAmount: return "Reducir importe de mensualidades"
        }
    }
}

/// Errores de las operaciones financieras, con mensajes listos para mostrarse.
enum FinanceError: LocalizedError, Equatable {
    case invalidAmount
    case missingName
    case accountRequired
    case sameAccount
    case insufficientFunds(available: Money, required: Money)
    case alreadyPaid
    case notPending
    case exceedsOutstanding(outstanding: Money)
    case amountBelowReceived(received: Money)
    case invalidInstallmentCount
    case invalidTotal
    case notFound
    case invalidOperation(String)

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "Escribe un importe mayor que cero."
        case .missingName:
            return "Escribe un nombre o descripción."
        case .accountRequired:
            return "Selecciona un medio de pago."
        case .sameAccount:
            return "La cuenta de origen y la de destino deben ser distintas."
        case let .insufficientFunds(available, required):
            return "Saldo insuficiente. Disponible: \(available.display). Requerido: \(required.display)."
        case .alreadyPaid:
            return "Este pago ya fue registrado. No se puede registrar dos veces."
        case .notPending:
            return "Este registro ya no está pendiente."
        case let .exceedsOutstanding(outstanding):
            return "El importe supera lo pendiente por recibir (\(outstanding.display))."
        case let .amountBelowReceived(received):
            return "El importe no puede ser menor a lo ya recibido (\(received.display))."
        case .invalidInstallmentCount:
            return "El número de mensualidades no es válido."
        case .invalidTotal:
            return "El importe total a pagar no puede ser menor que el precio."
        case .notFound:
            return "No se encontró el registro."
        case let .invalidOperation(message):
            return message
        }
    }
}
