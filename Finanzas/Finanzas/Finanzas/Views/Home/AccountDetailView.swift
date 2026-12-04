import SwiftUI
import SwiftData

/// Detalle de efectivo, tarjeta o cuenta: saldo, acciones rápidas e historial de cambios.
struct AccountDetailView: View {
    let accountID: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Query private var accounts: [Account]
    @Query(sort: \Movement.date, order: .reverse) private var movements: [Movement]
    @Query private var categories: [SpendingCategory]
    @State private var showEdit = false
    @State private var showAdjust = false
    @State private var showDeleteOptions = false
    @State private var movementToDelete: Movement?
    @State private var feedback = ActionFeedback()

    private var account: Account? { accounts.first { $0.id == accountID } }

    var body: some View {
        Group {
            if let account {
                content(account)
            } else {
                EmptyStateView(icon: "questionmark.circle", title: "La cuenta ya no existe")
            }
        }
        .screenBackground()
        .actionFeedback(feedback)
    }

    @ViewBuilder
    private func content(_ account: Account) -> some View {
        let balance = LedgerCalculator.balances(movements)[account.id] ?? .zero
        let history = movements.filter { $0.accountID == account.id || $0.toAccountID == account.id }
        List {
            Section {
                AccountHeader(account: account, balance: balance)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                HStack(spacing: 4) {
                    if account.kind == .credit {
                        ActionChip(title: "Cargo", icon: "arrow.up.right") {
                            router.sheet = .newMovement(.expense, accountID: account.id)
                        }
                        ActionChip(title: "Pagar tarjeta", icon: "arrow.down.left") {
                            router.sheet = .newMovement(.transfer, accountID: nil, toAccountID: account.id)
                        }
                        ActionChip(title: "Ajustar deuda", icon: "slider.horizontal.3") {
                            showAdjust = true
                        }
                    } else {
                        ActionChip(title: "Agregar", icon: "plus") {
                            router.sheet = .newMovement(.income, accountID: account.id)
                        }
                        ActionChip(title: "Gasto", icon: "arrow.up.right") {
                            router.sheet = .newMovement(.expense, accountID: account.id)
                        }
                        ActionChip(title: "Transferir", icon: "arrow.left.arrow.right") {
                            router.sheet = .newMovement(.transfer, accountID: account.id)
                        }
                        ActionChip(title: "Ajustar", icon: "slider.horizontal.3") {
                            showAdjust = true
                        }
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Theme.surface)
            }

            Section("Historial de movimientos y ajustes") {
                if history.isEmpty {
                    EmptyStateView(icon: "list.bullet", title: "Sin movimientos", message: "Los ingresos, gastos, transferencias y ajustes de esta cuenta aparecerán aquí.")
                } else {
                    ForEach(history) { movement in
                        Button {
                            router.sheet = .editMovement(movement)
                        } label: {
                            MovementRow(
                                movement: movement,
                                category: categories.first { $0.id == movement.categoryID },
                                accountName: accounts.first { $0.id == movement.accountID }?.name,
                                destinationName: accounts.first { $0.id == movement.toAccountID }?.name,
                                contextAccountID: account.id
                            )
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                movementToDelete = movement
                            } label: {
                                Label("Eliminar", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showEdit = true
                    } label: {
                        Label("Editar", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteOptions = true
                    } label: {
                        Label("Eliminar", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            AccountFormView(account: account, initialKind: account.kind)
        }
        .sheet(isPresented: $showAdjust) {
            AdjustBalanceView(account: account, currentBalance: balance)
        }
        .confirmationDialog("Eliminar \(account.name)", isPresented: $showDeleteOptions, titleVisibility: .visible) {
            Button("Eliminar cuenta y sus movimientos", role: .destructive) {
                delete(account, keepHistory: false)
            }
            Button("Eliminar cuenta y conservar historial", role: .destructive) {
                delete(account, keepHistory: true)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Las transferencias con otras cuentas y los pagos ya realizados se conservan para no alterar otros saldos.")
        }
        .confirmationDialog(
            "Eliminar movimiento",
            isPresented: Binding(get: { movementToDelete != nil }, set: { if !$0 { movementToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar", role: .destructive) {
                if let movement = movementToDelete {
                    feedback.run { _ in try LedgerService(context: context).delete(movement) }
                }
                movementToDelete = nil
            }
            Button("Cancelar", role: .cancel) { movementToDelete = nil }
        } message: {
            Text("Los saldos se recalcularán automáticamente.")
        }
    }

    private func delete(_ account: Account, keepHistory: Bool) {
        feedback.run({ _ in
            try LedgerService(context: context).deleteAccount(account, keepHistory: keepHistory)
        }, onSuccess: {
            dismiss()
        })
    }
}

struct AccountHeader: View {
    let account: Account
    let balance: Money

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconBadge(systemName: account.kind.icon, tint: Theme.accountColor(account.colorIndex), background: Theme.accountColor(account.colorIndex).opacity(0.14), size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.kind.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                    if !account.institution.isEmpty {
                        Text(account.institution)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            if account.kind == .credit {
                let debt = LedgerCalculator.creditDebt(fromBalance: balance)
                Text("Deuda actual")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                MoneyText(money: debt, font: .largeAmount)
                VStack(spacing: 8) {
                    if account.creditLimit.isPositive {
                        BreakdownLine(title: "Límite de crédito", money: account.creditLimit)
                        BreakdownLine(title: "Crédito disponible", money: account.creditLimit + balance)
                    }
                    if balance.isPositive {
                        BreakdownLine(title: "Saldo a favor", money: balance)
                    }
                }
                Text(account.includeDebtInAvailable
                     ? "La deuda se descuenta del disponible real. El límite de crédito nunca se suma como dinero propio."
                     : "La deuda no se descuenta del disponible real. El límite de crédito nunca se suma como dinero propio.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Saldo")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                MoneyText(money: balance, font: .largeAmount, color: balance.isNegative ? Theme.negative : Theme.textPrimary)
            }
        }
        .card(padding: 20)
        .padding(.vertical, 4)
    }
}
