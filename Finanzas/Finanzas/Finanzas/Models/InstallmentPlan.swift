import Foundation
import SwiftData

/// Compra a meses (con o sin intereses). Cada mensualidad es un `ScheduledPayment`
/// con identificador propio; los totales pagados y pendientes se derivan de ellas.
@Model
final class InstallmentPlan {
    var id: UUID = UUID()
    var name: String = ""
    var details: String = ""
    var priceCents: Int64 = 0
    var totalToPayCents: Int64 = 0
    var interestTypeRaw: String = InstallmentInterestType.interestFree.rawValue
    /// Número de mensualidades vigente (puede cambiar tras un abono a capital).
    var installmentCount: Int = 1
    var originalInstallmentCount: Int = 1
    /// Si es mayor que cero, las mensualidades conservan este importe y la última absorbe la diferencia.
    var fixedInstallmentCents: Int64 = 0
    var purchaseDate: Date = Date()
    var firstPaymentDate: Date = Date()
    var paymentAccountID: UUID?
    var categoryID: UUID?
    var autoPay: Bool = true
    var notes: String = ""
    var createdAt: Date = Date()
    var isDemo: Bool = false

    init(
        id: UUID = UUID(),
        name: String,
        details: String = "",
        price: Money,
        totalToPay: Money,
        interestType: InstallmentInterestType,
        installmentCount: Int,
        purchaseDate: Date,
        firstPaymentDate: Date,
        paymentAccountID: UUID?,
        categoryID: UUID?,
        autoPay: Bool,
        notes: String = "",
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.priceCents = price.cents
        self.totalToPayCents = totalToPay.cents
        self.interestTypeRaw = interestType.rawValue
        self.installmentCount = installmentCount
        self.originalInstallmentCount = installmentCount
        self.purchaseDate = purchaseDate
        self.firstPaymentDate = DateUtils.startOfDay(firstPaymentDate)
        self.paymentAccountID = paymentAccountID
        self.categoryID = categoryID
        self.autoPay = autoPay
        self.notes = notes
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var price: Money {
        get { Money(cents: priceCents) }
        set { priceCents = newValue.cents }
    }

    var totalToPay: Money {
        get { Money(cents: totalToPayCents) }
        set { totalToPayCents = newValue.cents }
    }

    var fixedInstallment: Money {
        get { Money(cents: fixedInstallmentCents) }
        set { fixedInstallmentCents = newValue.cents }
    }

    var interestType: InstallmentInterestType {
        get { InstallmentInterestType(rawValue: interestTypeRaw) ?? .interestFree }
        set { interestTypeRaw = newValue.rawValue }
    }

    var interest: Money {
        InstallmentCalculator.interest(price: price, totalToPay: totalToPay)
    }

    /// Importe original de cada mensualidad.
    var originalInstallmentAmount: Money {
        InstallmentCalculator.regularInstallment(total: totalToPay, count: originalInstallmentCount)
    }
}
