import XCTest
import SwiftData
@testable import Finanzas

final class StatisticsTests: FinanceTestCase {
    func testPendingIncomeIsNotIncomeUntilReceived() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 1000)
        let income = try makePending(2000)
        var totals = StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture)
        XCTAssertEqual(totals.income, .zero)
        try pendingService.receive(income, amount: pesos(500), accountID: cash.id, date: today)
        totals = StatisticsCalculator.totals(repo.movements, from: .distantPast, to: .distantFuture)
        XCTAssertEqual(totals.income, pesos(500))
    }

    func testMonthlySummaryAndCategories() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 5000)
        try ledger.create(MovementDraft(type: .expense, title: "Comida", amount: pesos(300), date: today, accountID: cash.id, categoryID: DefaultCategories.food))
        try ledger.create(MovementDraft(type: .expense, title: "Taxi", amount: pesos(100), date: today, accountID: cash.id, categoryID: DefaultCategories.transport))
        try ledger.create(MovementDraft(type: .expense, title: "Cena", amount: pesos(200), date: DateUtils.addMonths(-1, to: today), accountID: cash.id, categoryID: DefaultCategories.food))
        try ledger.create(MovementDraft(type: .income, title: "Sueldo", amount: pesos(1000), date: today, accountID: cash.id))

        let months = StatisticsCalculator.months(endingAt: today, count: 2)
        let summary = StatisticsCalculator.monthly(repo.movements, months: months)
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary[1].expense, pesos(400))
        XCTAssertEqual(summary[1].income, pesos(1000))
        XCTAssertEqual(summary[1].balance, pesos(600))
        XCTAssertEqual(summary[0].expense, pesos(200))

        let categories = StatisticsCalculator.byCategory(repo.movements, from: DateUtils.startOfMonth(today), to: DateUtils.endOfMonthExclusive(today))
        XCTAssertEqual(categories.first?.categoryID, DefaultCategories.food)
        XCTAssertEqual(categories.first?.total, pesos(300))
        XCTAssertEqual(categories.first?.share ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertEqual(StatisticsCalculator.change(current: pesos(400), previous: pesos(200)) ?? 0, 1.0, accuracy: 0.0001)
    }
}

final class PersistenceTests: XCTestCase {
    func testDataSurvivesClosingAndReopening() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("finanzas-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
            }
        }
        let today = DateUtils.date(year: 2026, month: 12, day: 4)

        do {
            let container = try AppSchema.makeContainer(url: url)
            let context = ModelContext(container)
            let ledger = LedgerService(context: context)
            let cash = try ledger.createAccount(name: "Efectivo", kind: .cash, openingBalance: Money(pesos: 2000))
            try ledger.createAccount(name: "Tarjeta", kind: .debit, openingBalance: Money(pesos: 8000))
            var income = PendingIncomeDraft()
            income.title = "Proyecto"
            income.amount = Money(pesos: 2500)
            income.expectedDate = DateUtils.addDays(5, to: today)
            try PendingIncomeService(context: context).create(income)
            try ledger.create(MovementDraft(type: .expense, title: "Comida", amount: Money(pesos: 150), date: today, accountID: cash.id))
            try context.save()
        }

        // Nueva instancia del contenedor, como al cerrar y volver a abrir la app.
        let reopened = try AppSchema.makeContainer(url: url)
        let context = ModelContext(reopened)
        let repo = FinanceRepository(context: context)
        XCTAssertEqual(repo.accounts.count, 2)
        XCTAssertEqual(repo.pendingIncomes.count, 1)
        let state = repo.overview(today: today, installmentMode: .allRemaining)
        XCTAssertEqual(state.cash, Money(pesos: 1850))
        XCTAssertEqual(state.accounts, Money(pesos: 8000))
        XCTAssertEqual(state.totalBalance, Money(pesos: 12350))
        XCTAssertEqual(state.availableReal, Money(pesos: 9850))
    }
}

final class BackupTests: FinanceTestCase {
    func testBackupRoundTripRestoresEverything() throws {
        let card = try makeAccount("Nómina", .debit, balance: 8000)
        try makeAccount("Efectivo", .cash, balance: 2000)
        try makePending(2500)
        try makeObligation("Streaming", amount: 500, anchor: day(5), account: card)
        try makePlan(price: 6000, count: 6, account: card)
        let original = overview()
        let data = try BackupService(context: context).backupData()

        let otherContainer = try AppSchema.makeContainer(inMemory: true)
        let otherContext = ModelContext(otherContainer)
        try BackupService(context: otherContext).restore(from: data)
        let restored = FinanceRepository(context: otherContext).overview(today: today, installmentMode: .allRemaining)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(FinanceRepository(context: otherContext).payments.count, repo.payments.count)
    }

    func testRestoreRejectsInvalidFile() {
        XCTAssertThrowsError(try BackupService(context: context).restore(from: Data("hola".utf8)))
    }

    func testWipeDeletesEverything() throws {
        let card = try makeAccount("Nómina", .debit, balance: 8000)
        try makeObligation("Streaming", amount: 500, anchor: day(5), account: card)
        try BackupService(context: context).wipeAll()
        XCTAssertTrue(repo.accounts.isEmpty)
        XCTAssertTrue(repo.movements.isEmpty)
        XCTAssertTrue(repo.payments.isEmpty)
        XCTAssertTrue(repo.obligations.isEmpty)
    }

    func testCSVEscapesAndSignsAmounts() throws {
        let cash = try makeAccount("Efectivo", .cash, balance: 1000)
        try ledger.create(MovementDraft(type: .expense, title: "Comida, \"especial\"", amount: pesos(120), date: today, accountID: cash.id, categoryID: DefaultCategories.food))
        let csv = BackupService(context: context).movementsCSV()
        XCTAssertTrue(csv.hasPrefix("Fecha,Descripción,Tipo"))
        XCTAssertTrue(csv.contains("\"Comida, \"\"especial\"\"\""))
        XCTAssertTrue(csv.contains("-120.00"))
        XCTAssertTrue(csv.contains("2026-12-04"))
    }
}

final class NotificationPlannerTests: XCTestCase {
    private let today = DateUtils.date(year: 2026, month: 12, day: 4)

    private func settings(offsets: [Int]) -> AppSettings {
        AppSettings(
            biometricLock: false,
            notificationsEnabled: true,
            reminderOffsets: offsets,
            reminderHour: 9,
            reminderMinute: 0,
            notifyPayments: true,
            notifyIncomes: true,
            notifyInsufficient: true,
            installmentMode: .allRemaining
        )
    }

    func testPaymentRemindersRespectOffsets() {
        let payment = NotificationPlanner.PaymentInfo(
            id: UUID(), title: "Renta", amount: Money(pesos: 4000),
            dueDate: DateUtils.addDays(3, to: today), kind: .recurring, accountName: "Nómina", hasSufficientFunds: true
        )
        let now = DateUtils.at(hour: 8, minute: 0, on: today)
        let plan = NotificationPlanner.plan(payments: [payment], incomes: [], settings: settings(offsets: [0, 1, 3, 5]), now: now)
        // 5 días antes ya pasó: quedan el mismo día, 1 día antes y 3 días antes.
        XCTAssertEqual(plan.count, 3)
        XCTAssertEqual(plan.first?.fireDate, DateUtils.at(hour: 9, minute: 0, on: today))
    }

    func testInsufficientFundsAndIncomeNotifications() {
        let payment = NotificationPlanner.PaymentInfo(
            id: UUID(), title: "Gimnasio", amount: Money(pesos: 500),
            dueDate: DateUtils.addDays(2, to: today), kind: .subscription, accountName: "Efectivo", hasSufficientFunds: false
        )
        let income = NotificationPlanner.IncomeInfo(
            id: UUID(), title: "Proyecto", debtor: "Ana", outstanding: Money(pesos: 2500),
            expectedDate: DateUtils.addDays(1, to: today)
        )
        let now = DateUtils.at(hour: 8, minute: 0, on: today)
        let plan = NotificationPlanner.plan(payments: [payment], incomes: [income], settings: settings(offsets: [1]), now: now)
        XCTAssertTrue(plan.contains { $0.identifier.hasPrefix("funds-") })
        XCTAssertTrue(plan.contains { $0.identifier.hasPrefix("income-late-") })
        XCTAssertEqual(plan.filter { $0.identifier.hasPrefix("income-") && !$0.identifier.hasPrefix("income-late-") }.count, 1)
    }

    func testDisabledNotificationsProduceNothing() {
        var config = settings(offsets: [0])
        config.notificationsEnabled = false
        let payment = NotificationPlanner.PaymentInfo(
            id: UUID(), title: "Renta", amount: Money(pesos: 4000),
            dueDate: DateUtils.addDays(3, to: today), kind: .recurring, accountName: nil, hasSufficientFunds: true
        )
        XCTAssertTrue(NotificationPlanner.plan(payments: [payment], incomes: [], settings: config, now: today).isEmpty)
    }

    func testRespectsSystemLimit() {
        let payments = (0..<100).map { index in
            NotificationPlanner.PaymentInfo(
                id: UUID(), title: "Pago \(index)", amount: Money(pesos: 10),
                dueDate: DateUtils.addDays(index + 1, to: today), kind: .recurring, accountName: nil, hasSufficientFunds: true
            )
        }
        let plan = NotificationPlanner.plan(payments: payments, incomes: [], settings: settings(offsets: [0, 1]), now: today)
        XCTAssertEqual(plan.count, NotificationPlanner.maximumPending)
        XCTAssertEqual(plan, plan.sorted { $0.fireDate < $1.fireDate })
    }
}
