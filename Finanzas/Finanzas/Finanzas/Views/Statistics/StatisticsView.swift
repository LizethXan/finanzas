import SwiftUI
import SwiftData
import Charts

extension Money {
    var doubleValue: Double { Double(cents) / 100 }
}

/// Estadísticas. Los ingresos pendientes no cuentan como ingresos hasta que se reciben.
struct StatisticsView: View {
    @Query private var movements: [Movement]
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @Query private var obligations: [Obligation]
    @Query private var plans: [InstallmentPlan]
    @Query private var payments: [ScheduledPayment]
    @Query private var incomes: [PendingIncome]
    @State private var period: StatsPeriod = .month
    @State private var anchorMonth = DateUtils.startOfMonth(Date())

    enum StatsPeriod: String, CaseIterable, Identifiable {
        case month, quarter, half, year
        var id: String { rawValue }
        var title: String {
            switch self {
            case .month: return "Mes"
            case .quarter: return "3 meses"
            case .half: return "6 meses"
            case .year: return "12 meses"
            }
        }
        var months: Int {
            switch self {
            case .month: return 1
            case .quarter: return 3
            case .half: return 6
            case .year: return 12
            }
        }
    }

    var body: some View {
        NavigationStack {
            let months = StatisticsCalculator.months(endingAt: anchorMonth, count: period.months)
            let start = months.first ?? anchorMonth
            let end = DateUtils.endOfMonthExclusive(anchorMonth)
            let previousStart = DateUtils.addMonths(-period.months, to: start)
            let current = StatisticsCalculator.totals(movements, from: start, to: end)
            let previous = StatisticsCalculator.totals(movements, from: previousStart, to: start)
            let byCategory = StatisticsCalculator.byCategory(movements, from: start, to: end)
            let chartMonths = StatisticsCalculator.months(endingAt: anchorMonth, count: max(6, period.months))
            let series = StatisticsCalculator.monthly(movements, months: chartMonths)
            let pendingFlow = StatisticsCalculator.pendingFlow(incomes: incomes, movements: movements, months: chartMonths)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(spacing: 12) {
                        Picker("Periodo", selection: $period) {
                            ForEach(StatsPeriod.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            Button {
                                anchorMonth = DateUtils.addMonths(-1, to: anchorMonth)
                            } label: {
                                Image(systemName: "chevron.left").frame(width: 32, height: 32)
                            }
                            Spacer()
                            Text(rangeTitle(start: start))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                anchorMonth = DateUtils.addMonths(1, to: anchorMonth)
                            } label: {
                                Image(systemName: "chevron.right").frame(width: 32, height: 32)
                            }
                            .disabled(DateUtils.isSameMonth(anchorMonth, Date()))
                        }
                        .foregroundStyle(Theme.primary)
                    }

                    summaryCard(current: current, previous: previous)
                    categoryCard(byCategory)
                    evolutionCard(series)
                    commitmentsCard(start: start, end: end)
                    pendingCard(pendingFlow)
                    historyCard
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .screenBackground()
            .navigationTitle("Estadísticas")
            .quickAddOverlay()
        }
    }

    private func rangeTitle(start: Date) -> String {
        if period == .month { return DateText.monthYear(anchorMonth) }
        return "\(DateText.shortMonth(start)) – \(DateText.monthYear(anchorMonth))"
    }

    // MARK: Tarjetas

    private func summaryCard(current: (income: Money, expense: Money), previous: (income: Money, expense: Money)) -> some View {
        let balance = current.income - current.expense
        return VStack(alignment: .leading, spacing: 14) {
            Text("Resumen")
                .font(.headline)
            HStack(alignment: .top) {
                metric(title: "Gastos", money: current.expense, change: StatisticsCalculator.change(current: current.expense, previous: previous.expense), positiveIsGood: false)
                Spacer()
                metric(title: "Ingresos recibidos", money: current.income, change: StatisticsCalculator.change(current: current.income, previous: previous.income), positiveIsGood: true)
            }
            Divider()
            HStack {
                Text("Balance")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                MoneyText(money: balance, font: .amount, color: balance.isNegative ? Theme.negative : Theme.primary, showsPlusSign: true)
            }
            Text("Comparación con el periodo anterior. No incluye ingresos pendientes, transferencias ni ajustes.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func metric(title: String, money: Money, change: Double?, positiveIsGood: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            MoneyText(money: money, font: .amount)
            if let change {
                let isUp = change > 0
                let good = isUp == positiveIsGood
                HStack(spacing: 3) {
                    Image(systemName: isUp ? "arrow.up.right" : "arrow.down.right")
                    Text("\(Int((abs(change) * 100).rounded())) %")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(change == 0 ? Theme.textSecondary : (good ? Theme.primary : Theme.negative))
            } else {
                Text("Sin datos previos")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func categoryName(_ id: UUID?) -> String {
        guard let id, let category = categories.first(where: { $0.id == id }) else { return "Sin categoría" }
        return category.name
    }

    private func categoryIcon(_ id: UUID?) -> String {
        categories.first(where: { $0.id == id })?.icon ?? "questionmark"
    }

    private func categoryCard(_ totals: [CategoryTotal]) -> some View {
        let top = Array(totals.prefix(6))
        return VStack(alignment: .leading, spacing: 14) {
            Text("Gastos por categoría")
                .font(.headline)
            if top.isEmpty {
                EmptyStateView(icon: "chart.bar", title: "Sin gastos en este periodo")
            } else {
                Chart(top) { item in
                    BarMark(
                        x: .value("Total", item.total.doubleValue),
                        y: .value("Categoría", categoryName(item.categoryID))
                    )
                    .foregroundStyle(Theme.primary.opacity(0.85))
                    .cornerRadius(4)
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                    }
                }
                .frame(height: CGFloat(top.count) * 34)

                VStack(spacing: 10) {
                    ForEach(totals) { item in
                        HStack(spacing: 10) {
                            Image(systemName: categoryIcon(item.categoryID))
                                .font(.footnote)
                                .foregroundStyle(Theme.sage)
                                .frame(width: 20)
                            Text(categoryName(item.categoryID))
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int((item.share * 100).rounded())) %")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            MoneyText(money: item.total, font: .smallAmount)
                                .frame(minWidth: 90, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .card()
    }

    private func evolutionCard(_ series: [MonthSummary]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Evolución mensual")
                .font(.headline)
            Chart {
                ForEach(series) { item in
                    BarMark(
                        x: .value("Mes", item.month, unit: .month),
                        y: .value("Importe", item.income.doubleValue)
                    )
                    .foregroundStyle(by: .value("Tipo", "Ingresos"))
                    .position(by: .value("Tipo", "Ingresos"))
                    .cornerRadius(3)

                    BarMark(
                        x: .value("Mes", item.month, unit: .month),
                        y: .value("Importe", item.expense.doubleValue)
                    )
                    .foregroundStyle(by: .value("Tipo", "Gastos"))
                    .position(by: .value("Tipo", "Gastos"))
                    .cornerRadius(3)
                }
            }
            .chartForegroundStyleScale(["Ingresos": Theme.primary, "Gastos": Theme.sage])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(Theme.separator)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(MoneyFormat.compact(Money(Decimal(number))))
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 200)

            if series.count >= 2 {
                let last = series[series.count - 1]
                let before = series[series.count - 2]
                if let change = StatisticsCalculator.change(current: last.expense, previous: before.expense) {
                    Text("Gastos de \(DateText.month(last.month).lowercased()): \(change >= 0 ? "+" : "−")\(Int((abs(change) * 100).rounded())) % frente a \(DateText.month(before.month).lowercased()).")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .card()
    }

    private func commitmentsCard(start: Date, end: Date) -> some View {
        let activeSubscriptions = obligations.filter { $0.kind == .subscription && $0.status == .active }
        let monthly = activeSubscriptions.sum { StatisticsCalculator.monthlyEquivalent(amount: $0.amount, rule: $0.rule) }
        let annual = activeSubscriptions.sum { StatisticsCalculator.annualEquivalent(amount: $0.amount, rule: $0.rule) }
        let subscriptionPaymentIDs = Set(payments.filter { $0.sourceKind == .subscription }.map(\.id))
        let paidSubscriptions = movements
            .filter { $0.type == .expense && $0.date >= start && $0.date < end }
            .filter { $0.scheduledPaymentID.map { subscriptionPaymentIDs.contains($0) } ?? false }
            .sum { $0.amount }
        let installmentsRemaining = payments
            .filter { $0.sourceKind == .installment && $0.status == .pending }
            .sum { $0.amount }
        let activePlans = Set(payments.filter { $0.sourceKind == .installment && $0.status == .pending }.compactMap(\.planID)).count

        return VStack(alignment: .leading, spacing: 12) {
            Text("Compromisos")
                .font(.headline)
            BreakdownLine(title: "Suscripciones: total mensual", money: monthly, icon: "repeat")
            BreakdownLine(title: "Suscripciones: total anual estimado", money: annual, icon: "repeat")
            BreakdownLine(title: "Pagado en suscripciones en el periodo", money: paidSubscriptions, icon: "checkmark.circle")
            Divider()
            BreakdownLine(title: "Comprometido en compras a meses", money: installmentsRemaining, icon: "square.stack.3d.up")
            Text(activePlans == 1 ? "1 compra a meses en curso" : "\(activePlans) compras a meses en curso")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func pendingCard(_ flow: [PendingFlowSummary]) -> some View {
        let outstanding = incomes
            .filter { $0.status == .pending }
            .sum { income in
                let received = movements.filter { $0.type == .pendingReceipt && $0.pendingIncomeID == income.id }.sum { $0.amount }
                return LedgerCalculator.outstanding(amount: income.amount, received: received, status: income.status)
            }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Ingresos pendientes y recibidos")
                    .font(.headline)
                Spacer()
            }
            Chart {
                ForEach(flow) { item in
                    BarMark(
                        x: .value("Mes", item.month, unit: .month),
                        y: .value("Importe", item.registered.doubleValue)
                    )
                    .foregroundStyle(by: .value("Tipo", "Registrados"))
                    .position(by: .value("Tipo", "Registrados"))
                    .cornerRadius(3)

                    BarMark(
                        x: .value("Mes", item.month, unit: .month),
                        y: .value("Importe", item.received.doubleValue)
                    )
                    .foregroundStyle(by: .value("Tipo", "Recibidos"))
                    .position(by: .value("Tipo", "Recibidos"))
                    .cornerRadius(3)
                }
            }
            .chartForegroundStyleScale(["Registrados": Theme.sage.opacity(0.6), "Recibidos": Theme.primary])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartYAxis(.hidden)
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 150)
            BreakdownLine(title: "Pendiente por recibir hoy", money: outstanding, icon: "clock")
        }
        .card()
    }

    private var historyCard: some View {
        let months = StatisticsCalculator.months(endingAt: Date(), count: 12)
        let history = StatisticsCalculator.monthly(movements, months: months)
            .reversed()
            .filter { !$0.income.isZero || !$0.expense.isZero }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Historial financiero")
                .font(.headline)
            if history.isEmpty {
                EmptyStateView(icon: "clock.arrow.circlepath", title: "Sin historial todavía")
            } else {
                HStack {
                    Text("Mes").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Ingresos").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Gastos").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Balance").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                ForEach(history) { item in
                    HStack {
                        Text(DateText.shortMonth(item.month) + " " + String(DateUtils.calendar.component(.year, from: item.month) % 100))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(MoneyFormat.compact(item.income)).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(MoneyFormat.compact(item.expense)).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(MoneyFormat.compact(item.balance))
                            .foregroundStyle(item.balance.isNegative ? Theme.negative : Theme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.caption.monospacedDigit())
                }
            }
        }
        .card()
    }
}
