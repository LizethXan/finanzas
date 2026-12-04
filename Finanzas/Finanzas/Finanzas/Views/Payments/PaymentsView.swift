import SwiftUI
import SwiftData

enum PaymentsRoute: Hashable {
    case calendar
    case obligation(UUID)
    case plan(UUID)
}

/// Pagos: próximos pagos, gastos recurrentes, suscripciones, compras a meses y calendario.
struct PaymentsView: View {
    @Environment(AppRouter.self) private var router
    @Query private var obligations: [Obligation]
    @Query private var plans: [InstallmentPlan]
    @Query private var payments: [ScheduledPayment]
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @State private var paymentToPay: ScheduledPayment?

    private var lookup: PaymentLookup {
        PaymentLookup(obligations: obligations, plans: plans, accounts: accounts)
    }

    var body: some View {
        @Bindable var router = router
        NavigationStack {
            List {
                Section {
                    Picker("Sección", selection: $router.paymentsSection) {
                        ForEach(PaymentsSection.allCases) { section in
                            Text(section.title).tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                switch router.paymentsSection {
                case .upcoming:
                    upcomingContent
                case .recurring:
                    obligationsContent(kind: .recurring)
                case .subscriptions:
                    subscriptionsSummary
                    obligationsContent(kind: .subscription)
                case .installments:
                    installmentsContent
                }

                Section {
                    Color.clear.frame(height: 60)
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Pagos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: PaymentsRoute.calendar) {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel("Calendario financiero")
                }
            }
            .navigationDestination(for: PaymentsRoute.self) { route in
                switch route {
                case .calendar: FinancialCalendarView()
                case let .obligation(id): ObligationDetailView(obligationID: id)
                case let .plan(id): InstallmentDetailView(planID: id)
                }
            }
            .sheet(item: $paymentToPay) { payment in
                PayPaymentView(payment: payment)
            }
            .quickAddOverlay()
        }
    }

    // MARK: Próximos

    @ViewBuilder
    private var upcomingContent: some View {
        let pending = payments.filter { $0.status == .pending }.sorted { $0.dueDate < $1.dueDate }
        let due = pending.filter { $0.isDue() }
        let upcoming = pending.filter { !$0.isDue() }
        let recentPaid = payments
            .filter { $0.status == .paid && ($0.paidAt ?? $0.dueDate) >= DateUtils.addDays(-30, to: Date()) }
            .sorted { ($0.paidAt ?? $0.dueDate) > ($1.paidAt ?? $1.dueDate) }

        if !due.isEmpty {
            Section {
                ForEach(due) { payment in
                    paymentButton(payment)
                }
            } header: {
                Text("Por confirmar")
            } footer: {
                Text("Pagos vencidos sin registrar. Siguen descontándose del disponible real hasta que los confirmes u omitas.")
            }
        }

        Section("Próximos pagos") {
            if upcoming.isEmpty {
                EmptyStateView(icon: "calendar", title: "Sin pagos próximos", message: "Agrega gastos recurrentes, suscripciones o compras a meses con el botón +.")
            } else {
                ForEach(upcoming) { payment in
                    paymentButton(payment)
                }
            }
        }

        if !recentPaid.isEmpty {
            Section("Pagados en los últimos 30 días") {
                ForEach(recentPaid.prefix(10)) { payment in
                    PaymentRow(payment: payment, accountName: lookup.accountName(for: payment))
                }
            }
        }
    }

    private func paymentButton(_ payment: ScheduledPayment) -> some View {
        Button {
            paymentToPay = payment
        } label: {
            PaymentRow(payment: payment, accountName: lookup.accountName(for: payment))
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button {
                paymentToPay = payment
            } label: {
                Label("Pagar", systemImage: "checkmark")
            }
            .tint(Theme.primary)
        }
    }

    // MARK: Recurrentes y suscripciones

    @ViewBuilder
    private func obligationsContent(kind: ObligationKind) -> some View {
        let items = obligations
            .filter { $0.kind == kind }
            .sorted { lhs, rhs in
                if lhs.status != rhs.status { return statusOrder(lhs.status) < statusOrder(rhs.status) }
                return (nextDate(lhs) ?? .distantFuture) < (nextDate(rhs) ?? .distantFuture)
            }
        Section(kind == .subscription ? "Suscripciones" : "Gastos recurrentes y pagos programados") {
            if items.isEmpty {
                EmptyStateView(
                    icon: kind == .subscription ? "repeat" : "arrow.triangle.2.circlepath",
                    title: kind == .subscription ? "Sin suscripciones" : "Sin gastos recurrentes",
                    message: kind == .subscription ? "Registra servicios digitales, aplicaciones o membresías." : "Registra renta, internet, teléfono, colegiaturas u otros pagos."
                )
                Button(kind == .subscription ? "Agregar suscripción" : "Agregar gasto recurrente") {
                    router.sheet = .newObligation(kind)
                }
                .foregroundStyle(Theme.primary)
            } else {
                ForEach(items) { obligation in
                    NavigationLink(value: PaymentsRoute.obligation(obligation.id)) {
                        ObligationRow(obligation: obligation, nextDate: nextDate(obligation))
                    }
                }
                Button {
                    router.sheet = .newObligation(kind)
                } label: {
                    Label(kind == .subscription ? "Agregar suscripción" : "Agregar gasto recurrente", systemImage: "plus")
                }
                .foregroundStyle(Theme.primary)
            }
        }
    }

    @ViewBuilder
    private var subscriptionsSummary: some View {
        let active = obligations.filter { $0.kind == .subscription && $0.status == .active }
        let monthly = active.sum { StatisticsCalculator.monthlyEquivalent(amount: $0.amount, rule: $0.rule) }
        let annual = active.sum { StatisticsCalculator.annualEquivalent(amount: $0.amount, rule: $0.rule) }
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Total mensual")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        MoneyText(money: monthly, font: .largeAmount)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Anual estimado")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        MoneyText(money: annual, font: .amount)
                    }
                }
                Text(active.count == 1 ? "1 suscripción activa" : "\(active.count) suscripciones activas")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 6)
        }
    }

    private func statusOrder(_ status: ObligationStatus) -> Int {
        switch status {
        case .active: return 0
        case .paused: return 1
        case .cancelled: return 2
        }
    }

    private func nextDate(_ obligation: Obligation) -> Date? {
        payments
            .filter { $0.obligationID == obligation.id && $0.status == .pending }
            .map(\.dueDate)
            .min()
    }

    // MARK: Compras a meses

    @ViewBuilder
    private var installmentsContent: some View {
        let progressByPlan = Dictionary(uniqueKeysWithValues: plans.map { ($0.id, InstallmentSnapshot.make(plan: $0, payments: payments, movements: movements)) })
        let active = plans.filter { !(progressByPlan[$0.id]?.isCompleted ?? false) }.sorted { $0.purchaseDate > $1.purchaseDate }
        let completed = plans.filter { progressByPlan[$0.id]?.isCompleted ?? false }.sorted { $0.purchaseDate > $1.purchaseDate }
        let committed = active.sum { progressByPlan[$0.id]?.remaining ?? .zero }

        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Total comprometido")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                MoneyText(money: committed, font: .largeAmount)
                Text(active.count == 1 ? "1 compra activa" : "\(active.count) compras activas")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 6)
        }

        Section("En curso") {
            if active.isEmpty {
                EmptyStateView(icon: "square.stack.3d.up", title: "Sin compras a meses", message: "Registra compras a meses con o sin intereses.")
            } else {
                ForEach(active) { plan in
                    NavigationLink(value: PaymentsRoute.plan(plan.id)) {
                        InstallmentRow(plan: plan, snapshot: progressByPlan[plan.id] ?? .empty)
                    }
                }
            }
            Button {
                router.sheet = .newInstallment
            } label: {
                Label("Agregar compra a meses", systemImage: "plus")
            }
            .foregroundStyle(Theme.primary)
        }

        if !completed.isEmpty {
            Section("Liquidadas") {
                ForEach(completed) { plan in
                    NavigationLink(value: PaymentsRoute.plan(plan.id)) {
                        InstallmentRow(plan: plan, snapshot: progressByPlan[plan.id] ?? .empty)
                    }
                }
            }
        }
    }
}

/// Avance de una compra a meses calculado a partir de las consultas de la vista.
struct InstallmentSnapshot {
    var paid: Money
    var remaining: Money
    var paidCount: Int
    var totalCount: Int
    var nextDate: Date?
    var nextAmount: Money?
    var lastDate: Date?

    static let empty = InstallmentSnapshot(paid: .zero, remaining: .zero, paidCount: 0, totalCount: 0)

    var isCompleted: Bool { remaining.isZero && nextDate == nil && paid.isPositive }

    func fraction(total: Money) -> Double {
        guard total.isPositive else { return 0 }
        return min(1, max(0, paid.ratio(to: total)))
    }

    static func make(plan: InstallmentPlan, payments: [ScheduledPayment], movements: [Movement]) -> InstallmentSnapshot {
        let own = payments.filter { $0.planID == plan.id }
        var movementAmounts: [UUID: Money] = [:]
        for movement in movements {
            if let id = movement.scheduledPaymentID { movementAmounts[id] = movement.amount }
        }
        let paidPayments = own.filter { $0.status == .paid }
        let pending = own.filter { $0.status == .pending }.sorted { $0.dueDate < $1.dueDate }
        let paid = paidPayments.sum { movementAmounts[$0.id] ?? $0.amount }
        let paidRegular = paidPayments.filter { $0.installmentNumber > 0 }.count
        return InstallmentSnapshot(
            paid: paid,
            remaining: pending.sum { $0.amount },
            paidCount: paidRegular,
            totalCount: paidRegular + pending.count,
            nextDate: pending.first?.dueDate,
            nextAmount: pending.first?.amount,
            lastDate: own.filter { $0.installmentNumber > 0 }.map(\.dueDate).max()
        )
    }
}

struct InstallmentRow: View {
    let plan: InstallmentPlan
    let snapshot: InstallmentSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.name)
                        .font(.subheadline.weight(.medium))
                    Text("\(plan.interestType.title) · \(snapshot.paidCount) de \(snapshot.totalCount) pagadas")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    MoneyText(money: snapshot.remaining, font: .smallAmount)
                    Text("restante")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            ProgressBar(value: snapshot.fraction(total: plan.totalToPay), height: 6)
            if let nextDate = snapshot.nextDate, let nextAmount = snapshot.nextAmount {
                Text("Próxima: \(nextAmount.display) · \(DateText.relative(nextDate))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else if snapshot.isCompleted {
                Text("Liquidada")
                    .font(.caption)
                    .foregroundStyle(Theme.primary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct ObligationRow: View {
    let obligation: Obligation
    let nextDate: Date?

    var body: some View {
        FinanceRow(
            icon: obligation.commitmentKind.icon,
            title: obligation.name,
            subtitle: subtitle,
            tint: obligation.status == .active ? Theme.primary : Theme.textSecondary
        ) {
            VStack(alignment: .trailing, spacing: 3) {
                MoneyText(money: obligation.amount, font: .smallAmount, color: obligation.status == .active ? Theme.textPrimary : Theme.textSecondary)
                if obligation.status != .active {
                    StatusBadge(text: obligation.status.title, color: Theme.textSecondary)
                }
            }
        }
    }

    private var subtitle: String {
        var parts = [obligation.frequencyDescription]
        if obligation.status == .active, let nextDate {
            parts.append("próximo \(DateText.relative(nextDate).lowercased())")
        }
        return parts.joined(separator: " · ")
    }
}
