import XCTest
import SwiftData
@testable import Finanzas

final class MovementTests: FinanceTestCase {
    func testExpenseAndIncomeUpdateSelectedAccount() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        try ledger.create(MovementDraft(type: .expense, title: "Comida", amount: pesos(300), date: today, accountID: cash.id, categoryID: DefaultCategories.food))
        XCTAssertEqual(balance(cash), pesos(1700))
        try ledger.create(MovementDraft(type: .income, title: "Venta", amount: pesos(800), date: today, accountID: cash.id))
        XCTAssertEqual(balance(cash), pesos(2500))
    }

    func testTransfersDoNotChangeTotalsOrStatistics() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        let card = try makeAccount("Tarjeta", .debit, balance: 1000)
        let before = overview()
        try ledger.create(MovementDraft(type: .transfer, title: "", amount: pesos(500), date: today, accountID: cash.id, toAccountID: card.id))
        let after = overview()
        XCTAssertEqual(balance(cash), pesos(1500))
        XCTAssertEqual(balance(card), pesos(1500))
        XCTAssertEqual(after.totalBalance, before.totalBalance)
        XCTAssertEqual(after.availableReal, before.availableReal)
        let totals = StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture)
        XCTAssertEqual(totals.income, .zero)
        XCTAssertEqual(totals.expense, .zero)
    }

    func testTransferToSameAccountIsRejected() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        XCTAssertThrowsError(try ledger.create(MovementDraft(type: .transfer, amount: pesos(10), accountID: cash.id, toAccountID: cash.id)))
    }

    func testEditingAndDeletingRecalculatesBalances() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        let expense = try ledger.create(MovementDraft(type: .expense, title: "Taxi", amount: pesos(300), date: today, accountID: cash.id))
        var draft = MovementDraft(movement: expense)
        draft.amount = pesos(500)
        try ledger.update(expense, with: draft)
        XCTAssertEqual(balance(cash), pesos(1500))
        try ledger.delete(expense)
        XCTAssertEqual(balance(cash), pesos(2000))
    }

    func testEditingMovesAmountBetweenAccounts() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        let card = try makeAccount("Tarjeta", .debit, balance: 2000)
        let expense = try ledger.create(MovementDraft(type: .expense, title: "Súper", amount: pesos(400), date: today, accountID: cash.id))
        var draft = MovementDraft(movement: expense)
        draft.accountID = card.id
        try ledger.update(expense, with: draft)
        XCTAssertEqual(balance(cash), pesos(2000))
        XCTAssertEqual(balance(card), pesos(1600))
    }

    func testAdjustmentSetsExactBalanceAndIsNotIncome() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        try ledger.adjustBalance(accountID: cash.id, to: pesos(2350), date: today)
        XCTAssertEqual(balance(cash), pesos(2350))
        try ledger.adjustBalance(accountID: cash.id, to: pesos(1000), date: today)
        XCTAssertEqual(balance(cash), pesos(1000))
        let adjustments = repo.movements.filter { $0.type == .adjustment }
        XCTAssertEqual(adjustments.count, 3) // saldo inicial + 2 ajustes
        let totals = StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture)
        XCTAssertEqual(totals.income, .zero)
        XCTAssertEqual(totals.expense, .zero)
    }

    func testInsufficientFundsRequiresConfirmation() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 100)
        let draft = MovementDraft(type: .expense, title: "Zapatos", amount: pesos(500), date: today, accountID: cash.id)
        XCTAssertThrowsError(try ledger.create(draft)) { error in
            XCTAssertEqual(error as? FinanceError, .insufficientFunds(available: pesos(100), required: pesos(500)))
        }
        XCTAssertEqual(balance(cash), pesos(100))
        try ledger.create(draft, allowInsufficient: true)
        XCTAssertEqual(balance(cash), pesos(-400))
    }

    func testDeletingAccountKeepsOtherBalances() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 2000)
        let card = try makeAccount("Tarjeta", .debit, balance: 1000)
        try ledger.create(MovementDraft(type: .transfer, amount: pesos(500), date: today, accountID: card.id, toAccountID: cash.id))
        try ledger.deleteAccount(card, keepHistory: false)
        XCTAssertEqual(balance(cash), pesos(2500))
        XCTAssertNil(repo.account(card.id))
    }
}

final class CreditCardTests: FinanceTestCase {
    func testCreditLimitIsNeverOwnMoney() throws {
        try makeAccount("Crédito", .credit, creditLimit: 30000)
        let state = overview()
        XCTAssertEqual(state.totalBalance, .zero)
        XCTAssertEqual(state.availableReal, .zero)
        XCTAssertEqual(state.creditDebt, .zero)
    }

    func testCreditPurchaseCreatesDebtCountedInAvailable() throws {
        try makeAccount("Nómina", .debit, balance: 10000)
        let credit = try makeAccount("Crédito", .credit, creditLimit: 30000)
        try ledger.create(MovementDraft(type: .expense, title: "Tienda", amount: pesos(1200), date: today, accountID: credit.id))
        let state = overview()
        XCTAssertEqual(state.creditDebt, pesos(1200))
        XCTAssertEqual(state.realMoney, pesos(10000))
        XCTAssertEqual(state.availableReal, pesos(8800))
        // El total de Inicio no suma crédito ni resta deuda.
        XCTAssertEqual(state.totalBalance, pesos(10000))
    }

    func testDebtCanBeExcludedFromAvailable() throws {
        try makeAccount("Nómina", .debit, balance: 10000)
        let credit = try makeAccount("Crédito", .credit, creditLimit: 30000, includeDebt: false)
        try ledger.create(MovementDraft(type: .expense, title: "Tienda", amount: pesos(1200), date: today, accountID: credit.id))
        XCTAssertEqual(overview().availableReal, pesos(10000))
        XCTAssertEqual(overview().creditDebt, pesos(1200))
    }

    func testPayingCardIsTransferAndKeepsAvailable() throws {
        let debit = try makeAccount("Nómina", .debit, balance: 10000)
        let credit = try makeAccount("Crédito", .credit, balance: 3000, creditLimit: 30000)
        XCTAssertEqual(overview().creditDebt, pesos(3000))
        let before = overview().availableReal
        try ledger.create(MovementDraft(type: .transfer, amount: pesos(3000), date: today, accountID: debit.id, toAccountID: credit.id))
        let after = overview()
        XCTAssertEqual(after.creditDebt, .zero)
        XCTAssertEqual(after.availableReal, before)
        XCTAssertEqual(StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture).expense, .zero)
    }

    func testCreditLimitIsEnforcedWithConfirmation() throws {
        let credit = try makeAccount("Crédito", .credit, creditLimit: 1000)
        XCTAssertThrowsError(try ledger.create(MovementDraft(type: .expense, amount: pesos(1500), accountID: credit.id)))
        try ledger.create(MovementDraft(type: .expense, amount: pesos(1500), accountID: credit.id), allowInsufficient: true)
        XCTAssertEqual(overview().creditDebt, pesos(1500))
    }
}
