import SwiftUI
import SwiftData

/// DISPONIBLE REAL = Efectivo + Cuentas con dinero propio − Compromisos pendientes.
/// Los ingresos pendientes nunca se incluyen.
struct AvailableView: View {
    @Environment(AppRouter.self) private var router
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @Query private var incomes: [PendingIncome]
    @Query private var payments: [ScheduledPayment]
    @Query private var obligations: [Obligation]
    @Query private var plans: [InstallmentPlan]
    @AppStorage(SettingsKeys.installmentMode) private var installmentModeRaw = InstallmentCommitmentMode.allRemaining.rawValue

    private var installmentMode: InstallmentCommitmentMode {
        InstallmentCommitmentMode(rawValue: installmentModeRaw) ?? .allRemaining
    }

    var body: some View {
        NavigationStack {
            let today = Date()
            let summary = LedgerCalculator.overview(
                accounts: accounts,
                movements: movements,
                pendingIncomes: incomes,
                payments: payments,
                today: today,
                installmentMode: installmentMode
            )
            let pending = payments
                .filter { $0.status == .pending }
                .sorted { $0.dueDate < $1.dueDate }
            let due = pending.filter { $0.isDue(today: today) }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    AvailableHeroCard(overview: summary)

                    if !due.isEmpty {
                        Button {
                            router.paymentsSection = .upcoming
                            router.selectedTab = .payments
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "exclamationmark.circle")
                                    .font(.title3)
                                    .foregroundStyle(Theme.warning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(due.count == 1 ? "1 pago vencido por confirmar" : "\(due.count) pagos vencidos por confirmar")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text("Siguen contando como compromiso hasta que los registres.")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Desglose de compromisos")
                        VStack(spacing: 12) {
                            ForEach(CommitmentKind.allCases) { kind in
                                let amount = summary.commitments.amount(for: kind)
                                let count = pending.filter { $0.sourceKind == kind }.count
                                HStack(spacing: 12) {
                                    IconBadge(systemName: kind.icon, size: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(kind.title)
                                            .font(.subheadline.weight(.medium))
                                        Text(count == 1 ? "1 pago pendiente" : "\(count) pagos pendientes")
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    MoneyText(money: amount, font: .smallAmount, color: amount.isZero ? Theme.textSecondary : Theme.textPrimary)
                                }
                            }
                            if summary.creditDebtInAvailable.isPositive {
                                HStack(spacing: 12) {
                                    IconBadge(systemName: "creditcard.and.123", size: 32)
                                    Text("Deuda de tarjetas de crédito")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    MoneyText(money: summary.creditDebtInAvailable, font: .smallAmount)
                                }
                            }
                            Divider()
                            HStack {
                                Text("Total a descontar")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                MoneyText(money: summary.totalDeductions, font: .amount)
                            }
                        }
                        .card()
                        if installmentMode == .nextOnly {
                            Text("Las compras a meses solo descuentan la próxima mensualidad (puedes cambiarlo en Configuración).")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 4)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Próximos pagos", actionTitle: "Ver todos") {
                            router.paymentsSection = .upcoming
                            router.selectedTab = .payments
                        }
                        VStack(spacing: 0) {
                            if pending.isEmpty {
                                EmptyStateView(icon: "calendar", title: "Sin pagos pendientes", message: "Registra suscripciones, gastos recurrentes o compras a meses en Pagos.")
                            } else {
                                let shown = Array(pending.prefix(6))
                                ForEach(Array(shown.enumerated()), id: \.element.id) { index, payment in
                                    PaymentRow(payment: payment, accountName: accountName(for: payment))
                                        .padding(.vertical, 11)
                                    if index < shown.count - 1 {
                                        Divider().padding(.leading, 48)
                                    }
                                }
                            }
                        }
                        .card(padding: pending.isEmpty ? 0 : 14)
                    }
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .screenBackground()
            .navigationTitle("Disponible real")
            .quickAddOverlay()
        }
    }

    private func accountName(for payment: ScheduledPayment) -> String? {
        PaymentLookup(obligations: obligations, plans: plans, accounts: accounts).accountName(for: payment)
    }
}

struct AvailableHeroCard: View {
    let overview: FinanceOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Disponible real")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                MoneyText(
                    money: overview.availableReal,
                    font: .heroAmount,
                    color: overview.availableReal.isNegative ? Theme.negative : Theme.textPrimary
                )
                Text("Lo que puedes gastar después de tus compromisos. No incluye dinero por recibir.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Divider().overlay(Theme.separator)
            VStack(spacing: 10) {
                BreakdownLine(title: "Efectivo y cuentas", money: overview.realMoney, icon: "banknote")
                BreakdownLine(title: "Compromisos pendientes", money: overview.commitments.total, icon: "calendar", prefix: "− ")
                if overview.creditDebtInAvailable.isPositive {
                    BreakdownLine(title: "Deuda de crédito", money: overview.creditDebtInAvailable, icon: "creditcard", prefix: "− ")
                }
            }
        }
        .card(padding: 20)
    }
}
