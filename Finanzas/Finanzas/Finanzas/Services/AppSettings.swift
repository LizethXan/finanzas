import Foundation

/// Claves de preferencias (UserDefaults / @AppStorage).
enum SettingsKeys {
    static let biometricLock = "settings.biometricLock"
    static let notificationsEnabled = "settings.notificationsEnabled"
    static let reminderSameDay = "settings.reminder.sameDay"
    static let reminderOneDay = "settings.reminder.oneDay"
    static let reminderThreeDays = "settings.reminder.threeDays"
    static let reminderFiveDays = "settings.reminder.fiveDays"
    static let reminderHour = "settings.reminder.hour"
    static let reminderMinute = "settings.reminder.minute"
    static let notifyPayments = "settings.notify.payments"
    static let notifyIncomes = "settings.notify.incomes"
    static let notifyInsufficient = "settings.notify.insufficient"
    static let installmentMode = "settings.installmentMode"
    static let demoActive = "settings.demoActive"
}

/// Preferencias leídas desde UserDefaults para los servicios.
struct AppSettings {
    var biometricLock: Bool
    var notificationsEnabled: Bool
    var reminderOffsets: [Int]
    var reminderHour: Int
    var reminderMinute: Int
    var notifyPayments: Bool
    var notifyIncomes: Bool
    var notifyInsufficient: Bool
    var installmentMode: InstallmentCommitmentMode

    static func registerDefaults(_ defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            SettingsKeys.biometricLock: false,
            SettingsKeys.notificationsEnabled: false,
            SettingsKeys.reminderSameDay: true,
            SettingsKeys.reminderOneDay: true,
            SettingsKeys.reminderThreeDays: false,
            SettingsKeys.reminderFiveDays: false,
            SettingsKeys.reminderHour: 9,
            SettingsKeys.reminderMinute: 0,
            SettingsKeys.notifyPayments: true,
            SettingsKeys.notifyIncomes: true,
            SettingsKeys.notifyInsufficient: true,
            SettingsKeys.installmentMode: InstallmentCommitmentMode.allRemaining.rawValue,
            SettingsKeys.demoActive: false
        ])
    }

    static func load(_ defaults: UserDefaults = .standard) -> AppSettings {
        registerDefaults(defaults)
        var offsets: [Int] = []
        if defaults.bool(forKey: SettingsKeys.reminderSameDay) { offsets.append(0) }
        if defaults.bool(forKey: SettingsKeys.reminderOneDay) { offsets.append(1) }
        if defaults.bool(forKey: SettingsKeys.reminderThreeDays) { offsets.append(3) }
        if defaults.bool(forKey: SettingsKeys.reminderFiveDays) { offsets.append(5) }
        let mode = InstallmentCommitmentMode(rawValue: defaults.string(forKey: SettingsKeys.installmentMode) ?? "") ?? .allRemaining
        return AppSettings(
            biometricLock: defaults.bool(forKey: SettingsKeys.biometricLock),
            notificationsEnabled: defaults.bool(forKey: SettingsKeys.notificationsEnabled),
            reminderOffsets: offsets,
            reminderHour: defaults.integer(forKey: SettingsKeys.reminderHour),
            reminderMinute: defaults.integer(forKey: SettingsKeys.reminderMinute),
            notifyPayments: defaults.bool(forKey: SettingsKeys.notifyPayments),
            notifyIncomes: defaults.bool(forKey: SettingsKeys.notifyIncomes),
            notifyInsufficient: defaults.bool(forKey: SettingsKeys.notifyInsufficient),
            installmentMode: mode
        )
    }
}
