import SwiftUI
import SwiftData

/// Inicio: SALDO TOTAL = Efectivo + Tarjetas + Ingresos pendientes.
/// El disponible real NO se muestra aquí: tiene su propia pestaña.
struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @Query private var incomes: [PendingIncome]
    @Query private var payments: [ScheduledPayment]
    @AppStorage(SettingsKeys.installmentMode) private var installmentModeRaw = InstallmentCommitmentMode.allRemaining.rawValue

    private var overview: FinanceOverview {
        LedgerCalculator.overview(
            accounts: accounts,
            movements: movements,
            pendingIncomes: incomes,
            payments: payments,
            today: Date(),
            installmentMode: InstallmentCommitmentMode(rawValue: installmentModeRaw) ?? .allRemaining
        )
    }

    private var sortedAccounts: [Account] {
        accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    var body: some View {
        NavigationStack {
            let summary = overview
            let balances = LedgerCalculator.balances(movements)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    TotalBalanceCard(overview: summary)

                    AccountsSection(
                        title: "Efectivo",
                        accounts: sortedAccounts.filter { $0.kind == .cash },
                        balances: balances,
                        emptyMessage: "Agrega tu efectivo para llevar su control.",
                        addKind: .cash
                    )

                    AccountsSection(
                        title: "Tarjetas y cuentas",
                        accounts: sortedAccounts.filter { $0.kind != .cash },
                        balances: balances,
                        emptyMessage: "Registra tus tarjetas de débito, cuentas bancarias o tarjetas de crédito.",
                        addKind: .debit
                    )

                    PendingIncomeSummarySection(incomes: incomes, movements: movements)
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .screenBackground()
            .navigationTitle("Inicio")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.sheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Configuración")
                }
            }
            .quickAddOverlay()
            .navigationDestination(for: AccountRoute.self) { route in
                AccountDetailView(accountID: route.id)
            }
            .navigationDestination(for: PendingIncomeRoute.self) { route in
                switch route {
                case .list: PendingIncomeListView()
                case let .detail(id): PendingIncomeDetailView(incomeID: id)
                }
            }
        }
    }
}

struct AccountRoute: Hashable {
    let id: UUID
}

enum PendingIncomeRoute: Hashable {
    case list
    case detail(UUID)
}

/// Tarjeta principal con el saldo total y su desglose discreto.
struct TotalBalanceCard: View {
    let overview: FinanceOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Saldo total")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                MoneyText(money: overview.totalBalance, font: .heroAmount, color: Theme.textPrimary)
                Text("MXN · incluye dinero por recibir")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            Divider().overlay(Theme.separator)

            VStack(spacing: 10) {
                BreakdownLine(title: "Efectivo", money: overview.cash, icon: "banknote")
                BreakdownLine(title: "Tarjetas y cuentas", money: overview.accounts, icon: "creditcard")
                BreakdownLine(title: "Ingresos pendientes", money: overview.pendingIncome, icon: "clock")
                if overview.overduePendingIncome.isPositive {
                    HStack {
                        Spacer()
                        Text("\(overview.overduePendingIncome.display) retrasado")
                            .font(.caption)
                            .foregroundStyle(Theme.negative)
                    }
                }
            }
        }
        .card(padding: 20)
    }
}

struct AccountsSection: View {
    @Environment(AppRouter.self) private var router
    let title: String
    let accounts: [Account]
    let balances: [UUID: Money]
    let emptyMessage: String
    let addKind: AccountKind

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title, actionTitle: "Agregar") {
                router.sheet = .newAccount(addKind)
            }
            VStack(spacing: 0) {
                if accounts.isEmpty {
                    EmptyStateView(icon: addKind.icon, title: "Sin registros", message: emptyMessage)
                } else {
                    ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                        NavigationLink(value: AccountRoute(id: account.id)) {
                            AccountRow(account: account, balance: balances[account.id] ?? .zero)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        if index < accounts.count - 1 {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
            }
            .card(padding: accounts.isEmpty ? 0 : 14)
        }
    }
}

struct AccountRow: View {
    let account: Account
    let balance: Money

    var body: some View {
        let color = Theme.accountColor(account.colorIndex)
        FinanceRow(icon: account.kind.icon, title: account.name, subtitle: subtitle, tint: color) {
            VStack(alignment: .trailing, spacing: 2) {
                if account.kind == .credit {
                    MoneyText(money: LedgerCalculator.creditDebt(fromBalance: balance), font: .smallAmount, color: Theme.textPrimary)
                    Text("deuda")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    MoneyText(money: balance, font: .smallAmount, color: balance.isNegative ? Theme.negative : Theme.textPrimary)
                }
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary.opacity(0.6))
        }
    }

    private var subtitle: String {
        var parts: [String] = [account.kind.title]
        if !account.institution.isEmpty { parts.append(account.institution) }
        if account.kind == .credit && account.creditLimit.isPositive {
            let available = account.creditLimit + balance
            parts.append("crédito disponible \(available.display)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Resumen de ingresos pendientes en Inicio.
struct PendingIncomeSummarySection: View {
    @Environment(AppRouter.self) private var router
    let incomes: [PendingIncome]
    let movements: [Movement]

    var body: some View {
        let received = LedgerCalculator.receivedByPendingIncome(movements)
        let active = incomes
            .filter { $0.status == .pending }
            .sorted { $0.expectedDate < $1.expectedDate }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: "Ingresos pendientes")
                Spacer()
                NavigationLink(value: PendingIncomeRoute.list) {
                    Text("Ver todos")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.primary)
                }
            }
            VStack(spacing: 0) {
                if active.isEmpty {
                    EmptyStateView(
                        icon: "clock",
                        title: "Nada pendiente por recibir",
                        message: "Registra el dinero que te deben o esperas recibir."
                    )
                    Button("Registrar ingreso pendiente") {
                        router.sheet = .newPendingIncome
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.primary)
                    .padding(.bottom, 18)
                } else {
                    ForEach(Array(active.prefix(4).enumerated()), id: \.element.id) { index, income in
                        NavigationLink(value: PendingIncomeRoute.detail(income.id)) {
                            PendingIncomeRow(
                                income: income,
                                outstanding: LedgerCalculator.outstanding(amount: income.amount, received: received[income.id] ?? .zero, status: income.status)
                            )
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        if index < min(active.count, 4) - 1 {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
            }
            .card(padding: active.isEmpty ? 0 : 14)
        }
    }
}

struct PendingIncomeRow: View {
    let income: PendingIncome
    let outstanding: Money

    var body: some View {
        let status = income.displayStatus()
        let tint = status == .overdue ? Theme.negative : Theme.sage
        FinanceRow(icon: icon(for: status), title: income.title, subtitle: subtitle, tint: tint) {
            VStack(alignment: .trailing, spacing: 3) {
                MoneyText(
                    money: status == .pending || status == .overdue ? outstanding : income.amount,
                    font: .smallAmount,
                    color: status == .cancelled ? Theme.textSecondary : Theme.textPrimary
                )
                StatusBadge(text: status.title, color: color(for: status))
            }
        }
    }

    private var subtitle: String {
        let who = income.debtor.isEmpty ? "" : "\(income.debtor) · "
        return who + "Esperado: \(DateText.relative(income.expectedDate))"
    }

    private func icon(for status: PendingIncomeDisplayStatus) -> String {
        switch status {
        case .pending: return "clock"
        case .overdue: return "exclamationmark.circle"
        case .received: return "checkmark.circle"
        case .cancelled: return "xmark.circle"
        }
    }

    private func color(for status: PendingIncomeDisplayStatus) -> Color {
        switch status {
        case .pending: return Theme.sage
        case .overdue: return Theme.negative
        case .received: return Theme.primary
        case .cancelled: return Theme.textSecondary
        }
    }
}
