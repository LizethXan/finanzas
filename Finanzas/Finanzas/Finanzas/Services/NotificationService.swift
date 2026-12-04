import Foundation
import SwiftData
import UserNotifications

/// Notificación local planificada.
struct PlannedNotification: Equatable {
    var identifier: String
    var title: String
    var body: String
    var fireDate: Date
}

/// Decide qué recordatorios programar. Es una función pura para poder probarla.
enum NotificationPlanner {
    /// iOS permite como máximo 64 notificaciones locales pendientes por app.
    static let maximumPending = 60

    struct PaymentInfo {
        var id: UUID
        var title: String
        var amount: Money
        var dueDate: Date
        var kind: CommitmentKind
        var accountName: String?
        var hasSufficientFunds: Bool
    }

    struct IncomeInfo {
        var id: UUID
        var title: String
        var debtor: String
        var outstanding: Money
        var expectedDate: Date
    }

    static func plan(payments: [PaymentInfo], incomes: [IncomeInfo], settings: AppSettings, now: Date) -> [PlannedNotification] {
        guard settings.notificationsEnabled else { return [] }
        var result: [PlannedNotification] = []
        let offsets = settings.reminderOffsets.sorted()

        func fireDate(for day: Date, offset: Int) -> Date {
            DateUtils.at(hour: settings.reminderHour, minute: settings.reminderMinute, on: DateUtils.addDays(-offset, to: day))
        }

        func whenText(_ offset: Int) -> String {
            switch offset {
            case 0: return "hoy"
            case 1: return "mañana"
            default: return "en \(offset) días"
            }
        }

        if settings.notifyPayments {
            for payment in payments {
                let label: String
                switch payment.kind {
                case .subscription: label = "Suscripción"
                case .recurring: label = "Pago recurrente"
                case .oneTime: label = "Pago programado"
                case .installment: label = "Mensualidad"
                }
                for offset in offsets {
                    let date = fireDate(for: payment.dueDate, offset: offset)
                    guard date > now else { continue }
                    result.append(PlannedNotification(
                        identifier: "payment-\(payment.id.uuidString)-\(offset)",
                        title: "\(label): \(payment.title)",
                        body: "\(payment.amount.display) vence \(whenText(offset)).",
                        fireDate: date
                    ))
                }
                if settings.notifyInsufficient && !payment.hasSufficientFunds {
                    let firstOffset = offsets.last ?? 0
                    var date = fireDate(for: payment.dueDate, offset: firstOffset)
                    if date <= now {
                        date = now.addingTimeInterval(60)
                    }
                    if DateUtils.startOfDay(payment.dueDate) >= DateUtils.startOfDay(now) {
                        let account = payment.accountName.map { " en \($0)" } ?? ""
                        result.append(PlannedNotification(
                            identifier: "funds-\(payment.id.uuidString)",
                            title: "Saldo insuficiente",
                            body: "No tienes saldo suficiente\(account) para pagar \(payment.title) (\(payment.amount.display)).",
                            fireDate: date
                        ))
                    }
                }
            }
        }

        if settings.notifyIncomes {
            for income in incomes {
                let who = income.debtor.isEmpty ? "" : " de \(income.debtor)"
                for offset in offsets {
                    let date = fireDate(for: income.expectedDate, offset: offset)
                    guard date > now else { continue }
                    result.append(PlannedNotification(
                        identifier: "income-\(income.id.uuidString)-\(offset)",
                        title: "Ingreso próximo",
                        body: "Esperas recibir \(income.outstanding.display)\(who) \(whenText(offset)): \(income.title).",
                        fireDate: date
                    ))
                }
                let overdueDate = fireDate(for: DateUtils.addDays(1, to: income.expectedDate), offset: 0)
                if overdueDate > now {
                    result.append(PlannedNotification(
                        identifier: "income-late-\(income.id.uuidString)",
                        title: "Ingreso retrasado",
                        body: "No se ha registrado la recepción de \(income.outstanding.display)\(who): \(income.title).",
                        fireDate: overdueDate
                    ))
                }
            }
        }

        return Array(result.sorted { $0.fireDate < $1.fireDate }.prefix(maximumPending))
    }
}

/// Programa notificaciones locales de iOS. No requiere servidores.
final class NotificationService {
    static let shared = NotificationService()

    private var pendingTask: Task<Void, Never>?

    private init() {}

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// Reprograma todas las notificaciones a partir de los datos actuales (con una breve espera
    /// para agrupar varios cambios seguidos).
    @MainActor
    func scheduleRefresh(container: ModelContainer, delay: Bool = true) {
        pendingTask?.cancel()
        pendingTask = Task { @MainActor in
            if delay {
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            guard !Task.isCancelled else { return }
            let planned = Self.buildPlan(context: container.mainContext, now: Date())
            await Self.apply(planned)
        }
    }

    static func buildPlan(context: ModelContext, now: Date) -> [PlannedNotification] {
        let settings = AppSettings.load()
        guard settings.notificationsEnabled else { return [] }
        let repo = FinanceRepository(context: context)
        let ledger = LedgerService(context: context)
        let accounts = repo.accounts
        let todayStart = DateUtils.startOfDay(now)

        let payments: [NotificationPlanner.PaymentInfo] = repo.payments
            .filter { $0.status == .pending && $0.dueDate >= todayStart }
            .map { payment in
                let accountID = PaymentService(context: context).defaultAccountID(for: payment)
                let account = accounts.first { $0.id == accountID }
                var sufficient = true
                if let account, let funds = ledger.availableFunds(for: account) {
                    sufficient = funds >= payment.amount
                }
                return NotificationPlanner.PaymentInfo(
                    id: payment.id,
                    title: payment.title,
                    amount: payment.amount,
                    dueDate: payment.dueDate,
                    kind: payment.sourceKind,
                    accountName: account?.name,
                    hasSufficientFunds: sufficient
                )
            }

        let incomeService = PendingIncomeService(context: context)
        let incomes: [NotificationPlanner.IncomeInfo] = repo.pendingIncomes
            .filter { $0.status == .pending }
            .map { income in
                NotificationPlanner.IncomeInfo(
                    id: income.id,
                    title: income.title,
                    debtor: income.debtor,
                    outstanding: incomeService.outstanding(income),
                    expectedDate: income.expectedDate
                )
            }

        return NotificationPlanner.plan(payments: payments, incomes: incomes, settings: settings, now: now)
    }

    static func apply(_ planned: [PlannedNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard !planned.isEmpty else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        for item in planned {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            let components = DateUtils.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
