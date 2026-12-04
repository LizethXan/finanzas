import XCTest
import SwiftData
@testable import Finanzas

final class PendingIncomeTests: FinanceTestCase {
    func testRegisteringAddsToTotalButNotToAvailable() throws {
        try makeAccount("Efectivo", .cash, balance: 2000)
        let before = overview()
        try makePending(2500)
        let after = overview()
        XCTAssertEqual(after.totalBalance - before.totalBalance, pesos(2500))
        XCTAssertEqual(after.availableReal, before.availableReal)
    }

    func testFullReceiptMovesMoneyWithoutChangingTotal() throws {
        let card = try makeAccount("Tarjeta", .debit, balance: 8000)
        let income = try makePending(2500)
        let before = overview()
        try pendingService.receive(income, amount: pesos(2500), accountID: card.id, date: today)
        let after = overview()
        XCTAssertEqual(after.totalBalance, before.totalBalance)
        XCTAssertEqual(after.pendingIncome, .zero)
        XCTAssertEqual(balance(card), pesos(10500))
        XCTAssertEqual(income.status, .received)
    }

    func testPartialReceiptKeepsRemainderPending() throws {
        let cash = try makeAccount("Efectivo", .cash)
        let income = try makePending(2000)
        try pendingService.receive(income, amount: pesos(500), accountID: cash.id, date: today)
        XCTAssertEqual(income.status, .pending)
        XCTAssertEqual(pendingService.outstanding(income), pesos(1500))
        XCTAssertEqual(overview().pendingIncome, pesos(1500))
        XCTAssertEqual(balance(cash), pesos(500))
        XCTAssertEqual(overview().totalBalance, pesos(2000))
    }

    func testCannotReceiveMoreThanOutstandingOrTwice() throws {
        let cash = try makeAccount("Efectivo", .cash)
        let income = try makePending(1000)
        XCTAssertThrowsError(try pendingService.receive(income, amount: pesos(1001), accountID: cash.id)) { error in
            XCTAssertEqual(error as? FinanceError, .exceedsOutstanding(outstanding: pesos(1000)))
        }
        try pendingService.receive(income, amount: pesos(1000), accountID: cash.id)
        XCTAssertThrowsError(try pendingService.receive(income, amount: pesos(1), accountID: cash.id)) { error in
            XCTAssertEqual(error as? FinanceError, .notPending)
        }
        // Solo existe un cobro: el ingreso no se contabilizó dos veces.
        XCTAssertEqual(repo.movements.filter { $0.type == .pendingReceipt }.count, 1)
        XCTAssertEqual(balance(cash), pesos(1000))
    }

    func testOverdueStaysInTotalAndIsFlagged() throws {
        try makeAccount("Efectivo", .cash, balance: 100)
        let income = try makePending(700, expected: day(-1))
        let state = overview()
        XCTAssertEqual(income.displayStatus(today: today), .overdue)
        XCTAssertEqual(state.pendingIncome, pesos(700))
        XCTAssertEqual(state.overduePendingIncome, pesos(700))
        XCTAssertEqual(state.totalBalance, pesos(800))
        XCTAssertEqual(state.availableReal, pesos(100))
        // El mismo día de la fecha estimada todavía no está retrasado.
        XCTAssertEqual(income.displayStatus(today: day(-1)), .pending)
    }

    func testCancellingRemovesFromTotal() throws {
        try makeAccount("Efectivo", .cash, balance: 100)
        let income = try makePending(900)
        try pendingService.cancel(income)
        XCTAssertEqual(overview().pendingIncome, .zero)
        XCTAssertEqual(overview().totalBalance, pesos(100))
        try pendingService.reactivate(income)
        XCTAssertEqual(overview().totalBalance, pesos(1000))
    }

    func testDeletingReceiptReturnsAmountToPending() throws {
        let cash = try makeAccount("Efectivo", .cash)
        let income = try makePending(1000)
        let receipt = try pendingService.receive(income, amount: pesos(1000), accountID: cash.id)
        XCTAssertEqual(income.status, .received)
        try ledger.delete(receipt)
        XCTAssertEqual(income.status, .pending)
        XCTAssertEqual(overview().pendingIncome, pesos(1000))
        XCTAssertEqual(balance(cash), .zero)
    }

    func testEditingAmountCannotGoBelowReceived() throws {
        let cash = try makeAccount("Efectivo", .cash)
        let income = try makePending(1000)
        try pendingService.receive(income, amount: pesos(600), accountID: cash.id)
        var draft = PendingIncomeDraft()
        draft.title = income.title
        draft.amount = pesos(500)
        draft.expectedDate = income.expectedDate
        XCTAssertThrowsError(try pendingService.update(income, with: draft))
        draft.amount = pesos(600)
        try pendingService.update(income, with: draft)
        XCTAssertEqual(income.status, .received)
    }

    func testLoanMovesMoneyOutWithoutChangingTotal() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 3000)
        let before = overview()
        let income = try makePending(1000, loanFrom: cash)
        let after = overview()
        XCTAssertEqual(after.totalBalance, before.totalBalance)
        XCTAssertEqual(balance(cash), pesos(2000))
        XCTAssertEqual(after.availableReal, pesos(2000))
        try pendingService.receive(income, amount: pesos(1000), accountID: cash.id)
        XCTAssertEqual(balance(cash), pesos(3000))
        // Ni el préstamo ni su devolución cuentan como gasto o ingreso.
        let totals = StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture)
        XCTAssertEqual(totals.income, .zero)
        XCTAssertEqual(totals.expense, .zero)
    }

    func testDeletingIncomeRemovesLinkedMovements() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 1000)
        let income = try makePending(500, loanFrom: cash)
        try pendingService.receive(income, amount: pesos(200), accountID: cash.id)
        try pendingService.delete(income)
        XCTAssertEqual(balance(cash), pesos(1000))
        XCTAssertEqual(overview().pendingIncome, .zero)
    }
}
