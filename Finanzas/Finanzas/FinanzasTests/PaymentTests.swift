import XCTest
import SwiftData
@testable import Finanzas

final class PaymentTests: FinanceTestCase {
    func testPayingCommitmentKeepsAvailableAndRecordsExpense() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let subscription = try makeObligation("Música", amount: 500, anchor: day(3), account: card)
        let before = overview()
        XCTAssertEqual(before.availableReal, pesos(9500))
        let period = try XCTUnwrap(pendingPayments(obligation: subscription).first)
        let movement = try paymentService.pay(period, accountID: card.id, date: today)
        let after = overview()
        XCTAssertEqual(after.realMoney, pesos(9500))
        XCTAssertEqual(after.commitments.total, .zero)
        XCTAssertEqual(after.availableReal, pesos(9500))
        XCTAssertEqual(movement.type, .expense)
        XCTAssertEqual(movement.scheduledPaymentID, period.id)
        XCTAssertEqual(period.status, .paid)
    }

    func testSamePeriodCannotBePaidTwice() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let subscription = try makeObligation("Música", amount: 500, anchor: day(3), account: card)
        let period = try XCTUnwrap(pendingPayments(obligation: subscription).first)
        try paymentService.pay(period, accountID: card.id, date: today)
        XCTAssertThrowsError(try paymentService.pay(period, accountID: card.id, date: today)) { error in
            XCTAssertEqual(error as? FinanceError, .alreadyPaid)
        }
        XCTAssertEqual(balance(card), pesos(9500))
        XCTAssertEqual(repo.movements.filter { $0.scheduledPaymentID == period.id }.count, 1)
    }

    func testAutomaticProcessingOnLaunchIsIdempotent() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let subscription = try makeObligation("Video", amount: 200, anchor: today, account: card, autoPay: true)
        let first = paymentService.processDuePayments(today: today)
        XCTAssertEqual(first.autoPaid.count, 1)
        // Se abre la app varias veces el mismo día: no se duplica nada.
        let second = paymentService.processDuePayments(today: today)
        _ = paymentService.processDuePayments(today: today)
        XCTAssertTrue(second.autoPaid.isEmpty)
        XCTAssertEqual(balance(card), pesos(9800))
        XCTAssertEqual(repo.movements.filter { $0.type == .expense }.count, 1)
        // El pago usa la fecha de vencimiento.
        XCTAssertEqual(repo.movements.first { $0.type == .expense }?.date, today)
        // Al día siguiente se programa el siguiente periodo (y solo uno).
        paymentService.processDuePayments(today: day(1))
        let pending = pendingPayments(obligation: subscription)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.dueDate, DateUtils.addMonths(1, to: today))
        XCTAssertEqual(balance(card), pesos(9800))
    }

    func testManualConfirmationWhenAutoPayIsOff() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        try makeObligation("Renta", kind: .recurring, amount: 4000, anchor: today, account: card, autoPay: false)
        let result = paymentService.processDuePayments(today: today)
        XCTAssertEqual(result.needsConfirmation.count, 1)
        XCTAssertEqual(balance(card), pesos(10000))
        // Sigue descontándose del disponible mientras no se confirme.
        XCTAssertEqual(overview().availableReal, pesos(6000))
    }

    func testInsufficientFundsLeavesPaymentForConfirmation() throws {
        let card = try makeAccount("Nómina", .debit, balance: 100)
        let obligation = try makeObligation("Gimnasio", kind: .recurring, amount: 500, anchor: today, account: card, autoPay: true)
        let result = paymentService.processDuePayments(today: today)
        XCTAssertTrue(result.autoPaid.isEmpty)
        XCTAssertEqual(result.insufficientFunds.count, 1)
        let period = try XCTUnwrap(pendingPayments(obligation: obligation).first)
        XCTAssertThrowsError(try paymentService.pay(period, accountID: card.id, date: today)) { error in
            XCTAssertEqual(error as? FinanceError, .insufficientFunds(available: pesos(100), required: pesos(500)))
        }
        try paymentService.pay(period, accountID: card.id, date: today, allowInsufficient: true)
        XCTAssertEqual(balance(card), pesos(-400))
    }

    func testEveryElapsedPeriodIsGeneratedOnce() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let weekly = try makeObligation("Lavandería", kind: .recurring, amount: 100, frequency: .weekly, anchor: day(-21), account: card, autoPay: false, createdOn: day(-21))
        paymentService.processDuePayments(today: today)
        paymentService.processDuePayments(today: today)
        let pending = pendingPayments(obligation: weekly)
        XCTAssertEqual(pending.count, 4)
        XCTAssertEqual(Set(pending.map(\.periodKey)).count, 4)
        XCTAssertEqual(overview().commitments.recurring, pesos(400))
    }

    func testDeletingPaymentMovementRestoresCommitment() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let subscription = try makeObligation("Música", amount: 500, anchor: day(3), account: card)
        let period = try XCTUnwrap(pendingPayments(obligation: subscription).first)
        let movement = try paymentService.pay(period, accountID: card.id, date: today)
        try ledger.delete(movement)
        XCTAssertEqual(period.status, .pending)
        XCTAssertEqual(balance(card), pesos(10000))
        XCTAssertEqual(overview().commitments.total, pesos(500))
        try paymentService.pay(period, accountID: card.id, date: today)
        XCTAssertEqual(balance(card), pesos(9500))
    }

    func testPauseResumeAndCancel() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        let obligation = try makeObligation("Club", kind: .recurring, amount: 300, anchor: day(5), account: card, autoPay: false)
        try obligationService.pause(obligation, today: today)
        XCTAssertTrue(pendingPayments(obligation: obligation).isEmpty)
        obligationService.syncAll(today: day(60))
        XCTAssertTrue(pendingPayments(obligation: obligation).isEmpty)
        try obligationService.resume(obligation, today: day(40))
        let resumed = pendingPayments(obligation: obligation)
        XCTAssertEqual(resumed.count, 1)
        XCTAssertGreaterThanOrEqual(resumed[0].dueDate, day(40))
        try obligationService.cancel(obligation, today: day(40))
        XCTAssertTrue(pendingPayments(obligation: obligation).isEmpty)
        XCTAssertEqual(overview(on: day(40)).commitments.total, .zero)
    }

    func testSkippingRemovesCommitmentWithoutExpense() throws {
        let card = try makeAccount("Nómina", .debit, balance: 1000)
        let obligation = try makeObligation("Club", kind: .recurring, amount: 300, anchor: day(5), account: card)
        let period = try XCTUnwrap(pendingPayments(obligation: obligation).first)
        try paymentService.skip(period)
        XCTAssertEqual(overview().commitments.total, .zero)
        XCTAssertEqual(balance(card), pesos(1000))
    }

    func testOneTimeScheduledPaymentIsClassifiedSeparately() throws {
        let card = try makeAccount("Nómina", .debit, balance: 5000)
        try makeObligation("Tenencia", kind: .recurring, amount: 900, frequency: .once, anchor: day(15), account: card)
        let state = overview()
        XCTAssertEqual(state.commitments.oneTime, pesos(900))
        XCTAssertEqual(state.commitments.recurring, .zero)
        paymentService.processDuePayments(today: day(40))
        XCTAssertEqual(repo.payments.count, 1)
    }

    func testEditingAmountUpdatesPendingPeriod() throws {
        let card = try makeAccount("Nómina", .debit, balance: 5000)
        let obligation = try makeObligation("Música", amount: 129, anchor: day(5), account: card)
        var draft = ObligationDraft(obligation: obligation)
        draft.amount = pesos(149)
        try obligationService.update(obligation, with: draft, today: today)
        XCTAssertEqual(pendingPayments(obligation: obligation).map(\.amount), [pesos(149)])
    }

    func testPastAnchorOnlyCreatesCurrentPeriod() throws {
        let card = try makeAccount("Nómina", .debit, balance: 5000)
        let obligation = try makeObligation("Renta", kind: .recurring, amount: 1000, anchor: DateUtils.addMonths(-6, to: day(-2)), account: card, autoPay: false)
        let periods = repo.payments(forObligation: obligation.id)
        XCTAssertEqual(periods.count, 2) // el periodo actual (hace 2 días) y el siguiente
        XCTAssertEqual(periods.first?.dueDate, day(-2))
    }
}
