import XCTest
import SwiftData
@testable import Finanzas

final class InstallmentTests: FinanceTestCase {
    func testComputerExampleCreatesTwelveInstallments() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, firstPayment: day(10), account: card)
        let pending = pendingPayments(plan: plan)
        XCTAssertEqual(pending.count, 12)
        XCTAssertTrue(pending.allSatisfy { $0.amount == pesos(1000) })
        XCTAssertEqual(Set(pending.map(\.periodKey)).count, 12)
        let progress = installmentService.progress(plan)
        XCTAssertEqual(progress.remaining, pesos(12000))
        XCTAssertEqual(progress.paid, .zero)
        XCTAssertEqual(progress.lastDueDate, DateUtils.addMonths(11, to: day(10)))
        // La compra no se registra como gasto; cada mensualidad pendiente es compromiso.
        XCTAssertEqual(balance(card), pesos(20000))
        XCTAssertEqual(overview().commitments.installments, pesos(12000))
        XCTAssertEqual(overview().availableReal, pesos(8000))
    }

    func testPayingInstallmentKeepsAvailable() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, account: card)
        let before = overview().availableReal
        let first = try XCTUnwrap(pendingPayments(plan: plan).first)
        try paymentService.pay(first, accountID: card.id, date: today)
        let progress = installmentService.progress(plan)
        XCTAssertEqual(progress.paid, pesos(1000))
        XCTAssertEqual(progress.remaining, pesos(11000))
        XCTAssertEqual(progress.paidCount, 1)
        XCTAssertEqual(progress.pendingCount, 11)
        XCTAssertEqual(balance(card), pesos(19000))
        XCTAssertEqual(overview().availableReal, before)
    }

    func testInterestPurchaseIsDifferentiated() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan("Teléfono", price: 10000, total: 12000, count: 12, account: card)
        XCTAssertEqual(plan.interestType, .withInterest)
        XCTAssertEqual(plan.interest, pesos(2000))
        XCTAssertEqual(installmentService.progress(plan).remaining, pesos(12000))
        XCTAssertThrowsError(try makePlan("Error", price: 10000, total: 9000, count: 6, account: card))
    }

    func testPrepaymentReducingTermKeepsInstallmentAmount() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, account: card)
        try paymentService.pay(try XCTUnwrap(pendingPayments(plan: plan).first), accountID: card.id, date: today)
        try installmentService.prepay(plan, amount: pesos(2500), mode: .reduceCount, accountID: card.id, date: today)
        let pending = pendingPayments(plan: plan).sorted { $0.installmentNumber < $1.installmentNumber }
        XCTAssertEqual(pending.count, 9)
        XCTAssertEqual(pending.map(\.amount).sum(), pesos(8500))
        XCTAssertEqual(pending.last?.amount, pesos(500))
        XCTAssertTrue(pending.dropLast().allSatisfy { $0.amount == pesos(1000) })
        XCTAssertEqual(installmentService.progress(plan).paid, pesos(3500))
        XCTAssertEqual(balance(card), pesos(16500))
    }

    func testPrepaymentReducingAmountKeepsTerm() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, account: card)
        try paymentService.pay(try XCTUnwrap(pendingPayments(plan: plan).first), accountID: card.id, date: today)
        try installmentService.prepay(plan, amount: pesos(1100), mode: .reduceAmount, accountID: card.id, date: today)
        let pending = pendingPayments(plan: plan)
        XCTAssertEqual(pending.count, 11)
        XCTAssertTrue(pending.allSatisfy { $0.amount == pesos(900) })
    }

    func testDeletingPrepaymentRestoresSchedule() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, account: card)
        let movement = try installmentService.prepay(plan, amount: pesos(3000), mode: .reduceCount, accountID: card.id, date: today)
        XCTAssertEqual(pendingPayments(plan: plan).count, 9)
        try ledger.delete(movement)
        let pending = pendingPayments(plan: plan)
        XCTAssertEqual(pending.count, 12)
        XCTAssertTrue(pending.allSatisfy { $0.amount == pesos(1000) })
        XCTAssertEqual(balance(card), pesos(20000))
    }

    func testLiquidationClearsCommitments() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 12000, count: 12, account: card)
        try paymentService.pay(try XCTUnwrap(pendingPayments(plan: plan).first), accountID: card.id, date: today)
        try installmentService.liquidate(plan, accountID: card.id, date: today)
        let progress = installmentService.progress(plan)
        XCTAssertTrue(progress.isCompleted)
        XCTAssertEqual(progress.paid, pesos(12000))
        XCTAssertEqual(overview().commitments.installments, .zero)
        XCTAssertEqual(balance(card), pesos(8000))
    }

    func testCreditCardInstallmentsAreNotCountedTwice() throws {
        try makeAccount("Nómina", .debit, balance: 20000)
        let credit = try makeAccount("Crédito", .credit, creditLimit: 30000)
        let plan = try makePlan(price: 12000, count: 12, account: credit)
        // La compra no aumenta la deuda de golpe: las mensualidades son el compromiso.
        XCTAssertEqual(overview().creditDebt, .zero)
        XCTAssertEqual(overview().availableReal, pesos(8000))
        // Al pagarse, la mensualidad pasa a deuda de la tarjeta y deja de ser compromiso.
        try paymentService.pay(try XCTUnwrap(pendingPayments(plan: plan).first), accountID: credit.id, date: today)
        let state = overview()
        XCTAssertEqual(state.creditDebt, pesos(1000))
        XCTAssertEqual(state.commitments.installments, pesos(11000))
        XCTAssertEqual(state.availableReal, pesos(8000))
    }

    func testAlreadyPaidInstallmentsDoNotMoveMoney() throws {
        let card = try makeAccount("Nómina", .debit, balance: 5000)
        let plan = try makePlan(price: 6000, count: 6, firstPayment: day(-60), account: card, alreadyPaid: 2)
        let progress = installmentService.progress(plan)
        XCTAssertEqual(progress.paidCount, 2)
        XCTAssertEqual(progress.remaining, pesos(4000))
        XCTAssertEqual(balance(card), pesos(5000))
    }

    func testNextOnlyModeCountsOnlyNextInstallment() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        try makePlan(price: 12000, count: 12, account: card)
        XCTAssertEqual(overview(mode: .nextOnly).commitments.installments, pesos(1000))
        XCTAssertEqual(overview(mode: .allRemaining).commitments.installments, pesos(12000))
    }

    func testEditingPaymentAmountRebalancesRemaining() throws {
        let card = try makeAccount("Nómina", .debit, balance: 20000)
        let plan = try makePlan(price: 3000, count: 3, account: card)
        let first = try XCTUnwrap(pendingPayments(plan: plan).sorted { $0.installmentNumber < $1.installmentNumber }.first)
        let movement = try paymentService.pay(first, accountID: card.id, amount: pesos(1500), date: today)
        XCTAssertEqual(pendingPayments(plan: plan).map(\.amount).sum(), pesos(1500))
        var draft = MovementDraft(movement: movement)
        draft.amount = pesos(1000)
        try ledger.update(movement, with: draft)
        XCTAssertEqual(pendingPayments(plan: plan).map(\.amount).sum(), pesos(2000))
    }
}
