import SwiftUI
import SwiftData

/// Evento del calendario financiero.
struct CalendarEvent: Identifiable {
    enum Kind {
        case pendingPayment
        case overduePayment
        case paidPayment
        case scheduledPayment
        case expectedIncome
        case overdueIncome
        case receivedIncome

        var title: String {
            switch self {
            case .pendingPayment: return "Pago pendiente"
            case .overduePayment: return "Pago vencido"
            case .paidPayment: return "Pago realizado"
            case .scheduledPayment: return "Pago programado"
            case .expectedIncome: return "Ingreso esperado"
            case .overdueIncome: return "Ingreso retrasado"
            case .receivedIncome: return "Ingreso recibido"
            }
        }

        var color: Color {
            switch self {
            case .pendingPayment, .scheduledPayment: return Theme.primary
            case .overduePayment, .overdueIncome: return Theme.negative
            case .paidPayment: return Theme.sage
            case .expectedIncome: return Theme.warning
            case .receivedIncome: return Theme.sage
            }
        }

        var icon: String {
            switch self {
            case .pendingPayment, .scheduledPayment: return "calendar"
            case .overduePayment: return "exclamationmark.circle"
            case .paidPayment: return "checkmark.circle"
            case .expectedIncome: return "arrow.down.circle"
            case .overdueIncome: return "clock.badge.exclamationmark"
            case .receivedIncome: return "tray.and.arrow.down"
            }
        }

        var isIncome: Bool {
            self == .expectedIncome || self == .overdueIncome || self == .receivedIncome
        }
    }

    let id: String
    let date: Date
    let title: String
    let amount: Money
    let kind: Kind
}

/// Calendario con suscripciones, gastos recurrentes, mensualidades, pagos realizados,
/// pagos pendientes e ingresos esperados.
struct FinancialCalendarView: View {
    @Query private var payments: [ScheduledPayment]
    @Query private var obligations: [Obligation]
    @Query private var incomes: [PendingIncome]
    @Query private var movements: [Movement]
    @State private var month = DateUtils.startOfMonth(Date())
    @State private var selectedDay = DateUtils.startOfDay(Date())

    private let weekdaySymbols = ["L", "M", "M", "J", "V", "S", "D"]

    var body: some View {
        let today = DateUtils.startOfDay(Date())
        let monthEvents = events(from: month, to: DateUtils.endOfMonthExclusive(month), today: today)
        let byDay = Dictionary(grouping: monthEvents) { DateUtils.dayKey($0.date) }
        let selectedEvents = (byDay[DateUtils.dayKey(selectedDay)] ?? []).sorted { $0.kind.isIncome && !$1.kind.isIncome }
        let horizon = DateUtils.addDays(31, to: today)
        let upcoming = events(from: today, to: horizon, today: today)
        let overdue = events(from: DateUtils.addMonths(-12, to: today), to: today, today: today)
            .filter { $0.kind == .overduePayment || $0.kind == .overdueIncome }
        let nextPayments = (overdue.filter { !$0.kind.isIncome } + upcoming.filter { $0.kind == .pendingPayment || $0.kind == .scheduledPayment || $0.kind == .overduePayment })
            .sorted { $0.date < $1.date }
        let nextIncomes = (overdue.filter { $0.kind.isIncome } + upcoming.filter { $0.kind == .expectedIncome || $0.kind == .overdueIncome })
            .sorted { $0.date < $1.date }

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 14) {
                    header
                    grid(byDay: byDay, today: today)
                    legend
                }
                .card()

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: DateText.longDay(selectedDay))
                    VStack(spacing: 0) {
                        if selectedEvents.isEmpty {
                            EmptyStateView(icon: "calendar", title: "Sin pagos ni ingresos este día")
                        } else {
                            ForEach(selectedEvents) { event in
                                eventRow(event)
                                    .padding(.vertical, 10)
                            }
                        }
                    }
                    .card(padding: selectedEvents.isEmpty ? 0 : 14)
                }

                eventList(title: "Próximos pagos", events: nextPayments, empty: "Sin pagos en los próximos 30 días")
                eventList(title: "Próximos ingresos", events: nextIncomes, empty: "Sin ingresos esperados en los próximos 30 días")
            }
            .padding(.horizontal, Theme.spacing)
            .padding(.vertical, 12)
        }
        .screenBackground()
        .navigationTitle("Calendario")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Hoy") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        month = DateUtils.startOfMonth(Date())
                        selectedDay = DateUtils.startOfDay(Date())
                    }
                }
            }
        }
    }

    // MARK: Componentes

    private var header: some View {
        HStack {
            Button {
                changeMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            Spacer()
            Text(DateText.monthYear(month))
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                changeMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
        }
        .foregroundStyle(Theme.primary)
    }

    private func grid(byDay: [String: [CalendarEvent]], today: Date) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let weekday = DateUtils.calendar.component(.weekday, from: month)
        let leading = (weekday + 5) % 7
        let count = DateUtils.daysInMonth(month)
        let cells: [Date?] = Array(repeating: nil, count: leading) + (0..<count).map { DateUtils.addDays($0, to: month) }

        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                Text(weekdaySymbols[index])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day, events: byDay[DateUtils.dayKey(day)] ?? [], today: today)
                } else {
                    Color.clear.frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ day: Date, events: [CalendarEvent], today: Date) -> some View {
        let isSelected = DateUtils.isSameDay(day, selectedDay)
        let isToday = DateUtils.isSameDay(day, today)
        let colors = uniqueColors(events)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selectedDay = day }
        } label: {
            VStack(spacing: 4) {
                Text("\(DateUtils.calendar.component(.day, from: day))")
                    .font(.subheadline.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Theme.onPrimary : Theme.textPrimary)
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle().fill(Theme.primary)
                        } else if isToday {
                            Circle().stroke(Theme.primary, lineWidth: 1)
                        }
                    }
                HStack(spacing: 3) {
                    ForEach(Array(colors.prefix(3).enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DateText.longDay(day)), \(events.count) eventos")
    }

    private var legend: some View {
        let items: [(String, Color)] = [
            ("Pendiente", Theme.primary),
            ("Realizado", Theme.sage),
            ("Ingreso esperado", Theme.warning),
            ("Retrasado", Theme.negative)
        ]
        return HStack(spacing: 12) {
            ForEach(items.indices, id: \.self) { index in
                HStack(spacing: 4) {
                    Circle().fill(items[index].1).frame(width: 6, height: 6)
                    Text(items[index].0)
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func eventRow(_ event: CalendarEvent) -> some View {
        FinanceRow(icon: event.kind.icon, title: event.title, subtitle: event.kind.title, tint: event.kind.color) {
            MoneyText(money: event.amount, font: .smallAmount, color: event.kind.isIncome ? Theme.primary : Theme.textPrimary, showsPlusSign: event.kind.isIncome)
        }
    }

    private func eventList(title: String, events: [CalendarEvent], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            VStack(spacing: 0) {
                if events.isEmpty {
                    EmptyStateView(icon: "calendar", title: empty)
                } else {
                    ForEach(events.prefix(12)) { event in
                        FinanceRow(icon: event.kind.icon, title: event.title, subtitle: "\(DateText.relative(event.date)) · \(event.kind.title)", tint: event.kind.color) {
                            MoneyText(money: event.amount, font: .smallAmount, color: event.kind.isIncome ? Theme.primary : Theme.textPrimary)
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
            .card(padding: events.isEmpty ? 0 : 14)
        }
    }

    // MARK: Datos

    private func changeMonth(_ delta: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = DateUtils.addMonths(delta, to: month)
            selectedDay = DateUtils.isSameMonth(today, month) ? DateUtils.startOfDay(Date()) : month
        }
    }

    private var today: Date { DateUtils.startOfDay(Date()) }

    private func uniqueColors(_ events: [CalendarEvent]) -> [Color] {
        var seen: [CalendarEvent.Kind] = []
        for event in events {
            let normalized: CalendarEvent.Kind
            switch event.kind {
            case .scheduledPayment: normalized = .pendingPayment
            case .receivedIncome: normalized = .paidPayment
            default: normalized = event.kind
            }
            if !seen.contains(normalized) { seen.append(normalized) }
        }
        return seen.map(\.color)
    }

    /// Eventos en [from, to): periodos generados, proyecciones de obligaciones activas e ingresos.
    private func events(from: Date, to: Date, today: Date) -> [CalendarEvent] {
        var result: [CalendarEvent] = []
        var generatedKeys = Set<String>()

        for payment in payments {
            if let obligationID = payment.obligationID {
                generatedKeys.insert(ScheduledPayment.key(obligationID: obligationID, dueDate: payment.dueDate))
            }
            let date = payment.status == .paid ? (payment.paidAt.map(DateUtils.startOfDay) ?? payment.dueDate) : payment.dueDate
            guard date >= from && date < to else { continue }
            let kind: CalendarEvent.Kind
            switch payment.status {
            case .paid: kind = .paidPayment
            case .skipped: continue
            case .pending: kind = payment.dueDate < today ? .overduePayment : .pendingPayment
            }
            result.append(CalendarEvent(id: "p-\(payment.id.uuidString)", date: date, title: payment.title, amount: payment.amount, kind: kind))
        }

        for obligation in obligations where obligation.status == .active {
            let start = max(from, DateUtils.addDays(1, to: today))
            guard start < to else { continue }
            for date in obligation.rule.occurrences(from: start, to: to, limit: 62) {
                if let floor = obligation.generationFloor, date < DateUtils.startOfDay(floor) { continue }
                let key = ScheduledPayment.key(obligationID: obligation.id, dueDate: date)
                guard !generatedKeys.contains(key) else { continue }
                result.append(CalendarEvent(id: "o-\(key)", date: date, title: obligation.name, amount: obligation.amount, kind: .scheduledPayment))
            }
        }

        for income in incomes where income.status == .pending {
            let date = DateUtils.startOfDay(income.expectedDate)
            guard date >= from && date < to else { continue }
            let received = movements.filter { $0.type == .pendingReceipt && $0.pendingIncomeID == income.id }.sum { $0.amount }
            let outstanding = LedgerCalculator.outstanding(amount: income.amount, received: received, status: income.status)
            let kind: CalendarEvent.Kind = income.displayStatus(today: today) == .overdue ? .overdueIncome : .expectedIncome
            result.append(CalendarEvent(id: "i-\(income.id.uuidString)", date: date, title: income.title, amount: outstanding, kind: kind))
        }

        for movement in movements where movement.type == .pendingReceipt {
            let date = DateUtils.startOfDay(movement.date)
            guard date >= from && date < to else { continue }
            result.append(CalendarEvent(id: "r-\(movement.id.uuidString)", date: date, title: movement.title, amount: movement.amount, kind: .receivedIncome))
        }

        return result.sorted { $0.date < $1.date }
    }
}
