import Foundation

/// Cálculos puros de compras a meses.
enum InstallmentCalculator {
    /// Reparte el total en mensualidades iguales; la última absorbe los centavos sobrantes.
    static func schedule(total: Money, count: Int) -> [Money] {
        total.split(into: count)
    }

    /// Fecha de la mensualidad `number` (1 = primer pago).
    static func dueDate(firstPayment: Date, number: Int) -> Date {
        DateUtils.addMonths(max(0, number - 1), to: DateUtils.startOfDay(firstPayment))
    }

    /// Fecha del último pago.
    static func endDate(firstPayment: Date, count: Int) -> Date {
        dueDate(firstPayment: firstPayment, number: max(1, count))
    }

    /// Importe regular de cada mensualidad.
    static func regularInstallment(total: Money, count: Int) -> Money {
        schedule(total: total, count: count).first ?? .zero
    }

    /// Intereses implícitos de la compra.
    static func interest(price: Money, totalToPay: Money) -> Money {
        max(.zero, totalToPay - price)
    }

    /// Reparte lo que resta por pagar entre las mensualidades pendientes.
    ///
    /// - Parameters:
    ///   - remaining: saldo restante.
    ///   - unpaidNumbers: números de mensualidad sin pagar, en orden (puede extenderse).
    ///   - fixedAmount: si es mayor que cero, cada mensualidad conserva ese importe y la
    ///     última absorbe la diferencia (se usa tras un abono que reduce el plazo).
    /// - Returns: pares (número de mensualidad, importe) que suman exactamente `remaining`.
    static func distribute(remaining: Money, unpaidNumbers: [Int], fixedAmount: Money) -> [(number: Int, amount: Money)] {
        guard remaining.isPositive else { return [] }
        var numbers = unpaidNumbers.sorted()

        if fixedAmount.isPositive {
            let needed = remaining.partsNeeded(ofSize: fixedAmount)
            var next = (numbers.last ?? 0) + 1
            while numbers.count < needed {
                numbers.append(next)
                next += 1
            }
            let used = Array(numbers.prefix(needed))
            var result: [(number: Int, amount: Money)] = []
            var left = remaining
            for (index, number) in used.enumerated() {
                let amount = index == used.count - 1 ? left : fixedAmount
                result.append((number, amount))
                left -= amount
            }
            return result
        }

        if numbers.isEmpty {
            numbers = [1]
        }
        let amounts = remaining.split(into: numbers.count)
        return zip(numbers, amounts).map { (number: $0.0, amount: $0.1) }
    }
}
