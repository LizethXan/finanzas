import Foundation

/// Frecuencia de un pago periódico.
enum Frequency: String, CaseIterable, Codable, Identifiable, Sendable {
    case once
    case weekly
    case biweekly
    case monthly
    case bimonthly
    case quarterly
    case semiannual
    case annual
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .once: return "Una sola vez"
        case .weekly: return "Semanal"
        case .biweekly: return "Quincenal"
        case .monthly: return "Mensual"
        case .bimonthly: return "Bimestral"
        case .quarterly: return "Trimestral"
        case .semiannual: return "Semestral"
        case .annual: return "Anual"
        case .custom: return "Personalizada"
        }
    }

    /// Frecuencias que se ofrecen para suscripciones (un cobro único no es una suscripción).
    static let subscriptionOptions: [Frequency] = [.weekly, .biweekly, .monthly, .bimonthly, .quarterly, .semiannual, .annual, .custom]
}

/// Unidad de una frecuencia personalizada.
enum CustomUnit: String, CaseIterable, Codable, Identifiable, Sendable {
    case days
    case weeks
    case months

    var id: String { rawValue }

    var title: String {
        switch self {
        case .days: return "Días"
        case .weeks: return "Semanas"
        case .months: return "Meses"
        }
    }
}

/// Regla de recurrencia. Cada ocurrencia se calcula desde el ancla (nunca acumulando
/// sobre la ocurrencia anterior), así un cobro del día 31 cae el 28/29 en febrero y
/// regresa al 31 en marzo sin desplazarse.
struct RecurrenceRule: Equatable, Sendable {
    var frequency: Frequency
    var anchor: Date
    var customInterval: Int = 1
    var customUnit: CustomUnit = .months
    var endDate: Date?

    /// Ocurrencia número `index` (0 = el ancla). Devuelve `nil` si no existe.
    func occurrence(_ index: Int) -> Date? {
        guard index >= 0 else { return nil }
        let calendar = DateUtils.calendar
        let base = DateUtils.startOfDay(anchor)
        switch frequency {
        case .once:
            return index == 0 ? base : nil
        case .weekly:
            return calendar.date(byAdding: .day, value: 7 * index, to: base)
        case .biweekly:
            return Self.semiMonthly(anchor: base, index: index)
        case .monthly:
            return calendar.date(byAdding: .month, value: index, to: base)
        case .bimonthly:
            return calendar.date(byAdding: .month, value: 2 * index, to: base)
        case .quarterly:
            return calendar.date(byAdding: .month, value: 3 * index, to: base)
        case .semiannual:
            return calendar.date(byAdding: .month, value: 6 * index, to: base)
        case .annual:
            return calendar.date(byAdding: .year, value: index, to: base)
        case .custom:
            let interval = max(1, customInterval)
            switch customUnit {
            case .days:
                return calendar.date(byAdding: .day, value: interval * index, to: base)
            case .weeks:
                return calendar.date(byAdding: .day, value: 7 * interval * index, to: base)
            case .months:
                return calendar.date(byAdding: .month, value: interval * index, to: base)
            }
        }
    }

    /// Quincenal: dos pagos al mes separados 15 días (por ejemplo 1 y 16, o 15 y 30).
    /// Si el día no existe en el mes (30 en febrero), se usa el último día del mes.
    static func semiMonthly(anchor: Date, index: Int) -> Date? {
        let calendar = DateUtils.calendar
        let day = calendar.component(.day, from: anchor)
        let firstHalf = day <= 15
        let monthOffset: Int
        let targetDay: Int
        if firstHalf {
            monthOffset = index / 2
            targetDay = index % 2 == 0 ? day : day + 15
        } else {
            monthOffset = (index + 1) / 2
            targetDay = index % 2 == 0 ? day : day - 15
        }
        guard let monthStart = calendar.date(byAdding: .month, value: monthOffset, to: DateUtils.startOfMonth(anchor)) else {
            return nil
        }
        let lastDay = DateUtils.daysInMonth(monthStart)
        return calendar.date(byAdding: .day, value: min(targetDay, lastDay) - 1, to: monthStart)
    }

    /// Número de cobros por año, para calcular equivalentes mensuales y anuales.
    var occurrencesPerYear: Decimal {
        switch frequency {
        case .once: return 0
        case .weekly: return 52
        case .biweekly: return 24
        case .monthly: return 12
        case .bimonthly: return 6
        case .quarterly: return 4
        case .semiannual: return 2
        case .annual: return 1
        case .custom:
            let interval = Decimal(max(1, customInterval))
            switch customUnit {
            case .days: return Decimal(365) / interval
            case .weeks: return Decimal(52) / interval
            case .months: return Decimal(12) / interval
            }
        }
    }

    /// Ocurrencias dentro de un intervalo [from, to), respetando la fecha final.
    func occurrences(from: Date, to: Date, limit: Int = 500) -> [Date] {
        var result: [Date] = []
        let end = endDate.map(DateUtils.startOfDay)
        var index = 0
        while index < 5000, result.count < limit, let date = occurrence(index) {
            index += 1
            if let end, date > end { break }
            if date >= to { break }
            if date >= from { result.append(date) }
        }
        return result
    }
}

/// Motor que decide qué periodos de pago deben existir para una obligación.
///
/// Reglas:
/// 1. Se generan todas las ocurrencias vencidas (fecha <= hoy) que no existan todavía.
/// 2. Además se genera la siguiente ocurrencia futura, pero solo cuando ya no hay ningún
///    periodo con fecha >= hoy. Así cada obligación tiene un solo compromiso futuro y,
///    al pagar un periodo, el siguiente aparece cuando su ciclo comienza (al día siguiente
///    del vencimiento pagado), nunca duplicado.
/// 3. Las ocurrencias anteriores a `floor` (por ejemplo, el tiempo en pausa) se ignoran.
enum RecurrenceEngine {
    static func missingDueDates(rule: RecurrenceRule, floor: Date?, existing: [Date], today: Date, maxIterations: Int = 5000) -> [Date] {
        let today = DateUtils.startOfDay(today)
        let floorDay = floor.map(DateUtils.startOfDay)
        let endDay = rule.endDate.map(DateUtils.startOfDay)
        let existingKeys = Set(existing.map(DateUtils.dayKey))
        var hasCurrentOrFuture = existing.contains { DateUtils.startOfDay($0) >= today }
        var result: [Date] = []
        var index = 0
        while index < maxIterations, let date = rule.occurrence(index) {
            index += 1
            if let endDay, date > endDay { break }
            if let floorDay, date < floorDay { continue }
            let key = DateUtils.dayKey(date)
            if date <= today {
                if !existingKeys.contains(key) {
                    result.append(date)
                    if date == today { hasCurrentOrFuture = true }
                }
                continue
            }
            // Primera ocurrencia futura.
            if !hasCurrentOrFuture && !existingKeys.contains(key) {
                result.append(date)
            }
            break
        }
        return result
    }
}
