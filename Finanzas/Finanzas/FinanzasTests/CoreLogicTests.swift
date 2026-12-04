import XCTest
@testable import Finanzas

/// Pruebas de la lógica pura: importes, fechas, recurrencias y mensualidades.
final class MoneyTests: XCTestCase {
    func testParsingAcceptsCommonFormats() {
        XCTAssertEqual(Money.parse("1234.56"), Money(cents: 123_456))
        XCTAssertEqual(Money.parse("$1,234.56"), Money(cents: 123_456))
        XCTAssertEqual(Money.parse("1,000"), Money(cents: 100_000))
        XCTAssertEqual(Money.parse("12,5"), Money(cents: 1_250))
        XCTAssertEqual(Money.parse(" 2500 "), Money(pesos: 2500))
        XCTAssertNil(Money.parse(""))
        XCTAssertNil(Money.parse("abc"))
        XCTAssertNil(Money.parse("1.2.3"))
    }

    func testDecimalRoundingIsExact() {
        XCTAssertEqual(Money(Decimal(string: "0.1")! + Decimal(string: "0.2")!), Money(cents: 30))
        XCTAssertEqual(Money(Decimal(string: "10.005")!), Money(cents: 1_001))
        XCTAssertEqual(Money(cents: 10) + Money(cents: 20), Money(cents: 30))
    }

    func testSplitAlwaysSumsExactly() {
        let total = Money(pesos: 1000)
        let parts = total.split(into: 3)
        XCTAssertEqual(parts, [Money(cents: 33_333), Money(cents: 33_333), Money(cents: 33_334)])
        XCTAssertEqual(parts.sum(), total)
        XCTAssertEqual(Money(pesos: 12000).split(into: 12), Array(repeating: Money(pesos: 1000), count: 12))
    }

    func testPartsNeeded() {
        XCTAssertEqual(Money(pesos: 8500).partsNeeded(ofSize: Money(pesos: 1000)), 9)
        XCTAssertEqual(Money(pesos: 8000).partsNeeded(ofSize: Money(pesos: 1000)), 8)
        XCTAssertEqual(Money.zero.partsNeeded(ofSize: Money(pesos: 1000)), 0)
    }

    func testDisplayUsesPesosFormat() {
        XCTAssertTrue(Money(pesos: 12500).display.contains("12,500.00"))
        XCTAssertTrue(Money(pesos: 12500).display.hasPrefix("$"))
        XCTAssertEqual(Money(cents: 123_450).editingText, "1234.50")
        XCTAssertEqual(Money(pesos: 300).editingText, "300")
    }
}

final class RecurrenceTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { DateUtils.date(year: y, month: m, day: d) }

    func testMonthlyKeepsDayOfMonthFromAnchor() {
        let rule = RecurrenceRule(frequency: .monthly, anchor: date(2026, 1, 31))
        XCTAssertEqual(rule.occurrence(1), date(2026, 2, 28))
        XCTAssertEqual(rule.occurrence(2), date(2026, 3, 31))
        XCTAssertEqual(rule.occurrence(3), date(2026, 4, 30))
    }

    func testBiweeklyIsTwicePerMonth() {
        let rule = RecurrenceRule(frequency: .biweekly, anchor: date(2026, 1, 15))
        XCTAssertEqual(rule.occurrence(0), date(2026, 1, 15))
        XCTAssertEqual(rule.occurrence(1), date(2026, 1, 30))
        XCTAssertEqual(rule.occurrence(2), date(2026, 2, 15))
        XCTAssertEqual(rule.occurrence(3), date(2026, 2, 28))
        let second = RecurrenceRule(frequency: .biweekly, anchor: date(2026, 1, 20))
        XCTAssertEqual(second.occurrence(1), date(2026, 2, 5))
        XCTAssertEqual(second.occurrence(2), date(2026, 2, 20))
    }

    func testOtherFrequencies() {
        let anchor = date(2026, 1, 10)
        XCTAssertEqual(RecurrenceRule(frequency: .weekly, anchor: anchor).occurrence(2), date(2026, 1, 24))
        XCTAssertEqual(RecurrenceRule(frequency: .bimonthly, anchor: anchor).occurrence(1), date(2026, 3, 10))
        XCTAssertEqual(RecurrenceRule(frequency: .quarterly, anchor: anchor).occurrence(1), date(2026, 4, 10))
        XCTAssertEqual(RecurrenceRule(frequency: .semiannual, anchor: anchor).occurrence(1), date(2026, 7, 10))
        XCTAssertEqual(RecurrenceRule(frequency: .annual, anchor: anchor).occurrence(1), date(2027, 1, 10))
        XCTAssertNil(RecurrenceRule(frequency: .once, anchor: anchor).occurrence(1))
        let custom = RecurrenceRule(frequency: .custom, anchor: anchor, customInterval: 10, customUnit: .days)
        XCTAssertEqual(custom.occurrence(2), date(2026, 1, 30))
    }

    func testEngineGeneratesOnlyOneFuturePeriod() {
        let today = date(2026, 12, 4)
        let rule = RecurrenceRule(frequency: .monthly, anchor: date(2026, 12, 15))
        let first = RecurrenceEngine.missingDueDates(rule: rule, floor: nil, existing: [], today: today)
        XCTAssertEqual(first, [date(2026, 12, 15)])
        // Ya existe un periodo futuro: no se genera otro.
        let again = RecurrenceEngine.missingDueDates(rule: rule, floor: nil, existing: first, today: today)
        XCTAssertTrue(again.isEmpty)
    }

    func testEngineWaitsUntilDayAfterDueDateForNextPeriod() {
        let rule = RecurrenceRule(frequency: .monthly, anchor: date(2026, 12, 15))
        let existing = [date(2026, 12, 15)]
        XCTAssertTrue(RecurrenceEngine.missingDueDates(rule: rule, floor: nil, existing: existing, today: date(2026, 12, 15)).isEmpty)
        XCTAssertEqual(RecurrenceEngine.missingDueDates(rule: rule, floor: nil, existing: existing, today: date(2026, 12, 16)), [date(2027, 1, 15)])
    }

    func testEngineGeneratesEveryElapsedPeriodOnce() {
        let rule = RecurrenceRule(frequency: .weekly, anchor: date(2026, 11, 13))
        let existing = [date(2026, 11, 13)]
        let missing = RecurrenceEngine.missingDueDates(rule: rule, floor: nil, existing: existing, today: date(2026, 12, 4))
        XCTAssertEqual(missing, [date(2026, 11, 20), date(2026, 11, 27), date(2026, 12, 4)])
    }

    func testEngineRespectsFloorAndEndDate() {
        var rule = RecurrenceRule(frequency: .monthly, anchor: date(2026, 1, 10))
        let floor = date(2026, 11, 1)
        XCTAssertEqual(RecurrenceEngine.missingDueDates(rule: rule, floor: floor, existing: [], today: date(2026, 12, 4)), [date(2026, 11, 10), date(2026, 12, 10)])
        rule.endDate = date(2026, 11, 30)
        XCTAssertEqual(RecurrenceEngine.missingDueDates(rule: rule, floor: floor, existing: [], today: date(2026, 12, 4)), [date(2026, 11, 10)])
    }

    func testMonthlyEquivalents() {
        let weekly = RecurrenceRule(frequency: .weekly, anchor: Date())
        XCTAssertEqual(StatisticsCalculator.monthlyEquivalent(amount: Money(pesos: 120), rule: weekly), Money(pesos: 520))
        let annual = RecurrenceRule(frequency: .annual, anchor: Date())
        XCTAssertEqual(StatisticsCalculator.monthlyEquivalent(amount: Money(pesos: 1200), rule: annual), Money(pesos: 100))
        XCTAssertEqual(StatisticsCalculator.annualEquivalent(amount: Money(pesos: 199), rule: RecurrenceRule(frequency: .monthly, anchor: Date())), Money(pesos: 2388))
    }
}

final class InstallmentCalculatorTests: XCTestCase {
    func testScheduleForComputerExample() {
        let schedule = InstallmentCalculator.schedule(total: Money(pesos: 12000), count: 12)
        XCTAssertEqual(schedule.count, 12)
        XCTAssertTrue(schedule.allSatisfy { $0 == Money(pesos: 1000) })
        let first = DateUtils.date(year: 2027, month: 1, day: 15)
        XCTAssertEqual(InstallmentCalculator.endDate(firstPayment: first, count: 12), DateUtils.date(year: 2027, month: 12, day: 15))
    }

    func testDistributeWithFixedAmountKeepsInstallmentAndShortensTerm() {
        let result = InstallmentCalculator.distribute(remaining: Money(pesos: 8500), unpaidNumbers: [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], fixedAmount: Money(pesos: 1000))
        XCTAssertEqual(result.count, 9)
        XCTAssertEqual(result.map { $0.amount }.sum(), Money(pesos: 8500))
        XCTAssertEqual(result.last?.amount, Money(pesos: 500))
        XCTAssertEqual(result.map { $0.number }, [2, 3, 4, 5, 6, 7, 8, 9, 10])
    }

    func testDistributeEqually() {
        let result = InstallmentCalculator.distribute(remaining: Money(pesos: 9900), unpaidNumbers: Array(2...12), fixedAmount: .zero)
        XCTAssertEqual(result.count, 11)
        XCTAssertTrue(result.allSatisfy { $0.amount == Money(pesos: 900) })
    }
}
