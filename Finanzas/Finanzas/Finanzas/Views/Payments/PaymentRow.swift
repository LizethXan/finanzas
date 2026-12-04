import SwiftUI

/// Busca el medio de pago y la categoría configurados para un periodo.
struct PaymentLookup {
    let obligations: [Obligation]
    let plans: [InstallmentPlan]
    let accounts: [Account]

    func accountID(for payment: ScheduledPayment) -> UUID? {
        if let obligation = obligations.first(where: { $0.id == payment.obligationID }) {
            return obligation.paymentAccountID
        }
        return plans.first(where: { $0.id == payment.planID })?.paymentAccountID
    }

    func accountName(for payment: ScheduledPayment) -> String? {
        guard let id = accountID(for: payment) else { return nil }
        return accounts.first { $0.id == id }?.name
    }
}

/// Fila de un periodo de pago.
struct PaymentRow: View {
    let payment: ScheduledPayment
    var accountName: String?

    var body: some View {
        FinanceRow(icon: payment.sourceKind.icon, title: payment.title, subtitle: subtitle, tint: tint) {
            VStack(alignment: .trailing, spacing: 3) {
                MoneyText(money: payment.amount, font: .smallAmount, color: payment.status == .skipped ? Theme.textSecondary : Theme.textPrimary)
                badge
            }
        }
    }

    private var isDue: Bool { payment.isDue() }

    private var tint: Color {
        switch payment.status {
        case .pending: return isDue ? Theme.warning : Theme.primary
        case .paid: return Theme.sage
        case .skipped: return Theme.textSecondary
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        switch payment.status {
        case .pending:
            parts.append(isDue && !DateUtils.isSameDay(payment.dueDate, Date())
                         ? "Venció \(DateText.dayMonth(payment.dueDate))"
                         : "Vence \(DateText.relative(payment.dueDate).lowercased())")
        case .paid:
            parts.append("Pagado \(DateText.dayMonth(payment.paidAt ?? payment.dueDate))")
        case .skipped:
            parts.append("Omitido · \(DateText.dayMonth(payment.dueDate))")
        }
        if let accountName { parts.append(accountName) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var badge: some View {
        switch payment.status {
        case .pending:
            if isDue {
                StatusBadge(text: "Por confirmar", color: Theme.warning)
            } else {
                StatusBadge(text: "Pendiente", color: Theme.sage)
            }
        case .paid:
            StatusBadge(text: "Pagado", color: Theme.primary)
        case .skipped:
            StatusBadge(text: "Omitido", color: Theme.textSecondary)
        }
    }
}
