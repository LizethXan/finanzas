import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @AppStorage(SettingsKeys.biometricLock) private var biometricLock = false
    @Query private var payments: [ScheduledPayment]
    @State private var isLocked: Bool

    init() {
        _isLocked = State(initialValue: UserDefaults.standard.bool(forKey: SettingsKeys.biometricLock))
    }

    /// Pagos vencidos que esperan confirmación (se muestran como insignia en Pagos).
    private var dueCount: Int {
        let today = DateUtils.startOfDay(Date())
        return payments.filter { $0.status == .pending && $0.dueDate <= today }.count
    }

    var body: some View {
        @Bindable var router = router
        ZStack {
            TabView(selection: $router.selectedTab) {
                HomeView()
                    .tabItem { Label("Inicio", systemImage: "house") }
                    .tag(AppTab.home)
                AvailableView()
                    .tabItem { Label("Disponible", systemImage: "checkmark.shield") }
                    .tag(AppTab.available)
                MovementsView()
                    .tabItem { Label("Movimientos", systemImage: "list.bullet.rectangle") }
                    .tag(AppTab.movements)
                PaymentsView()
                    .tabItem { Label("Pagos", systemImage: "calendar") }
                    .badge(dueCount)
                    .tag(AppTab.payments)
                StatisticsView()
                    .tabItem { Label("Estadísticas", systemImage: "chart.bar") }
                    .tag(AppTab.statistics)
            }

            if isLocked {
                LockView {
                    withAnimation(.easeOut(duration: 0.25)) { isLocked = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .sheet(item: $router.sheet) { route in
            SheetContent(route: route)
        }
        .task {
            runMaintenance()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                runMaintenance()
            case .background:
                NotificationService.shared.scheduleRefresh(container: context.container, delay: false)
                if biometricLock { isLocked = true }
            default:
                break
            }
        }
    }

    /// Verifica vencimientos sin depender de la ejecución en segundo plano.
    private func runMaintenance() {
        FinanceMaintenance(context: context).run()
        NotificationService.shared.scheduleRefresh(container: context.container)
    }
}

/// Contenido de las hojas globales.
struct SheetContent: View {
    let route: SheetRoute

    var body: some View {
        switch route {
        case let .newMovement(type, accountID, toAccountID):
            MovementFormView(mode: .create(type: type, accountID: accountID, toAccountID: toAccountID))
        case let .editMovement(movement):
            MovementFormView(mode: .edit(movement))
        case .newPendingIncome:
            PendingIncomeFormView(income: nil)
        case let .newObligation(kind):
            ObligationFormView(kind: kind, obligation: nil)
        case .newInstallment:
            InstallmentFormView(plan: nil)
        case let .newAccount(kind):
            AccountFormView(account: nil, initialKind: kind)
        case .settings:
            SettingsView()
        }
    }
}

/// Botón flotante para registrar rápidamente.
struct QuickAddButton: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        Menu {
            Button {
                router.sheet = .newMovement(.expense, accountID: nil)
            } label: {
                Label("Gasto", systemImage: "arrow.up.right")
            }
            Button {
                router.sheet = .newMovement(.income, accountID: nil)
            } label: {
                Label("Ingreso", systemImage: "arrow.down.left")
            }
            Button {
                router.sheet = .newMovement(.transfer, accountID: nil)
            } label: {
                Label("Transferencia", systemImage: "arrow.left.arrow.right")
            }
            Divider()
            Button {
                router.sheet = .newPendingIncome
            } label: {
                Label("Ingreso pendiente", systemImage: "clock.arrow.circlepath")
            }
            Button {
                router.sheet = .newObligation(.recurring)
            } label: {
                Label("Gasto recurrente", systemImage: "arrow.triangle.2.circlepath")
            }
            Button {
                router.sheet = .newObligation(.subscription)
            } label: {
                Label("Suscripción", systemImage: "repeat")
            }
            Button {
                router.sheet = .newInstallment
            } label: {
                Label("Compra a meses", systemImage: "square.stack.3d.up")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.onPrimary)
                .frame(width: 56, height: 56)
                .background(Theme.primary, in: Circle())
                .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Agregar movimiento")
    }
}

extension View {
    /// Coloca el botón de alta rápida sobre la pantalla principal de una pestaña.
    func quickAddOverlay() -> some View {
        overlay(alignment: .bottomTrailing) {
            QuickAddButton()
                .padding(.trailing, 20)
                .padding(.bottom, 16)
        }
    }
}

/// Pantalla de bloqueo con Face ID / Touch ID.
struct LockView: View {
    let onUnlock: () -> Void
    @State private var isAuthenticating = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(Theme.primary)
                Text("Finanzas")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Tu información está protegida.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Button("Desbloquear con \(BiometricAuth.biometryName)") {
                    authenticate()
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 48)
                .padding(.top, 12)
                .disabled(isAuthenticating)
            }
        }
        .task { authenticate() }
    }

    private func authenticate() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task { @MainActor in
            let success = await BiometricAuth.authenticate()
            isAuthenticating = false
            if success { onUnlock() }
        }
    }
}
