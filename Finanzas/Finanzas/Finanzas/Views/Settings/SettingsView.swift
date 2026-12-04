import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.biometricLock) private var biometricLock = false
    @AppStorage(SettingsKeys.notificationsEnabled) private var notificationsEnabled = false
    @AppStorage(SettingsKeys.reminderSameDay) private var reminderSameDay = true
    @AppStorage(SettingsKeys.reminderOneDay) private var reminderOneDay = true
    @AppStorage(SettingsKeys.reminderThreeDays) private var reminderThreeDays = false
    @AppStorage(SettingsKeys.reminderFiveDays) private var reminderFiveDays = false
    @AppStorage(SettingsKeys.reminderHour) private var reminderHour = 9
    @AppStorage(SettingsKeys.reminderMinute) private var reminderMinute = 0
    @AppStorage(SettingsKeys.notifyPayments) private var notifyPayments = true
    @AppStorage(SettingsKeys.notifyIncomes) private var notifyIncomes = true
    @AppStorage(SettingsKeys.notifyInsufficient) private var notifyInsufficient = true
    @AppStorage(SettingsKeys.installmentMode) private var installmentModeRaw = InstallmentCommitmentMode.allRemaining.rawValue
    @AppStorage(SettingsKeys.demoActive) private var demoActive = false

    @State private var shareFile: ShareableFile?
    @State private var showImporter = false
    @State private var pendingRestoreData: Data?
    @State private var confirmRestore = false
    @State private var showWipe = false
    @State private var wipeText = ""
    @State private var notificationsDenied = false
    @State private var infoMessage: String?
    @State private var feedback = ActionFeedback()

    private var reminderTime: Binding<Date> {
        Binding(
            get: { DateUtils.at(hour: reminderHour, minute: reminderMinute, on: Date()) },
            set: { date in
                reminderHour = DateUtils.calendar.component(.hour, from: date)
                reminderMinute = DateUtils.calendar.component(.minute, from: date)
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Bloquear con \(BiometricAuth.biometryName)", isOn: Binding(
                        get: { biometricLock },
                        set: { newValue in setBiometricLock(newValue) }
                    ))
                } header: {
                    Text("Seguridad")
                } footer: {
                    Text("La app no solicita contraseñas bancarias ni guarda números de tarjeta. Toda la información se guarda solo en este iPhone.")
                }

                Section {
                    Toggle("Recordatorios", isOn: Binding(
                        get: { notificationsEnabled },
                        set: { newValue in setNotifications(newValue) }
                    ))
                    if notificationsEnabled {
                        Toggle("El mismo día", isOn: $reminderSameDay)
                        Toggle("1 día antes", isOn: $reminderOneDay)
                        Toggle("3 días antes", isOn: $reminderThreeDays)
                        Toggle("5 días antes", isOn: $reminderFiveDays)
                        DatePicker("Hora", selection: reminderTime, displayedComponents: .hourAndMinute)
                        Toggle("Pagos, suscripciones y mensualidades", isOn: $notifyPayments)
                        Toggle("Ingresos próximos y retrasados", isOn: $notifyIncomes)
                        Toggle("Saldo insuficiente", isOn: $notifyInsufficient)
                    }
                    if notificationsDenied {
                        Button("Permitir notificaciones en Ajustes") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                } header: {
                    Text("Notificaciones")
                } footer: {
                    Text("Los recordatorios son notificaciones locales. Los pagos se registran al abrir la app, porque iOS no permite ejecutar la app en segundo plano a una hora exacta.")
                }

                Section {
                    Picker("Compras a meses", selection: $installmentModeRaw) {
                        ForEach(InstallmentCommitmentMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                } header: {
                    Text("Disponible real")
                } footer: {
                    Text("Elige si el disponible real descuenta todas las mensualidades pendientes o solo la próxima.")
                }

                Section("Organización") {
                    NavigationLink("Categorías") {
                        CategoriesView()
                    }
                }

                Section {
                    Button {
                        exportCSV()
                    } label: {
                        Label("Exportar movimientos (CSV)", systemImage: "tablecells")
                    }
                    Button {
                        exportBackup()
                    } label: {
                        Label("Crear respaldo", systemImage: "externaldrive")
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("Restaurar respaldo", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Datos")
                } footer: {
                    Text("Guarda el respaldo en Archivos o iCloud Drive. Restaurar reemplaza toda la información actual.")
                }

                Section {
                    if demoActive {
                        Button("Eliminar datos de demostración", role: .destructive) {
                            feedback.run { _ in try DemoDataService(context: context).remove() }
                        }
                    } else {
                        Button("Cargar datos de demostración") {
                            feedback.run { _ in try DemoDataService(context: context).load() }
                        }
                    }
                } header: {
                    Text("Demostración")
                } footer: {
                    Text("Los datos de demostración están marcados como tales y se eliminan sin afectar tu información.")
                }

                Section {
                    Button("Borrar todos los datos", role: .destructive) {
                        wipeText = ""
                        showWipe = true
                    }
                }

                Section {
                    LabeledContent("Versión", value: appVersion)
                    LabeledContent("Moneda", value: "Pesos mexicanos (MXN)")
                    LabeledContent("Almacenamiento", value: "Local, sin conexión")
                }
            }
            .navigationTitle("Configuración")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .sheet(item: $shareFile) { file in
                ShareSheet(items: [file.url])
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .confirmationDialog("Restaurar respaldo", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Reemplazar mis datos", role: .destructive) {
                    if let data = pendingRestoreData {
                        feedback.run({ _ in try BackupService(context: context).restore(from: data) }, onSuccess: {
                            infoMessage = "Respaldo restaurado correctamente."
                        })
                    }
                    pendingRestoreData = nil
                }
                Button("Cancelar", role: .cancel) { pendingRestoreData = nil }
            } message: {
                Text("Toda la información actual se reemplazará por la del respaldo.")
            }
            .alert("Borrar todos los datos", isPresented: $showWipe) {
                TextField("Escribe BORRAR", text: $wipeText)
                    .textInputAutocapitalization(.characters)
                Button("Cancelar", role: .cancel) {}
                Button("Borrar", role: .destructive) {
                    guard wipeText.trimmed.uppercased() == "BORRAR" else {
                        infoMessage = "No se borró nada. Escribe BORRAR para confirmar."
                        return
                    }
                    feedback.run({ _ in
                        try BackupService(context: context).wipeAll()
                        FinanceMaintenance(context: context).run()
                    }, onSuccess: {
                        infoMessage = "Se eliminó toda la información."
                    })
                }
            } message: {
                Text("Se eliminarán cuentas, movimientos, pagos, ingresos pendientes y categorías personalizadas. Esta acción no se puede deshacer.")
            }
            .alert("Listo", isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(infoMessage ?? "")
            }
            .actionFeedback(feedback)
            .onChange(of: notificationSignature) { _, _ in
                NotificationService.shared.scheduleRefresh(container: context.container)
            }
        }
    }

    /// Cambia cuando cambia cualquier preferencia de notificaciones.
    private var notificationSignature: String {
        "\(notificationsEnabled)\(reminderSameDay)\(reminderOneDay)\(reminderThreeDays)\(reminderFiveDays)\(reminderHour):\(reminderMinute)\(notifyPayments)\(notifyIncomes)\(notifyInsufficient)"
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func setBiometricLock(_ enabled: Bool) {
        guard enabled else {
            biometricLock = false
            return
        }
        guard BiometricAuth.isAvailable else {
            infoMessage = "Configura un código o Face ID en tu iPhone para activar el bloqueo."
            return
        }
        Task { @MainActor in
            if await BiometricAuth.authenticate(reason: "Confirma para activar el bloqueo") {
                biometricLock = true
            }
        }
    }

    private func setNotifications(_ enabled: Bool) {
        guard enabled else {
            notificationsEnabled = false
            NotificationService.shared.cancelAll()
            return
        }
        Task { @MainActor in
            let granted = await NotificationService.shared.requestAuthorization()
            notificationsEnabled = granted
            notificationsDenied = !granted
        }
    }

    private func exportCSV() {
        feedback.run { _ in
            let url = try BackupService(context: context).writeCSVFile()
            shareFile = ShareableFile(url: url)
        }
    }

    private func exportBackup() {
        feedback.run { _ in
            let url = try BackupService(context: context).writeBackupFile()
            shareFile = ShareableFile(url: url)
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                pendingRestoreData = try Data(contentsOf: url)
                confirmRestore = true
            } catch {
                feedback.present(error)
            }
        case let .failure(error):
            feedback.present(error)
        }
    }
}

/// Categorías predeterminadas y personalizadas.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @State private var editing: SpendingCategory?
    @State private var showNew = false
    @State private var feedback = ActionFeedback()

    var body: some View {
        List {
            Section("Predeterminadas") {
                ForEach(categories.filter(\.isDefault)) { category in
                    Label(category.name, systemImage: category.icon)
                }
            }
            Section("Personalizadas") {
                let custom = categories.filter { !$0.isDefault }
                if custom.isEmpty {
                    Text("Aún no has creado categorías.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(custom) { category in
                    Button {
                        editing = category
                    } label: {
                        Label(category.name, systemImage: category.icon)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            feedback.run { _ in try CategoryService(context: context).delete(category) }
                        } label: {
                            Label("Eliminar", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("Categorías")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showNew) {
            CategoryFormView(category: nil)
        }
        .sheet(item: $editing) { category in
            CategoryFormView(category: category)
        }
        .actionFeedback(feedback)
    }
}

struct CategoryFormView: View {
    let category: SpendingCategory?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String
    @State private var feedback = ActionFeedback()

    init(category: SpendingCategory?) {
        self.category = category
        _name = State(initialValue: category?.name ?? "")
        _icon = State(initialValue: category?.icon ?? "tag")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $name)
                }
                Section("Icono") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(DefaultCategories.iconChoices, id: \.self) { symbol in
                            Image(systemName: symbol)
                                .font(.system(size: 18))
                                .frame(width: 40, height: 40)
                                .foregroundStyle(symbol == icon ? Theme.onPrimary : Theme.primary)
                                .background(symbol == icon ? Theme.primary : Theme.softGreen, in: Circle())
                                .onTapGesture { icon = symbol }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle(category == nil ? "Nueva categoría" : "Editar categoría")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(name.trimmed.isEmpty)
                }
            }
            .actionFeedback(feedback)
        }
    }

    private func save() {
        feedback.run({ _ in
            let service = CategoryService(context: context)
            if let category {
                try service.update(category, name: name, icon: icon)
            } else {
                try service.create(name: name, icon: icon)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}
