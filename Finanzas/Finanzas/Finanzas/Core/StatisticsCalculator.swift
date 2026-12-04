import Foundation

struct MonthSummary: Identifiable, Equatable {
    var month: Date
    var income: Money
    var expense: Money

    var id: Date { month }
    var balance: Money { income - expense }
}

struct CategoryTotal: Identifiable, Equatable {
    var categoryID: UUID?
    var total: Money
    var share: Double

    var id: String { categoryID?.uuidString ?? "sin-categoria" }
}

struct PendingFlowSummary: Identifiable, Equatable {
    var month: Date
    /// Ingresos pendientes registrados en el mes.
    var registered: Money
    /// Dinero efectivamente recibido de ingresos pendientes en el mes.
    var received: Money

    var id: Date { month }
}

/// Cálculos de estadísticas. Solo cuentan como ingresos los ingresos realmente recibidos:
/// los ingresos pendientes no se cuentan hasta que se cobran, las transferencias y ajustes
/// nunca son ingresos ni gastos, y los préstamos (y su devolución) se excluyen.
enum StatisticsCalculator {
    static func isIncome<M: LedgerMovement>(_ movement: M) -> Bool {
        (movement.type == .income || movement.type == .pendingReceipt) && !movement.excludedFromStats
    }

    static func isExpense<M: LedgerMovement>(_ movement: M) -> Bool {
        movement.type == .expense && !movement.excludedFromStats
    }

    /// Meses (inicio de mes) que terminan en el mes de `endingAt`, en orden cronológico.
    static func months(endingAt date: Date, count: Int) -> [Date] {
        let last = DateUtils.startOfMonth(date)
        return (0..<max(1, count)).reversed().map { DateUtils.addMonths(-$0, to: last) }
    }

    static func totals<M: LedgerMovement>(_ movements: [M], from: Date, to: Date) -> (income: Money, expense: Money) {
        var income = Money.zero
        var expense = Money.zero
        for movement in movements where movement.date >= from && movement.date < to {
            if isIncome(movement) { income += movement.amount }
            if isExpense(movement) { expense += movement.amount }
        }
        return (income, expense)
    }

    static func monthly<M: LedgerMovement>(_ movements: [M], months: [Date]) -> [MonthSummary] {
        months.map { month in
            let start = DateUtils.startOfMonth(month)
            let end = DateUtils.endOfMonthExclusive(month)
            let sums = Self.totals(movements, from: start, to: end)
            return MonthSummary(month: start, income: sums.income, expense: sums.expense)
        }
    }

    static func byCategory<M: LedgerMovement>(_ movements: [M], from: Date, to: Date) -> [CategoryTotal] {
        var totals: [UUID?: Money] = [:]
        for movement in movements where isExpense(movement) && movement.date >= from && movement.date < to {
            totals[movement.categoryID, default: .zero] += movement.amount
        }
        let grand = totals.values.sum()
        return totals
            .map { CategoryTotal(categoryID: $0.key, total: $0.value, share: $0.value.ratio(to: grand)) }
            .sorted { $0.total > $1.total }
    }

    static func pendingFlow<I: LedgerPendingIncome, M: LedgerMovement>(incomes: [I], movements: [M], months: [Date]) -> [PendingFlowSummary] {
        months.map { month in
            let start = DateUtils.startOfMonth(month)
            let end = DateUtils.endOfMonthExclusive(month)
            let registered = incomes
                .filter { $0.createdAt >= start && $0.createdAt < end }
                .sum { $0.amount }
            let received = movements
                .filter { $0.type == .pendingReceipt && $0.date >= start && $0.date < end }
                .sum { $0.amount }
            return PendingFlowSummary(month: start, registered: registered, received: received)
        }
    }

    /// Variación porcentual entre dos importes (nil si el anterior es cero).
    static func change(current: Money, previous: Money) -> Double? {
        guard previous.cents != 0 else { return nil }
        return Double(current.cents - previous.cents) / Double(abs(previous.cents))
    }

    /// Equivalente mensual de un importe periódico.
    static func monthlyEquivalent(amount: Money, rule: RecurrenceRule) -> Money {
        amount.multiplied(by: rule.occurrencesPerYear / 12)
    }

    /// Equivalente anual de un importe periódico.
    static func annualEquivalent(amount: Money, rule: RecurrenceRule) -> Money {
        amount.multiplied(by: rule.occurrencesPerYear)
    }
}
