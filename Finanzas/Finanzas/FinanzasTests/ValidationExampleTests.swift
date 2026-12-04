import XCTest
import SwiftData
@testable import Finanzas

/// Ejemplo general obligatorio del documento de requisitos. Los resultados deben coincidir exactamente.
final class ValidationExampleTests: FinanceTestCase {
    func testMandatoryExampleMatchesExactly() throws {
        // Estado inicial: Efectivo $2,000 · Tarjetas $8,000 · Pendientes $2,500 · Compromisos $1,500.
        try makeAccount("Efectivo", .cash, balance: 2000)
        let card = try makeAccount("Nómina", .debit, balance: 8000)
        let income = try makePending(2500)
        let subscription = try makeObligation("Streaming", kind: .subscription, amount: 500, anchor: day(5), account: card)
        try makeObligation("Internet", kind: .recurring, amount: 1000, anchor: day(10), account: card)

        var state = overview()
        XCTAssertEqual(state.cash, pesos(2000))
        XCTAssertEqual(state.accounts, pesos(8000))
        XCTAssertEqual(state.pendingIncome, pesos(2500))
        XCTAssertEqual(state.commitments.total, pesos(1500))
        // Inicio: Saldo total = $12,500.
        XCTAssertEqual(state.totalBalance, pesos(12500))
        // Disponible real: $2,000 + $8,000 − $1,500 = $8,500.
        XCTAssertEqual(state.availableReal, pesos(8500))

        // Recibo los $2,500 en una tarjeta.
        try pendingService.receive(income, amount: pesos(2500), accountID: card.id, date: today)
        state = overview()
        XCTAssertEqual(state.cash, pesos(2000))
        XCTAssertEqual(state.accounts, pesos(10500))
        XCTAssertEqual(state.pendingIncome, .zero)
        XCTAssertEqual(state.commitments.total, pesos(1500))
        XCTAssertEqual(state.totalBalance, pesos(12500))
        XCTAssertEqual(state.availableReal, pesos(11000))

        // Pago un compromiso de $500.
        let period = try XCTUnwrap(pendingPayments(obligation: subscription).first)
        try paymentService.pay(period, accountID: card.id, date: today)
        obligationService.syncAll(today: today)
        state = overview()
        XCTAssertEqual(state.realMoney, pesos(12000))
        XCTAssertEqual(state.pendingIncome, .zero)
        XCTAssertEqual(state.commitments.total, pesos(1000))
        XCTAssertEqual(state.totalBalance, pesos(12000))
        XCTAssertEqual(state.availableReal, pesos(11000))
    }

    func testAvailableNeverIncludesPendingIncome() throws {
        try makeAccount("Efectivo", .cash, balance: 1000)
        try makePending(5000)
        let state = overview()
        XCTAssertEqual(state.totalBalance, pesos(6000))
        XCTAssertEqual(state.availableReal, pesos(1000))
    }

    func testCommitmentsDeductFromRegistrationWithoutTouchingRealMoney() throws {
        let card = try makeAccount("Nómina", .debit, balance: 10000)
        try makeObligation("Renta", kind: .recurring, amount: 4000, anchor: day(20), account: card, autoPay: false)
        let state = overview()
        XCTAssertEqual(balance(card), pesos(10000))
        XCTAssertEqual(state.realMoney, pesos(10000))
        XCTAssertEqual(state.availableReal, pesos(6000))
    }
}
