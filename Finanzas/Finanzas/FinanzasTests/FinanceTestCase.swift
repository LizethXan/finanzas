import XCTest
import SwiftData
@testable import Finanzas

/// Base de las pruebas: base de datos en memoria y una fecha fija como "hoy".
class FinanceTestCase: XCTestCase {
    var container: ModelContainer!
    var context: ModelContext!

    /// Hoy fijo para que las pruebas sean deterministas.
    let today = DateUtils.date(year: 2026, month: 12, day: 4)

    override func setUpWithError() throws {
        try super.setUpWithError()
        container = try AppSchema.makeContainer(inMemory: true)
        context = ModelContext(container)
        CategoryService(context: context).seedDefaults()
        try context.save()
    }

    override func tearDownWithError() throws {
        context = nil
        container = nil
        try super.tearDownWithError()
    }

    // MARK: Servicios

    var repo: FinanceRepository { FinanceRepository(context: context) }
    var ledger: LedgerService { LedgerService(context: context) }
    var pendingService: PendingIncomeService { PendingIncomeService(context: context) }
    var obligationService: ObligationService { ObligationService(context: context) }
    var paymentService: PaymentService { PaymentService(context: context) }
    var installmentService: InstallmentService { InstallmentService(context: context) }

    func overview(on date: Date? = nil, mode: InstallmentCommitmentMode = .allRemaining) -> FinanceOverview {
        repo.overview(today: date ?? today, installmentMode: mode)
    }

    func day(_ offset: Int) -> Date {
        DateUtils.addDays(offset, to: today)
    }

    func pesos(_ value: Int) -> Money {
        Money(pesos: value)
    }

    // MARK: Constructores

    @discardableResult
    func makeAccount(_ name: String, _ kind: AccountKind, balance: Int = 0, creditLimit: Int = 0, includeDebt: Bool = true) throws -> Account {
        try ledger.createAccount(
            name: name,
            kind: kind,
            creditLimit: pesos(creditLimit),
            includeDebtInAvailable: includeDebt,
            openingBalance: pesos(balance),
            date: day(-30)
        )
    }

    @discardableResult
    func makePending(_ amount: Int, expected: Date? = nil, title: String = "Pago pendiente", loanFrom account: Account? = nil) throws -> PendingIncome {
        var draft = PendingIncomeDraft()
        draft.title = title
        draft.debtor = "Juan"
        draft.amount = pesos(amount)
        draft.createdAt = today
        draft.expectedDate = expected ?? day(10)
        if let account {
            draft.isLoan = true
            draft.loanAccountID = account.id
        }
        return try pendingService.create(draft)
    }

    @discardableResult
    func makeObligation(
        _ name: String,
        kind: ObligationKind = .subscription,
        amount: Int,
        frequency: Frequency = .monthly,
        anchor: Date,
        account: Account?,
        autoPay: Bool = true,
        createdOn: Date? = nil
    ) throws -> Obligation {
        var draft = ObligationDraft(kind: kind)
        draft.name = name
        draft.amount = pesos(amount)
        draft.frequency = frequency
        draft.anchorDate = anchor
        draft.startDate = anchor
        draft.paymentAccountID = account?.id
        draft.autoPay = autoPay
        return try obligationService.create(draft, today: createdOn ?? today)
    }

    @discardableResult
    func makePlan(
        _ name: String = "Computadora",
        price: Int,
        total: Int? = nil,
        count: Int,
        firstPayment: Date? = nil,
        account: Account?,
        alreadyPaid: Int = 0
    ) throws -> InstallmentPlan {
        var draft = InstallmentDraft()
        draft.name = name
        draft.price = pesos(price)
        if let total {
            draft.interestType = .withInterest
            draft.totalToPay = pesos(total)
        }
        draft.installmentCount = count
        draft.purchaseDate = today
        draft.firstPaymentDate = firstPayment ?? day(10)
        draft.paymentAccountID = account?.id
        draft.alreadyPaidCount = alreadyPaid
        return try installmentService.create(draft)
    }

    func balance(_ account: Account) -> Money {
        ledger.balance(of: account.id)
    }

    func pendingPayments(obligation: Obligation) -> [ScheduledPayment] {
        repo.payments(forObligation: obligation.id).filter { $0.status == .pending }
    }

    func pendingPayments(plan: InstallmentPlan) -> [ScheduledPayment] {
        repo.payments(forPlan: plan.id).filter { $0.status == .pending }
    }
}
