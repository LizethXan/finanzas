import SwiftUI
import Observation

enum AppTab: Hashable {
    case home
    case available
    case movements
    case payments
    case statistics
}

/// Hojas que se pueden abrir desde cualquier pantalla.
enum SheetRoute: Identifiable {
    case newMovement(MovementType, accountID: UUID?, toAccountID: UUID? = nil)
    case editMovement(Movement)
    case newPendingIncome
    case newObligation(ObligationKind)
    case newInstallment
    case newAccount(AccountKind)
    case settings

    var id: String {
        switch self {
        case let .newMovement(type, accountID, toAccountID): return "movement-\(type.rawValue)-\(accountID?.uuidString ?? "")-\(toAccountID?.uuidString ?? "")"
        case let .editMovement(movement): return "edit-\(movement.id.uuidString)"
        case .newPendingIncome: return "pending"
        case let .newObligation(kind): return "obligation-\(kind.rawValue)"
        case .newInstallment: return "installment"
        case let .newAccount(kind): return "account-\(kind.rawValue)"
        case .settings: return "settings"
        }
    }
}

@Observable
final class AppRouter {
    var sheet: SheetRoute?
    var selectedTab: AppTab = .home
    var paymentsSection: PaymentsSection = .upcoming
}

enum PaymentsSection: String, CaseIterable, Identifiable {
    case upcoming
    case recurring
    case subscriptions
    case installments

    var id: String { rawValue }

    var title: String {
        switch self {
        case .upcoming: return "Próximos"
        case .recurring: return "Recurrentes"
        case .subscriptions: return "Suscripciones"
        case .installments: return "A meses"
        }
    }
}
