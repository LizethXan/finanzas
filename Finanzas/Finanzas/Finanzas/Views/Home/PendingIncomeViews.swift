import SwiftUI
import SwiftData

// MARK: - Lista

/// Dinero que me deben o espero recibir, y quién me lo debe.
struct PendingIncomeListView: View {
    @Environment(AppRouter.self) private var router
    @Query(sort: \PendingIncome.expectedDate) private var incomes: [PendingIncome]
    @Query private var movements: [Movement]
    @State private var filter: Filter = .active

    enum Filter: String, CaseIterable, Identifiable {
        case active, received, cancelled
        var id: String { rawValue }
        var title: String {
            switch self {
            case .active: return "Pendientes"
            case .received: return "Recibidos"
            case .cancelled: return "Cancelados"
            }
        }
    }

    var body: some View {
        let received = LedgerCalculator.receivedByPendingIncome(movements)
        let outstanding: (PendingIncome) -> Money = { income in
            LedgerCalculator.outstanding(amount: income.amount, received: received[income.id] ?? .zero, status: income.status)
        }
        let active = incomes.filter { $0.status == .pending }
        let totalPending = active.sum(outstanding)
        let overdue = active.filter { $0.displayStatus() == .overdue }.sum(outstanding)
        let filtered = incomes.filter { income in
            switch filter {
            case .active: return income.status == .pending
            case .received: return income.status == .received
            case .cancelled: return income.status == .cancelled
            }
        }

        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Pendiente por recibir")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    MoneyText(money: totalPending, font: .largeAmount)
                    if overdue.isPositive {
                        Text("\(overdue.display) retrasado")
                            .font(.footnote)
                            .foregroundStyle(Theme.negative)
                    }
                    Text("Suma al saldo total de Inicio, pero no al disponible real hasta que lo recibas.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 6)
            }

            if !active.isEmpty {
                Section("Quién me debe") {
                    let groups = Dictionary(grouping: active) { $0.debtor.isEmpty ? "Sin especificar" : $0.debtor }
                    ForEach(groups.keys.sorted(), id: \.self) { debtor in
                        let items = groups[debtor] ?? []
                        HStack {
                            IconBadge(systemName: "person", tint: Theme.sage, background: Theme.softGreen, size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(debtor).font(.subheadline.weight(.medium))
                                Text(items.count == 1 ? "1 registro" : "\(items.count) registros")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            MoneyText(money: items.sum(outstanding), font: .smallAmount)
                        }
                    }
                }
            }

            Section {
                Picker("Estado", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if filtered.isEmpty {
                    EmptyStateView(icon: "tray", title: "Sin registros")
                } else {
                    ForEach(filtered) { income in
                        NavigationLink(value: PendingIncomeRoute.detail(income.id)) {
                            PendingIncomeRow(income: income, outstanding: outstanding(income))
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Ingresos pendientes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    router.sheet = .newPendingIncome
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Nuevo ingreso pendiente")
            }
        }
    }
}

// MARK: - Detalle

struct PendingIncomeDetailView: View {
    let incomeID: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var incomes: [PendingIncome]
    @Query private var movements: [Movement]
    @Query private var accounts: [Account]
    @Query private var categories: [SpendingCategory]
    @Environment(AppRouter.self) private var router
    @State private var showReceive = false
    @State private var showEdit = false
    @State private var confirmCancel = false
    @State private var confirmDelete = false
    @State private var feedback = ActionFeedback()

    private var income: PendingIncome? { incomes.first { $0.id == incomeID } }

    var body: some View {
        Group {
            if let income {
                content(income)
            } else {
                EmptyStateView(icon: "questionmark.circle", title: "El registro ya no existe")
            }
        }
        .screenBackground()
        .actionFeedback(feedback)
    }

    @ViewBuilder
    private func content(_ income: PendingIncome) -> some View {
        let linked = movements.filter { $0.pendingIncomeID == income.id }.sorted { $0.date > $1.date }
        let received = linked.filter { $0.type == .pendingReceipt }.sum { $0.amount }
        let outstanding = LedgerCalculator.outstanding(amount: income.amount, received: received, status: income.status)
        let status = income.displayStatus()

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(income.debtor.isEmpty ? "Ingreso pendiente" : income.debtor)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        StatusBadge(text: status.title, color: status == .overdue ? Theme.negative : (status == .cancelled ? Theme.textSecondary : Theme.primary))
                    }
                    Text(status == .pending || status == .overdue ? "Por recibir" : "Importe")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    MoneyText(money: status == .pending || status == .overdue ? outstanding : income.amount, font: .largeAmount)
                    ProgressBar(value: received.ratio(to: income.amount))
                    VStack(spacing: 8) {
                        BreakdownLine(title: "Importe total", money: income.amount)
                        BreakdownLine(title: "Recibido", money: received)
                        BreakdownLine(title: "Pendiente", money: outstanding)
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Datos") {
                LabeledContent("Registrado", value: DateText.dayMonthYear(income.createdAt))
                LabeledContent("Fecha estimada", value: DateText.dayMonthYear(income.expectedDate))
                if income.isLoan {
                    LabeledContent("Préstamo desde", value: accounts.first { $0.id == income.loanAccountID }?.name ?? "Cuenta eliminada")
                }
                if let cancelledAt = income.cancelledAt, income.status == .cancelled {
                    LabeledContent("Cancelado", value: DateText.dayMonthYear(cancelledAt))
                }
                if !income.notes.isEmpty {
                    Text(income.notes)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Section {
                if income.status == .pending {
                    Button {
                        showReceive = true
                    } label: {
                        Label("Registrar recepción", systemImage: "tray.and.arrow.down")
                    }
                }
                Button {
                    showEdit = true
                } label: {
                    Label("Editar", systemImage: "pencil")
                }
                if income.status == .pending {
                    Button(role: .destructive) {
                        confirmCancel = true
                    } label: {
                        Label("Cancelar ingreso", systemImage: "xmark.circle")
                    }
                }
                if income.status == .cancelled {
                    Button {
                        feedback.run { _ in try PendingIncomeService(context: context).reactivate(income) }
                    } label: {
                        Label("Reactivar", systemImage: "arrow.uturn.backward")
                    }
                }
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Eliminar registro", systemImage: "trash")
                }
            }

            Section("Historial") {
                if linked.isEmpty {
                    Text("Aún no se ha recibido ningún pago.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(linked) { movement in
                        Button {
                            router.sheet = .editMovement(movement)
                        } label: {
                            MovementRow(
                                movement: movement,
                                category: categories.first { $0.id == movement.categoryID },
                                accountName: accounts.first { $0.id == movement.accountID }?.name
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(income.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showReceive) {
            ReceivePendingIncomeView(income: income, outstanding: outstanding)
        }
        .sheet(isPresented: $showEdit) {
            PendingIncomeFormView(income: income)
        }
        .confirmationDialog("Cancelar ingreso pendiente", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancelar ingreso", role: .destructive) {
                feedback.run { _ in try PendingIncomeService(context: context).cancel(income) }
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text("Dejará de sumarse al saldo total. Lo ya recibido se conserva.")
        }
        .confirmationDialog("Eliminar registro", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                feedback.run({ _ in try PendingIncomeService(context: context).delete(income) }, onSuccess: { dismiss() })
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text(linked.isEmpty
                 ? "Se eliminará el registro."
                 : "Se eliminarán también \(linked.count) movimiento(s) vinculado(s) y los saldos se recalcularán.")
        }
    }
}

// MARK: - Recepción

/// Registra la recepción total o parcial. El dinero pasa de "pendiente" a la cuenta elegida;
/// el saldo total no cambia.
struct ReceivePendingIncomeView: View {
    let income: PendingIncome
    let outstanding: Money

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @State private var amountText: String
    @State private var accountID: UUID?
    @State private var date = Date()
    @State private var notes = ""
    @State private var feedback = ActionFeedback()

    init(income: PendingIncome, outstanding: Money) {
        self.income = income
        self.outstanding = outstanding
        _amountText = State(initialValue: outstanding.editingText)
    }

    private var amount: Money? { Money.parse(amountText) }

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Pendiente", value: outstanding.display)
                    AmountField(title: "Recibido", text: $amountText)
                    if let amount, amount.isPositive, amount < outstanding {
                        Text("Recepción parcial: quedarán \((outstanding - amount).display) pendientes.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let amount, amount > outstanding {
                        Text("El importe supera lo pendiente.")
                            .font(.footnote)
                            .foregroundStyle(Theme.negative)
                    }
                }
                Section {
                    AccountPicker(title: "Se incorpora a", accounts: sorted, selection: $accountID, balances: LedgerCalculator.balances(movements))
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Notas (opcional)", text: $notes)
                } footer: {
                    Text("El saldo total no cambia: el dinero solo pasa de ingresos pendientes al medio de pago elegido.")
                }
            }
            .navigationTitle("Registrar recepción")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(amount == nil || accountID == nil)
                }
            }
            .actionFeedback(feedback)
            .onAppear {
                if accountID == nil {
                    accountID = sorted.first { $0.kind != .credit }?.id
                }
            }
        }
    }

    private func save() {
        guard let amount, let accountID else { return }
        feedback.run({ _ in
            _ = try PendingIncomeService(context: context).receive(income, amount: amount, accountID: accountID, date: date, notes: notes)
        }, onSuccess: {
            dismiss()
        })
    }
}

// MARK: - Formulario

struct PendingIncomeFormView: View {
    let income: PendingIncome?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query private var movements: [Movement]
    @State private var draft: PendingIncomeDraft
    @State private var amountText: String
    @State private var feedback = ActionFeedback()

    init(income: PendingIncome?) {
        self.income = income
        var draft = PendingIncomeDraft()
        if let income {
            draft.title = income.title
            draft.debtor = income.debtor
            draft.amount = income.amount
            draft.createdAt = income.createdAt
            draft.expectedDate = income.expectedDate
            draft.notes = income.notes
            draft.isLoan = income.isLoan
            draft.loanAccountID = income.loanAccountID
        }
        _draft = State(initialValue: draft)
        _amountText = State(initialValue: income?.amount.editingText ?? "")
    }

    var body: some View {
        let ownAccounts = accounts
            .filter { $0.kind.isOwnMoney }
            .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        NavigationStack {
            Form {
                Section {
                    TextField("Descripción (por ejemplo, Trabajo de diseño)", text: $draft.title)
                    TextField("Quién debe pagarte", text: $draft.debtor)
                    AmountField(title: "Importe", text: $amountText)
                }
                Section {
                    DatePicker("Fecha de registro", selection: $draft.createdAt, displayedComponents: .date)
                        .disabled(income != nil)
                    DatePicker("Fecha estimada de recepción", selection: $draft.expectedDate, displayedComponents: .date)
                }
                if income == nil {
                    Section {
                        Toggle("Es dinero que presté", isOn: $draft.isLoan)
                        if draft.isLoan {
                            AccountPicker(title: "Salió de", accounts: ownAccounts, selection: $draft.loanAccountID, balances: LedgerCalculator.balances(movements))
                        }
                    } footer: {
                        Text(draft.isLoan
                             ? "El importe se descuenta de la cuenta elegida y queda como pendiente: tu saldo total no cambia y el préstamo no cuenta como gasto."
                             : "Se suma al saldo total desde hoy, pero no al disponible real hasta que lo recibas.")
                    }
                }
                Section {
                    TextField("Notas (opcional)", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .navigationTitle(income == nil ? "Ingreso pendiente" : "Editar ingreso pendiente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(draft.title.trimmed.isEmpty || Money.parse(amountText) == nil)
                }
            }
            .actionFeedback(feedback)
        }
    }

    private func save() {
        var finalDraft = draft
        finalDraft.amount = Money.parse(amountText) ?? .zero
        feedback.run({ allowInsufficient in
            let service = PendingIncomeService(context: context)
            if let income {
                try service.update(income, with: finalDraft)
            } else {
                try service.create(finalDraft, allowInsufficient: allowInsufficient)
            }
        }, onSuccess: {
            dismiss()
        })
    }
}
