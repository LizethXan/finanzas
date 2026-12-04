import Foundation

/// Utilidades de fechas. Todas las fechas financieras se manejan a nivel de día (inicio del día local).
enum DateUtils {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "es_MX")
        calendar.timeZone = TimeZone.current
        calendar.firstWeekday = 2 // lunes
        return calendar
    }()

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func addMonths(_ months: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: months, to: date) ?? date
    }

    static func startOfMonth(_ date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? startOfDay(date)
    }

    /// Primer instante del mes siguiente (límite exclusivo del mes).
    static func endOfMonthExclusive(_ date: Date) -> Date {
        addMonths(1, to: startOfMonth(date))
    }

    static func daysInMonth(_ date: Date) -> Int {
        calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    static func date(year: Int, month: Int, day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return calendar.date(from: components) ?? Date()
    }

    /// Clave estable de día, independiente del idioma: "2026-12-04".
    static func dayKey(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func isSameDay(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, inSameDayAs: b)
    }

    static func isSameMonth(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, equalTo: b, toGranularity: .month)
    }

    /// Días completos entre dos fechas (a nivel de día).
    static func daysBetween(_ from: Date, _ to: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(from), to: startOfDay(to)).day ?? 0
    }

    /// Fecha con la hora indicada en el mismo día.
    static func at(hour: Int, minute: Int, on date: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
    }
}

/// Formatos de fecha en español de México.
enum DateText {
    private static func make(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_MX")
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static let dayMonthYearFormatter = make("d MMM yyyy")
    private static let dayMonthFormatter = make("d MMM")
    private static let monthYearFormatter = make("MMMM yyyy")
    private static let monthFormatter = make("MMMM")
    private static let shortMonthFormatter = make("MMM")
    private static let longDayFormatter = make("EEEE d MMMM")

    static func dayMonthYear(_ date: Date) -> String { dayMonthYearFormatter.string(from: date) }
    static func dayMonth(_ date: Date) -> String { dayMonthFormatter.string(from: date) }
    static func monthYear(_ date: Date) -> String { capitalized(monthYearFormatter.string(from: date)) }
    static func month(_ date: Date) -> String { capitalized(monthFormatter.string(from: date)) }
    static func shortMonth(_ date: Date) -> String {
        capitalized(shortMonthFormatter.string(from: date).replacingOccurrences(of: ".", with: ""))
    }
    static func longDay(_ date: Date) -> String { capitalized(longDayFormatter.string(from: date)) }

    /// "Hoy", "Mañana", "Ayer", "En 3 días", "Hace 2 días" o la fecha corta.
    static func relative(_ date: Date, today: Date = Date()) -> String {
        let days = DateUtils.daysBetween(today, date)
        switch days {
        case 0: return "Hoy"
        case 1: return "Mañana"
        case -1: return "Ayer"
        case 2...6: return "En \(days) días"
        case -6 ... -2: return "Hace \(-days) días"
        default:
            if DateUtils.calendar.isDate(date, equalTo: today, toGranularity: .year) {
                return dayMonth(date)
            }
            return dayMonthYear(date)
        }
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
}
