import SwiftUI

/// Fila de movimiento reutilizable.
struct MovementRow: View {
    let movement: Movement
    var category: SpendingCategory?
    var accountName: String?
    var destinationName: String?
    /// Si se indica, el importe se muestra con el efecto sobre esa cuenta.
    var contextAccountID: UUID?

    var body: some View {
        FinanceRow(icon: icon, title: movement.title, subtitle: subtitle, tint: tint) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.smallAmount)
                    .monospacedDigit()
                    .foregroundStyle(amountColor)
                Text(DateText.dayMonth(movement.date))
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var icon: String {
        switch movement.type {
        case .expense, .income:
            return category?.icon ?? movement.type.icon
        default:
            return movement.type.icon
        }
    }

    private var tint: Color {
        switch movement.type {
        case .income, .pendingReceipt: return Theme.primary
        case .expense: return Theme.sage
        case .transfer, .adjustment: return Theme.textSecondary
        case .loan: return Theme.warning
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        switch movement.type {
        case .transfer:
            parts.append("\(accountName ?? "Cuenta eliminada") → \(destinationName ?? "Cuenta eliminada")")
        case .expense, .income:
            if let category { parts.append(category.name) }
            parts.append(accountName ?? "Sin cuenta")
        default:
            parts.append(movement.type.title)
            if let accountName { parts.append(accountName) }
        }
        return parts.joined(separator: " · ")
    }

    private var signedAmount: Money {
        if let contextAccountID {
            return LedgerCalculator.effect(of: movement, on: contextAccountID)
        }
        switch movement.type {
        case .income, .pendingReceipt, .adjustment: return movement.amount
        case .expense, .loan: return -movement.amount
        case .transfer: return movement.amount
        }
    }

    private var amountText: String {
        let value = signedAmount
        if movement.type == .transfer && contextAccountID == nil {
            return value.display
        }
        return value.isPositive ? "+" + value.display : value.display
    }

    private var amountColor: Color {
        let value = signedAmount
        if movement.type == .transfer && contextAccountID == nil { return Theme.textSecondary }
        return value.isPositive ? Theme.primary : Theme.textPrimary
    }
}
