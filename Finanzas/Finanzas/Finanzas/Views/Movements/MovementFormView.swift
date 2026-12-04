import SwiftUI
import SwiftData

enum MovementFormMode {
    case create(type: MovementType, accountID: UUID?, toAccountID: UUID?)
    case edit(Movement)
}

/// Alta y edición de ingresos, gastos y transferencias.
struct MovementFormView: View {
    let mode: MovementFormMode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query(sort: \SpendingCategory.sortOrder) private var categories: [SpendingCategory]
    @Query private var movements: [Movement]
    @State private var draft: MovementDraft
    @State private var amountText: String
    @State private var confirmDelete = false
    @State private var feedback = ActionFeedback()

    init(mode: MovementFormMode) {
        self.mode = mode
        switch mode {
        case let .create(type, accountID, toAccountID):
            var draft = MovementDraft(type: type, accountID: accountID, toAccountID: toAccountID)
            draft.categoryID = type == .expense ? nil : (type == .income ? DefaultCategories.other : nil)
            _draft = State(initialValue: draft)
            _amountText = State(initialValue: "")
        case let .edit(movement):
            _draft = State(initialValue: MovementDraft(movement: movement))
            _amountText = State(initialValue: movement.amount.absolute.editingText)
        }
    }

    private var editing: Movement? {
        if case let .edit(movement) = mode { return movement }
        return nil
    }

    private var typeIsLocked: Bool {
        guard let editing else { return false }
        return editing.isLinked || editing.type == .adjustment || editing.type == .loan
    }

    private var showsCategory: Bool {
        draft.type == .expense || draft.type == .income
    }

    var body: some View {
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let balances = LedgerCalculator.balances(movements)
        NavigationStack {
            Form {
                if typeIsLocked, let editing {
                    Section {
                        Label(lockedDescription(editing), systemImage: "link")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    Section {
                        Picker("Tipo", selection: $draft.type) {
                            ForEach(MovementType.userCreatable) { type in
                                Text(type.title).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    AmountField(title: "Importe", text: $amountText)
                    TextField("Descripción", text: $draft.title)
                    DatePicker("Fecha", selection: $draft.date, displayedComponents: .date)
                }

                Section {
                    switch draft.type {
                    case .transfer:
                        AccountPicker(title: "Desde", accounts: sorted, selection: $draft.accountID, balances: balances)
                        AccountPicker(title: "Hacia", accounts: sorted, selection: $draft.toAccountID, balances: balances)
                    case .income, .pendingReceipt:
                        AccountPicker(title: "Se recibe en", accounts: sorted, selection: $draft.accountID, balances: balances)
                    default:
                        AccountPicker(title: "Medio de pago", accounts: sorted, selection: $draft.accountID, balances: balances)
                    }
                    if showsCategory {
                        CategoryPicker(categories: categories, selection: $draft.categoryID)
                    }
                } footer: {
                    if draft.type == .transfer {
                        Text("Las transferencias entre tus cuentas no cuentan como ingreso ni gasto. Para pagar una tarjeta de crédito, transfiere desde tu cuenta hacia la tarjeta.")
                    }
                }

                Section {
                    TextField("Notas (opcional)", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...4)
                }

                if editing != nil {
                    Section {
                        Button("Eliminar movimiento", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(Money.parse(amountText) == nil)
                }
            }
            .confirmationDialog("Eliminar movimiento", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) { delete() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(deleteMessage)
            }
            .actionFeedback(feedback)
            .onAppear(perform: applyDefaults)
        }
    }

    private var title: String {
        if editing != nil { return "Editar movimiento" }
        switch draft.type {
        case .income: return "Nuevo ingreso"
        case .transfer: return "Nueva transferencia"
        default: return "Nuevo gasto"
        }
    }

    private var deleteMessage: String {
        guard let editing else { return "" }
        if editing.scheduledPaymentID != nil {
            return "El pago volverá a quedar pendiente y los saldos se recalcularán."
        }
        if editing.type == .pendingReceipt {
            return "El importe volverá a contar como ingreso pendiente y los saldos se recalcularán."
        }
        return "Los saldos se recalcularán automáticamente."
    }

    private func lockedDescription(_ movement: Movement) -> String {
        if movement.scheduledPaymentID != nil { return "Pago de un compromiso programado. Puedes ajustar importe, fecha y medio de pago." }
        switch movement.type {
        case .pendingReceipt: return "Recepción de un ingreso pendiente."
        case .loan: return "Préstamo registrado como ingreso pendiente."
        case .adjustment: return movement.amount.isNegative ? "Ajuste de saldo (disminución)." : "Ajuste de saldo (aumento)."
        default: return movement.type.title
        }
    }

    private func applyDefaults() {
        guard editing == nil else { return }
        let sorted = accounts.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        if draft.accountID == nil && draft.type != .transfer {
            draft.accountID = sorted.first { $0.kind == .cash }?.id ?? sorted.first?.id
        }
        if draft.type == .transfer && draft.accountID == nil {
            draft.accountID = sorted.first { $0.kind.isOwnMoney && $0.id != draft.toAccountID }?.id
        }
    }

    private func save() {
        var finalDraft = draft
        let parsed = Money.parse(amountText) ?? .zero
        finalDraft.amount = parsed.absolute
        feedback.run({ allowInsufficient in
            let ledger = LedgerService(context: context)
            if let editing {
                try ledger.update(editing, with: finalDraft, allowInsufficient: allowInsufficient)
            } else {
                try ledger.create(finalDraft, allowInsufficient: allowInsufficient)
            }
        }, onSuccess: {
            dismiss()
        })
    }

    private func delete() {
        guard let editing else { return }
        feedback.run({ _ in
            try LedgerService(context: context).delete(editing)
        }, onSuccess: {
            dismiss()
        })
    }
}
