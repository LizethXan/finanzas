import Foundation
import SwiftData

/// Gasto recurrente o suscripción. Un mismo registro no puede ser ambas cosas,
/// lo que evita duplicar una suscripción como gasto recurrente.
@Model
final class Obligation {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = ObligationKind.recurring.rawValue
    var amountCents: Int64 = 0
    var frequencyRaw: String = Frequency.monthly.rawValue
    var customInterval: Int = 1
    var customUnitRaw: String = CustomUnit.months.rawValue
    /// Fecha del siguiente cobro / fecha de pago: ancla de la recurrencia.
    var anchorDate: Date = Date()
    /// Fecha de inicio del servicio (informativa).
    var startDate: Date = Date()
    var endDate: Date?
    /// Las ocurrencias anteriores a esta fecha no se generan (pausas y cambios de calendario).
    var generationFloor: Date?
    var paymentAccountID: UUID?
    var categoryID: UUID?
    var statusRaw: String = ObligationStatus.active.rawValue
    var cancelledAt: Date?
    /// Registrar el pago automáticamente al vencer si hay saldo suficiente.
    var autoPay: Bool = false
    var notes: String = ""
    var createdAt: Date = Date()
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        name: String,
        kind: ObligationKind,
        amount: Money,
        frequency: Frequency,
        customInterval: Int = 1,
        customUnit: CustomUnit = .months,
        anchorDate: Date,
        startDate: Date,
        endDate: Date? = nil,
        paymentAccountID: UUID?,
        categoryID: UUID?,
        autoPay: Bool,
        notes: String = "",
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.amountCents = amount.cents
        self.frequencyRaw = frequency.rawValue
        self.customInterval = customInterval
        self.customUnitRaw = customUnit.rawValue
        self.anchorDate = DateUtils.startOfDay(anchorDate)
        self.startDate = startDate
        self.endDate = endDate
        self.paymentAccountID = paymentAccountID
        self.categoryID = categoryID
        self.statusRaw = ObligationStatus.active.rawValue
        self.autoPay = autoPay
        self.notes = notes
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var kind: ObligationKind {
        get { ObligationKind(rawValue: kindRaw) ?? .recurring }
        set { kindRaw = newValue.rawValue }
    }

    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var customUnit: CustomUnit {
        get { CustomUnit(rawValue: customUnitRaw) ?? .months }
        set { customUnitRaw = newValue.rawValue }
    }

    var status: ObligationStatus {
        get { ObligationStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    var amount: Money {
        get { Money(cents: amountCents) }
        set { amountCents = newValue.cents }
    }

    var rule: RecurrenceRule {
        RecurrenceRule(
            frequency: frequency,
            anchor: anchorDate,
            customInterval: customInterval,
            customUnit: customUnit,
            endDate: endDate
        )
    }

    /// Clasificación del compromiso que genera cada periodo.
    var commitmentKind: CommitmentKind {
        if frequency == .once { return .oneTime }
        return kind == .subscription ? .subscription : .recurring
    }

    var frequencyDescription: String {
        if frequency == .custom {
            let interval = max(1, customInterval)
            let unit: String
            switch customUnit {
            case .days: unit = interval == 1 ? "día" : "días"
            case .weeks: unit = interval == 1 ? "semana" : "semanas"
            case .months: unit = interval == 1 ? "mes" : "meses"
            }
            return "Cada \(interval) \(unit)"
        }
        return frequency.title
    }
}
