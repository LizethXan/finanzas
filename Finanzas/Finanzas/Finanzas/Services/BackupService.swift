import Foundation
import SwiftData

/// Respaldo completo de la información en un archivo JSON.
struct BackupFile: Codable {
    static let currentVersion = 1

    var version: Int = BackupFile.currentVersion
    var createdAt: Date = Date()
    var app: String = "Finanzas"
    var accounts: [AccountDTO] = []
    var movements: [MovementDTO] = []
    var categories: [CategoryDTO] = []
    var pendingIncomes: [PendingIncomeDTO] = []
    var obligations: [ObligationDTO] = []
    var plans: [PlanDTO] = []
    var payments: [PaymentDTO] = []

    struct AccountDTO: Codable {
        var id: UUID; var name: String; var kind: String; var institution: String; var colorIndex: Int
        var creditLimitCents: Int64; var includeDebtInAvailable: Bool; var sortOrder: Int; var createdAt: Date; var isDemo: Bool
    }

    struct MovementDTO: Codable {
        var id: UUID; var title: String; var amountCents: Int64; var date: Date; var type: String
        var accountID: UUID?; var toAccountID: UUID?; var categoryID: UUID?; var notes: String
        var pendingIncomeID: UUID?; var scheduledPaymentID: UUID?; var excludedFromStats: Bool; var createdAt: Date; var isDemo: Bool
    }

    struct CategoryDTO: Codable {
        var id: UUID; var name: String; var icon: String; var isDefault: Bool; var sortOrder: Int
    }

    struct PendingIncomeDTO: Codable {
        var id: UUID; var title: String; var debtor: String; var amountCents: Int64; var createdAt: Date; var expectedDate: Date
        var status: String; var notes: String; var isLoan: Bool; var loanAccountID: UUID?; var receivedAt: Date?; var cancelledAt: Date?; var isDemo: Bool
    }

    struct ObligationDTO: Codable {
        var id: UUID; var name: String; var kind: String; var amountCents: Int64; var frequency: String
        var customInterval: Int; var customUnit: String; var anchorDate: Date; var startDate: Date; var endDate: Date?
        var generationFloor: Date?; var paymentAccountID: UUID?; var categoryID: UUID?; var status: String
        var cancelledAt: Date?; var autoPay: Bool; var notes: String; var createdAt: Date; var isDemo: Bool
    }

    struct PlanDTO: Codable {
        var id: UUID; var name: String; var details: String; var priceCents: Int64; var totalToPayCents: Int64
        var interestType: String; var installmentCount: Int; var originalInstallmentCount: Int; var fixedInstallmentCents: Int64
        var purchaseDate: Date; var firstPaymentDate: Date; var paymentAccountID: UUID?; var categoryID: UUID?
        var autoPay: Bool; var notes: String; var createdAt: Date; var isDemo: Bool
    }

    struct PaymentDTO: Codable {
        var id: UUID; var periodKey: String; var sourceKind: String; var obligationID: UUID?; var planID: UUID?
        var installmentNumber: Int; var title: String; var amountCents: Int64; var dueDate: Date; var status: String
        var paidAt: Date?; var paidMovementID: UUID?; var paidExternally: Bool; var previousInstallmentCount: Int
        var previousFixedCents: Int64; var createdAt: Date; var isDemo: Bool
    }
}

/// Exportación CSV, respaldo, restauración y borrado total.
struct BackupService {
    let context: ModelContext

    private var repo: FinanceRepository { FinanceRepository(context: context) }

    // MARK: Respaldo

    func makeBackup() -> BackupFile {
        var file = BackupFile()
        file.accounts = repo.fetchAll(Account.self).map {
            .init(id: $0.id, name: $0.name, kind: $0.kindRaw, institution: $0.institution, colorIndex: $0.colorIndex,
                  creditLimitCents: $0.creditLimitCents, includeDebtInAvailable: $0.includeDebtInAvailable,
                  sortOrder: $0.sortOrder, createdAt: $0.createdAt, isDemo: $0.isDemo)
        }
        file.movements = repo.movements.map {
            .init(id: $0.id, title: $0.title, amountCents: $0.amountCents, date: $0.date, type: $0.typeRaw,
                  accountID: $0.accountID, toAccountID: $0.toAccountID, categoryID: $0.categoryID, notes: $0.notes,
                  pendingIncomeID: $0.pendingIncomeID, scheduledPaymentID: $0.scheduledPaymentID,
                  excludedFromStats: $0.excludedFromStats, createdAt: $0.createdAt, isDemo: $0.isDemo)
        }
        file.categories = repo.categories.map {
            .init(id: $0.id, name: $0.name, icon: $0.icon, isDefault: $0.isDefault, sortOrder: $0.sortOrder)
        }
        file.pendingIncomes = repo.pendingIncomes.map {
            .init(id: $0.id, title: $0.title, debtor: $0.debtor, amountCents: $0.amountCents, createdAt: $0.createdAt,
                  expectedDate: $0.expectedDate, status: $0.statusRaw, notes: $0.notes, isLoan: $0.isLoan,
                  loanAccountID: $0.loanAccountID, receivedAt: $0.receivedAt, cancelledAt: $0.cancelledAt, isDemo: $0.isDemo)
        }
        file.obligations = repo.obligations.map {
            .init(id: $0.id, name: $0.name, kind: $0.kindRaw, amountCents: $0.amountCents, frequency: $0.frequencyRaw,
                  customInterval: $0.customInterval, customUnit: $0.customUnitRaw, anchorDate: $0.anchorDate,
                  startDate: $0.startDate, endDate: $0.endDate, generationFloor: $0.generationFloor,
                  paymentAccountID: $0.paymentAccountID, categoryID: $0.categoryID, status: $0.statusRaw,
                  cancelledAt: $0.cancelledAt, autoPay: $0.autoPay, notes: $0.notes, createdAt: $0.createdAt, isDemo: $0.isDemo)
        }
        file.plans = repo.plans.map {
            .init(id: $0.id, name: $0.name, details: $0.details, priceCents: $0.priceCents, totalToPayCents: $0.totalToPayCents,
                  interestType: $0.interestTypeRaw, installmentCount: $0.installmentCount,
                  originalInstallmentCount: $0.originalInstallmentCount, fixedInstallmentCents: $0.fixedInstallmentCents,
                  purchaseDate: $0.purchaseDate, firstPaymentDate: $0.firstPaymentDate, paymentAccountID: $0.paymentAccountID,
                  categoryID: $0.categoryID, autoPay: $0.autoPay, notes: $0.notes, createdAt: $0.createdAt, isDemo: $0.isDemo)
        }
        file.payments = repo.payments.map {
            .init(id: $0.id, periodKey: $0.periodKey, sourceKind: $0.sourceKindRaw, obligationID: $0.obligationID,
                  planID: $0.planID, installmentNumber: $0.installmentNumber, title: $0.title, amountCents: $0.amountCents,
                  dueDate: $0.dueDate, status: $0.statusRaw, paidAt: $0.paidAt, paidMovementID: $0.paidMovementID,
                  paidExternally: $0.paidExternally, previousInstallmentCount: $0.previousInstallmentCount,
                  previousFixedCents: $0.previousFixedCents, createdAt: $0.createdAt, isDemo: $0.isDemo)
        }
        return file
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func backupData() throws -> Data {
        try Self.encoder().encode(makeBackup())
    }

    /// Escribe el respaldo en un archivo temporal listo para compartir o guardar en Archivos.
    func writeBackupFile() throws -> URL {
        let name = "Finanzas-respaldo-\(DateUtils.dayKey(Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try backupData().write(to: url, options: .atomic)
        return url
    }

    /// Reemplaza todos los datos por los del respaldo.
    func restore(from data: Data) throws {
        let file: BackupFile
        do {
            file = try Self.decoder().decode(BackupFile.self, from: data)
        } catch {
            throw FinanceError.invalidOperation("El archivo no es un respaldo válido de Finanzas.")
        }
        guard file.version <= BackupFile.currentVersion else {
            throw FinanceError.invalidOperation("El respaldo proviene de una versión más reciente de la app.")
        }
        try wipeAll(resetFlags: false)

        for item in file.accounts {
            let account = Account(id: item.id, name: item.name, kind: AccountKind(rawValue: item.kind) ?? .debit,
                                  institution: item.institution, colorIndex: item.colorIndex,
                                  creditLimit: Money(cents: item.creditLimitCents),
                                  includeDebtInAvailable: item.includeDebtInAvailable, sortOrder: item.sortOrder,
                                  createdAt: item.createdAt, isDemo: item.isDemo)
            context.insert(account)
        }
        for item in file.categories {
            context.insert(SpendingCategory(id: item.id, name: item.name, icon: item.icon, isDefault: item.isDefault, sortOrder: item.sortOrder))
        }
        for item in file.movements {
            let movement = Movement(id: item.id, type: MovementType(rawValue: item.type) ?? .expense, title: item.title,
                                    amount: Money(cents: item.amountCents), date: item.date, accountID: item.accountID,
                                    toAccountID: item.toAccountID, categoryID: item.categoryID, notes: item.notes,
                                    pendingIncomeID: item.pendingIncomeID, scheduledPaymentID: item.scheduledPaymentID,
                                    excludedFromStats: item.excludedFromStats, createdAt: item.createdAt, isDemo: item.isDemo)
            context.insert(movement)
        }
        for item in file.pendingIncomes {
            let income = PendingIncome(id: item.id, title: item.title, debtor: item.debtor, amount: Money(cents: item.amountCents),
                                       createdAt: item.createdAt, expectedDate: item.expectedDate, notes: item.notes,
                                       isLoan: item.isLoan, loanAccountID: item.loanAccountID, isDemo: item.isDemo)
            income.statusRaw = item.status
            income.receivedAt = item.receivedAt
            income.cancelledAt = item.cancelledAt
            context.insert(income)
        }
        for item in file.obligations {
            let obligation = Obligation(id: item.id, name: item.name, kind: ObligationKind(rawValue: item.kind) ?? .recurring,
                                        amount: Money(cents: item.amountCents), frequency: Frequency(rawValue: item.frequency) ?? .monthly,
                                        customInterval: item.customInterval, customUnit: CustomUnit(rawValue: item.customUnit) ?? .months,
                                        anchorDate: item.anchorDate, startDate: item.startDate, endDate: item.endDate,
                                        paymentAccountID: item.paymentAccountID, categoryID: item.categoryID, autoPay: item.autoPay,
                                        notes: item.notes, createdAt: item.createdAt, isDemo: item.isDemo)
            obligation.generationFloor = item.generationFloor
            obligation.statusRaw = item.status
            obligation.cancelledAt = item.cancelledAt
            context.insert(obligation)
        }
        for item in file.plans {
            let plan = InstallmentPlan(id: item.id, name: item.name, details: item.details, price: Money(cents: item.priceCents),
                                       totalToPay: Money(cents: item.totalToPayCents),
                                       interestType: InstallmentInterestType(rawValue: item.interestType) ?? .interestFree,
                                       installmentCount: item.installmentCount, purchaseDate: item.purchaseDate,
                                       firstPaymentDate: item.firstPaymentDate, paymentAccountID: item.paymentAccountID,
                                       categoryID: item.categoryID, autoPay: item.autoPay, notes: item.notes,
                                       createdAt: item.createdAt, isDemo: item.isDemo)
            plan.originalInstallmentCount = item.originalInstallmentCount
            plan.fixedInstallmentCents = item.fixedInstallmentCents
            context.insert(plan)
        }
        for item in file.payments {
            let payment = ScheduledPayment(id: item.id, periodKey: item.periodKey,
                                           sourceKind: CommitmentKind(rawValue: item.sourceKind) ?? .recurring,
                                           obligationID: item.obligationID, planID: item.planID,
                                           installmentNumber: item.installmentNumber, title: item.title,
                                           amount: Money(cents: item.amountCents), dueDate: item.dueDate,
                                           createdAt: item.createdAt, isDemo: item.isDemo)
            payment.statusRaw = item.status
            payment.paidAt = item.paidAt
            payment.paidMovementID = item.paidMovementID
            payment.paidExternally = item.paidExternally
            payment.previousInstallmentCount = item.previousInstallmentCount
            payment.previousFixedCents = item.previousFixedCents
            context.insert(payment)
        }
        try context.save()
        CategoryService(context: context).seedDefaults()
        UserDefaults.standard.set(file.accounts.contains { $0.isDemo }, forKey: SettingsKeys.demoActive)
        try repo.save()
    }

    // MARK: Borrado

    /// Elimina toda la información de la app.
    func wipeAll(resetFlags: Bool = true) throws {
        for item in repo.movements { context.delete(item) }
        for item in repo.payments { context.delete(item) }
        for item in repo.plans { context.delete(item) }
        for item in repo.obligations { context.delete(item) }
        for item in repo.pendingIncomes { context.delete(item) }
        for item in repo.fetchAll(Account.self) { context.delete(item) }
        for item in repo.categories { context.delete(item) }
        try context.save()
        if resetFlags {
            UserDefaults.standard.set(false, forKey: "maintenance.cashCreated")
            UserDefaults.standard.set(false, forKey: SettingsKeys.demoActive)
        }
    }

    // MARK: CSV

    func movementsCSV() -> String {
        let accounts = Dictionary(repo.fetchAll(Account.self).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let categories = Dictionary(repo.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var lines = ["Fecha,Descripción,Tipo,Categoría,Cuenta,Cuenta destino,Importe,Moneda,Notas"]
        for movement in repo.movements.sorted(by: { $0.date > $1.date }) {
            let signed: Money
            switch movement.type {
            case .income, .pendingReceipt, .adjustment: signed = movement.amount
            case .expense, .loan: signed = -movement.amount
            case .transfer: signed = movement.amount
            }
            let fields = [
                DateUtils.dayKey(movement.date),
                movement.title,
                movement.type.title,
                movement.categoryID.flatMap { categories[$0] } ?? "",
                movement.accountID.flatMap { accounts[$0] } ?? "",
                movement.toAccountID.flatMap { accounts[$0] } ?? "",
                Self.plainNumber(signed),
                "MXN",
                movement.notes
            ]
            lines.append(fields.map(Self.escapeCSV).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    func writeCSVFile() throws -> URL {
        let name = "Finanzas-movimientos-\(DateUtils.dayKey(Date())).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        // BOM para que Excel reconozca los acentos.
        let content = "\u{FEFF}" + movementsCSV()
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func plainNumber(_ money: Money) -> String {
        let negative = money.cents < 0
        let value = negative ? -money.cents : money.cents
        let centavos = value % 100
        let fraction = centavos < 10 ? "0\(centavos)" : "\(centavos)"
        return "\(negative ? "-" : "")\(value / 100).\(fraction)"
    }

    static func escapeCSV(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}
