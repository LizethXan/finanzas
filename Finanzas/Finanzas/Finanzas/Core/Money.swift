import Foundation

/// Importe monetario exacto.
///
/// Todos los importes de la aplicación se guardan y se operan en centavos enteros (`Int64`).
/// Esto elimina por completo los errores de redondeo de `Double` y garantiza que las sumas,
/// restas y repartos de mensualidades sean exactos al centavo.
struct Money: Hashable, Comparable, Codable, Sendable {
    var cents: Int64

    init(cents: Int64) {
        self.cents = cents
    }

    /// Crea un importe a partir de pesos enteros. `Money(pesos: 2000)` = $2,000.00
    init(pesos: Int) {
        self.cents = Int64(pesos) * 100
    }

    /// Crea un importe a partir de un `Decimal`, redondeando a dos decimales (medio hacia arriba).
    init(_ decimal: Decimal) {
        var value = decimal * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        self.cents = NSDecimalNumber(decimal: rounded).int64Value
    }

    static let zero = Money(cents: 0)

    var decimal: Decimal { Decimal(cents) / 100 }
    var isZero: Bool { cents == 0 }
    var isPositive: Bool { cents > 0 }
    var isNegative: Bool { cents < 0 }
    var absolute: Money { Money(cents: cents < 0 ? -cents : cents) }

    // MARK: Aritmética

    static func + (lhs: Money, rhs: Money) -> Money { Money(cents: lhs.cents + rhs.cents) }
    static func - (lhs: Money, rhs: Money) -> Money { Money(cents: lhs.cents - rhs.cents) }
    static prefix func - (value: Money) -> Money { Money(cents: -value.cents) }
    static func += (lhs: inout Money, rhs: Money) { lhs.cents += rhs.cents }
    static func -= (lhs: inout Money, rhs: Money) { lhs.cents -= rhs.cents }
    static func * (lhs: Money, rhs: Int) -> Money { Money(cents: lhs.cents * Int64(rhs)) }
    static func < (lhs: Money, rhs: Money) -> Bool { lhs.cents < rhs.cents }

    /// Multiplica por un factor decimal y redondea al centavo.
    func multiplied(by factor: Decimal) -> Money {
        Money(decimal * factor)
    }

    /// Reparte el importe en `parts` partes. Todas las partes son iguales salvo la última,
    /// que absorbe los centavos sobrantes. La suma de las partes es siempre exactamente el total.
    func split(into parts: Int) -> [Money] {
        guard parts > 0 else { return [] }
        let base = cents / Int64(parts)
        let remainder = cents - base * Int64(parts)
        var result = Array(repeating: Money(cents: base), count: parts)
        result[parts - 1].cents += remainder
        return result
    }

    /// Número de partes de tamaño `size` necesarias para cubrir este importe (redondeo hacia arriba).
    func partsNeeded(ofSize size: Money) -> Int {
        guard size.cents > 0, cents > 0 else { return 0 }
        return Int((cents + size.cents - 1) / size.cents)
    }

    /// Proporción de este importe respecto a otro (0 si el otro es cero).
    func ratio(to other: Money) -> Double {
        guard other.cents != 0 else { return 0 }
        return Double(cents) / Double(other.cents)
    }

    // MARK: Texto

    /// Texto con formato de moneda mexicana, por ejemplo "$12,500.00".
    var display: String { MoneyFormat.string(self) }

    /// Texto con código de moneda, por ejemplo "$12,500.00 MXN".
    var displayWithCode: String { display + " MXN" }

    /// Texto sin símbolo, apto para editar en un campo ("1234.5").
    var editingText: String {
        guard cents != 0 else { return "" }
        let sign = cents < 0 ? "-" : ""
        let value = cents < 0 ? -cents : cents
        let pesos = value / 100
        let centavos = value % 100
        if centavos == 0 { return "\(sign)\(pesos)" }
        let fraction = centavos < 10 ? "0\(centavos)" : "\(centavos)"
        return "\(sign)\(pesos).\(fraction)"
    }

    /// Convierte texto escrito por el usuario en un importe. Acepta "$1,234.50", "1234.5", "1234,50".
    static func parse(_ text: String) -> Money? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for token in ["$", "MXN", "mxn", " "] {
            cleaned = cleaned.replacingOccurrences(of: token, with: "")
        }
        // Una sola coma seguida de 1 o 2 dígitos se interpreta como separador decimal.
        if !cleaned.contains("."), cleaned.filter({ $0 == "," }).count == 1,
           let commaRange = cleaned.range(of: ",") {
            let fractionLength = cleaned.distance(from: commaRange.upperBound, to: cleaned.endIndex)
            if fractionLength == 1 || fractionLength == 2 {
                cleaned.replaceSubrange(commaRange, with: ".")
            }
        }
        cleaned = cleaned.replacingOccurrences(of: ",", with: "")
        guard !cleaned.isEmpty,
              cleaned.filter({ $0 == "." }).count <= 1,
              cleaned.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." || $0 == "-" }) else {
            return nil
        }
        guard let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        return Money(value)
    }
}

extension Sequence where Element == Money {
    func sum() -> Money {
        reduce(Money.zero, +)
    }
}

extension Sequence {
    func sum(_ transform: (Element) -> Money) -> Money {
        reduce(Money.zero) { $0 + transform($1) }
    }
}

enum MoneyFormat {
    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = Locale(identifier: "es_MX")
        formatter.currencyCode = "MXN"
        formatter.currencySymbol = "$"
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func string(_ money: Money) -> String {
        formatter.string(from: NSDecimalNumber(decimal: money.decimal)) ?? "$0.00"
    }

    /// Formato compacto para ejes de gráficas: "$12.5k".
    static func compact(_ money: Money) -> String {
        let value = NSDecimalNumber(decimal: money.decimal).doubleValue
        let magnitude = abs(value)
        if magnitude >= 1_000_000 { return String(format: "$%.1fM", value / 1_000_000) }
        if magnitude >= 1_000 { return String(format: "$%.1fk", value / 1_000) }
        return String(format: "$%.0f", value)
    }
}
